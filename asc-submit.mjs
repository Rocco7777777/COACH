// Sends a COACH version to App Review through the App Store Connect API:
// creates the version (or takes the open one), adds the build and What's New, and submits it.
// An open draft of the version before (never sent to Apple) is renamed instead, because App Store
// Connect allows one open version; its features are in this build, so its What's New goes along.
// Every check runs before the first change, so a run that stops early has changed nothing.
// Prints chosen fields only: never the key, the token, the review contact or the demo account.
import crypto from 'node:crypto';
import fs from 'node:fs';

const BASE = process.env.ASC_BASE || 'https://api.appstoreconnect.apple.com';
const BUNDLE = 'com.coach.mojaaplikacija';
const VERSION = '1.3';
// the TestFlight build number (= the GitHub Actions run number of the upload)
const BUILD = process.env.ASC_BUILD || '29';
// the versions before, newest first; one that never reached the App Store has its text added under this version's
// text, and an unsent draft of one of them becomes this version (App Store Connect allows one open version)
const PREVS = ['1.2', '1.1'];
// released by Apple as soon as it is approved, like 1.0
const RELEASE = 'AFTER_APPROVAL';
const NEWS = JSON.parse(fs.readFileSync(new URL('./whats-new.json', import.meta.url), 'utf8'));
const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 } = process.env;

// ---- API ----

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');

function pem(raw) {
  const body = raw.replace(/-----[A-Z ]+-----/g, '').replace(/\s+/g, '');
  return '-----BEGIN PRIVATE KEY-----\n' + body.match(/.{1,64}/g).join('\n') + '\n-----END PRIVATE KEY-----\n';
}

function token() {
  const now = Math.floor(Date.now() / 1000);
  const head = b64({ alg: 'ES256', kid: ASC_KEY_ID, typ: 'JWT' });
  const body = b64({ iss: ASC_ISSUER_ID, iat: now, exp: now + 600, aud: 'appstoreconnect-v1' });
  const sig = crypto
    .sign('sha256', Buffer.from(head + '.' + body), { key: pem(ASC_KEY_P8), dsaEncoding: 'ieee-p1363' })
    .toString('base64url');
  return head + '.' + body + '.' + sig;
}

class ApiError extends Error {
  constructor(method, path, status, j, text) {
    super(`${method} ${path.split('?')[0]} -> HTTP ${status}\n   ${ApiError.why(j, text)}`);
    this.status = status;
  }

  static why(j, text) {
    if (!j || !Array.isArray(j.errors)) return (text || '').slice(0, 300);
    const out = [];
    for (const e of j.errors) {
      const at = e.source && (e.source.pointer || e.source.parameter);
      out.push(`${e.code}: ${e.title || ''}${e.detail ? '. ' + e.detail : ''}${at ? ' (' + at + ')' : ''}`);
      const more = e.meta && e.meta.associatedErrors;
      if (more) {
        for (const [where, list] of Object.entries(more)) {
          for (const a of list) out.push(`  ${where}: ${a.code}: ${a.title || ''}${a.detail ? '. ' + a.detail : ''}`);
        }
      }
    }
    return out.join('\n   ');
  }
}

async function api(method, path, body) {
  const r = await fetch(BASE + path, {
    method,
    headers: { Authorization: 'Bearer ' + token(), ...(body ? { 'Content-Type': 'application/json' } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await r.text();
  let j = null;
  try { j = text ? JSON.parse(text) : null; } catch { /* not json */ }
  if (!r.ok) throw new ApiError(method, path, r.status, j, text);
  return j;
}

/** A GET whose missing object is not an error: null for HTTP 404 or an empty data. */
async function maybe(path) {
  try {
    const j = await api('GET', path);
    return j && j.data ? j.data : null;
  } catch (e) {
    if (e.status === 404) return null;
    throw e;
  }
}

const rel = (type, id) => ({ data: { type, id } });
const say = (s) => console.log('   ' + s);
const head = (s) => console.log('\n== ' + s);
function stop(s) {
  console.log('\nSTOPPED: ' + s);
  process.exit(1);
}

// ---- states ----

const state = (v) => v.attributes.appVersionState || v.attributes.appStoreState || '?';
// still being prepared: the script may fill it in and send it
const OPEN = ['PREPARE_FOR_SUBMISSION', 'READY_FOR_REVIEW', 'DEVELOPER_REJECTED'];
// already with Apple or done: nothing to do
const SENT = ['WAITING_FOR_REVIEW', 'IN_REVIEW', 'PENDING_APPLE_RELEASE', 'PENDING_DEVELOPER_RELEASE', 'PROCESSING_FOR_APP_STORE',
  'PROCESSING_FOR_DISTRIBUTION', 'READY_FOR_DISTRIBUTION', 'READY_FOR_SALE', 'ACCEPTED'];
const LIVE = ['READY_FOR_DISTRIBUTION', 'READY_FOR_SALE'];
// was in the App Store and a later version took its place
const SHIPPED = [...LIVE, 'REPLACED_WITH_NEW_VERSION'];

// ---- checks (no changes) ----

async function main() {
  if (!ASC_KEY_ID || !ASC_ISSUER_ID || !ASC_KEY_P8) stop('the API key secrets are not set');

  head('App');
  const app = (await api('GET', `/v1/apps?filter[bundleId]=${BUNDLE}&limit=20`)).data.find((a) => a.attributes.bundleId === BUNDLE);
  if (!app) stop('no app with the bundle id ' + BUNDLE);
  say(`${app.attributes.name}, Apple ID ${app.id}, primary language ${app.attributes.primaryLocale}`);

  head('Versions');
  const versions = (await api('GET', `/v1/apps/${app.id}/appStoreVersions?limit=50`)).data
    .filter((v) => v.attributes.platform === 'IOS');
  for (const v of versions) say(`${v.attributes.versionString}: ${state(v)}, release ${v.attributes.releaseType}`);
  const mine = versions.find((v) => v.attributes.versionString === VERSION);
  if (mine && SENT.includes(state(mine))) {
    say(`version ${VERSION} is already ${state(mine)}: nothing to do`);
    return;
  }
  if (mine && !OPEN.includes(state(mine))) stop(`version ${VERSION} is ${state(mine)}; that needs a look in App Store Connect`);
  const prevs = PREVS.map((p) => versions.find((v) => v.attributes.versionString === p)).filter(Boolean);
  for (const prev of prevs) {
    const P = prev.attributes.versionString;
    if (SENT.includes(state(prev)) && !LIVE.includes(state(prev))) {
      stop(`version ${P} is ${state(prev)}, still with Apple; ${VERSION} can be sent once ${P} is in the App Store`);
    }
    if (!SENT.includes(state(prev)) && !OPEN.includes(state(prev)) && !SHIPPED.includes(state(prev))) stop(`version ${P} is ${state(prev)}; that needs a look in App Store Connect`);
  }
  const openPrevs = prevs.filter((v) => OPEN.includes(state(v)));
  if (mine && openPrevs.length) stop(`versions ${openPrevs[0].attributes.versionString} and ${VERSION} are both open; that needs a look in App Store Connect`);
  if (openPrevs.length > 1) stop(`versions ${openPrevs.map((v) => v.attributes.versionString).join(' and ')} are both open; that needs a look in App Store Connect`);
  // a draft of a version before, never sent: it becomes this version
  const reuse = !mine && openPrevs.length ? openPrevs[0] : null;
  const PREV = reuse ? reuse.attributes.versionString : PREVS[0];
  const live = versions.find((v) => v !== mine && v !== reuse && LIVE.includes(state(v)))
    || versions.filter((v) => v !== mine && v !== reuse)
      .sort((a, b) => (b.attributes.createdDate || '').localeCompare(a.attributes.createdDate || ''))[0];
  const other = versions.find((v) => v !== mine && v !== reuse && OPEN.includes(state(v)));
  if (other) stop(`version ${other.attributes.versionString} is open (${state(other)}); App Store Connect allows one open version`);
  // versions before that never reached the App Store: their features first reach users with this one
  const cmp = (a, b) => { const x = a.split('.').map(Number), y = b.split('.').map(Number); for (let i = 0; i < 3; i++) { const d = (x[i] || 0) - (y[i] || 0); if (d) return d; } return 0; };
  const newestLive = versions.filter((v) => SHIPPED.includes(state(v))).map((v) => v.attributes.versionString).sort(cmp).pop() || '0';
  const unshipped = PREVS.filter((p) => cmp(p, newestLive) > 0);
  const both = unshipped.length > 0;
  if (mine) say(`version ${VERSION} exists (${state(mine)}) and is used`);
  else if (reuse) say(`version ${PREV} was never sent (${state(reuse)}): it becomes ${VERSION}`);
  else say(`version ${VERSION} will be created`);
  say(live ? `texts, copyright and review information come from ${live.attributes.versionString} where ${VERSION} lacks them` : 'no earlier version');
  say(both ? `What's New: ${VERSION}, then ${unshipped.join(', ')} (not in the App Store; newest there: ${newestLive})` : `What's New: ${VERSION} only (${newestLive} is in the App Store)`);
  const news = {};
  for (const lang of ['hr', 'en']) {
    news[lang] = [NEWS[lang], ...unshipped.map((p) => NEWS.prevs[p][lang])].join('\n\n');
    if (news[lang].length > 4000) stop(`the ${lang} What's New is ${news[lang].length} characters, Apple takes 4000`);
  }

  head('Build');
  const bj = await api('GET', `/v1/builds?filter[app]=${app.id}&filter[version]=${BUILD}&include=preReleaseVersion&limit=20`);
  const pre = new Map((bj.included || []).filter((x) => x.type === 'preReleaseVersions').map((x) => [x.id, x.attributes]));
  const build = bj.data.find((b) => {
    const id = b.relationships && b.relationships.preReleaseVersion && b.relationships.preReleaseVersion.data && b.relationships.preReleaseVersion.data.id;
    const p = pre.get(id);
    return p && p.version === VERSION && (p.platform || 'IOS') === 'IOS';
  });
  if (!build) stop(`build ${BUILD} of version ${VERSION} is not in App Store Connect`);
  const ba = build.attributes;
  say(`${VERSION} (${ba.version}): ${ba.processingState}, uploaded ${ba.uploadedDate}, expired ${ba.expired}, non-exempt encryption ${ba.usesNonExemptEncryption}`);
  if (ba.processingState !== 'VALID') stop(`the build is ${ba.processingState}, not ready`);
  if (ba.expired) stop('the build has expired');

  head('Review submissions');
  const subs = (await api('GET', `/v1/reviewSubmissions?filter[app]=${app.id}&limit=50`)).data
    .filter((s) => (s.attributes.platform || 'IOS') === 'IOS');
  for (const s of subs) say(`${s.attributes.state}, submitted ${s.attributes.submittedDate || '-'}`);
  const busy = subs.find((s) => ['WAITING_FOR_REVIEW', 'IN_REVIEW', 'UNRESOLVED_ISSUES', 'CANCELING', 'COMPLETING'].includes(s.attributes.state));
  if (busy) stop(`a submission is ${busy.attributes.state}; it is left alone`);
  let draft = subs.find((s) => s.attributes.state === 'READY_FOR_REVIEW');
  if (!subs.length) say('none');

  // ---- changes ----

  head(`Version ${VERSION}`);
  let v = mine || reuse;
  if (!v) {
    v = (await api('POST', '/v1/appStoreVersions', {
      data: {
        type: 'appStoreVersions',
        attributes: { platform: 'IOS', versionString: VERSION, releaseType: RELEASE },
        relationships: { app: rel('apps', app.id) },
      },
    })).data;
    say('created');
  }
  const attrs = { releaseType: RELEASE };
  if (reuse) attrs.versionString = VERSION;
  if (!v.attributes.copyright && live && live.attributes.copyright) attrs.copyright = live.attributes.copyright;
  await api('PATCH', `/v1/appStoreVersions/${v.id}`, { data: { type: 'appStoreVersions', id: v.id, attributes: attrs } });
  if (reuse) say(`renamed from ${PREV} to ${VERSION}`);
  if (attrs.copyright) say(`copyright copied from ${live.attributes.versionString}`);
  say(RELEASE === 'AFTER_APPROVAL' ? 'release: automatic, as soon as Apple approves' : 'release: ' + RELEASE);
  await api('PATCH', `/v1/appStoreVersions/${v.id}/relationships/build`, rel('builds', build.id));
  say(`build ${BUILD} added${reuse ? ' in place of the ' + PREV + ' build' : ''}`);
  if (ba.usesNonExemptEncryption === null || ba.usesNonExemptEncryption === undefined) {
    // Info.plist says ITSAppUsesNonExemptEncryption = NO (HTTPS only); Apple had not filled it in
    await api('PATCH', `/v1/builds/${build.id}`, { data: { type: 'builds', id: build.id, attributes: { usesNonExemptEncryption: false } } });
    say('export compliance: no non-exempt encryption (as in Info.plist)');
  }

  head("What's New");
  const have = new Map();
  for (const l of (await api('GET', `/v1/appStoreVersions/${v.id}/appStoreVersionLocalizations?limit=50`)).data) have.set(l.attributes.locale, l);
  if (live) {
    for (const o of (await api('GET', `/v1/appStoreVersions/${live.id}/appStoreVersionLocalizations?limit=50`)).data) {
      const a = o.attributes;
      if (have.has(a.locale)) continue;
      const copy = { locale: a.locale };
      for (const k of ['description', 'keywords', 'marketingUrl', 'promotionalText', 'supportUrl']) if (a[k]) copy[k] = a[k];
      const made = (await api('POST', '/v1/appStoreVersionLocalizations', {
        data: { type: 'appStoreVersionLocalizations', attributes: copy, relationships: { appStoreVersion: rel('appStoreVersions', v.id) } },
      })).data;
      have.set(a.locale, made);
      say(`${a.locale}: texts copied from ${live.attributes.versionString} (screenshots are not copied this way)`);
    }
  }
  if (!have.size) stop(`version ${VERSION} has no language`);
  for (const [locale, l] of have) {
    const lang = locale.toLowerCase().startsWith('hr') ? 'hr' : 'en';
    await api('PATCH', `/v1/appStoreVersionLocalizations/${l.id}`, {
      data: { type: 'appStoreVersionLocalizations', id: l.id, attributes: { whatsNew: news[lang] } },
    });
    say(`${locale}: ${lang === 'hr' ? 'Croatian' : 'English'} text set (${[VERSION, ...unshipped].join(' + ')})`);
  }

  head('App Review information');
  const detail = await maybe(`/v1/appStoreVersions/${v.id}/appStoreReviewDetail`);
  if (detail) {
    say(`present; sign-in required ${detail.attributes.demoAccountRequired}`);
  } else {
    const old = live ? await maybe(`/v1/appStoreVersions/${live.id}/appStoreReviewDetail`) : null;
    if (!old) {
      say(`none on ${VERSION}${live ? ' or ' + live.attributes.versionString : ''}`);
    } else {
      const copy = {};
      for (const k of ['contactFirstName', 'contactLastName', 'contactPhone', 'contactEmail', 'demoAccountName',
        'demoAccountPassword', 'demoAccountRequired', 'notes']) {
        if (old.attributes[k] !== null && old.attributes[k] !== undefined) copy[k] = old.attributes[k];
      }
      await api('POST', '/v1/appStoreReviewDetails', {
        data: { type: 'appStoreReviewDetails', attributes: copy, relationships: { appStoreVersion: rel('appStoreVersions', v.id) } },
      });
      say(`copied from ${live.attributes.versionString}; sign-in required ${old.attributes.demoAccountRequired}`);
    }
  }

  head('Submit for Review');
  if (!draft) {
    draft = (await api('POST', '/v1/reviewSubmissions', {
      data: { type: 'reviewSubmissions', attributes: { platform: 'IOS' }, relationships: { app: rel('apps', app.id) } },
    })).data;
    say('submission created');
  } else {
    say('the open submission is used');
  }
  const items = (await api('GET', `/v1/reviewSubmissions/${draft.id}/items?include=appStoreVersion&limit=50`)).data || [];
  const listed = items.some((i) => i.relationships && i.relationships.appStoreVersion && i.relationships.appStoreVersion.data
    && i.relationships.appStoreVersion.data.id === v.id);
  if (!listed) {
    await api('POST', '/v1/reviewSubmissionItems', {
      data: {
        type: 'reviewSubmissionItems',
        relationships: { reviewSubmission: rel('reviewSubmissions', draft.id), appStoreVersion: rel('appStoreVersions', v.id) },
      },
    });
    say(`version ${VERSION} added to it`);
  }
  const sent = (await api('PATCH', `/v1/reviewSubmissions/${draft.id}`, {
    data: { type: 'reviewSubmissions', id: draft.id, attributes: { submitted: true } },
  })).data;
  say(`submitted: ${sent.attributes.state}`);

  head('Result');
  const after = (await api('GET', `/v1/appStoreVersions/${v.id}`)).data;
  say(`version ${VERSION}: ${state(after)}, release ${after.attributes.releaseType}`);
  console.log('\nDONE');
}

main().catch((e) => {
  console.log('\nFAILED: ' + e.message);
  process.exit(1);
});
