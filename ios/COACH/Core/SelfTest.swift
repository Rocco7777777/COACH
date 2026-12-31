#if DEBUG
import SwiftUI

/// `-shot selftest` (Debug builds only): the same checks as the Android FeatureTest, drawn as text so the build
/// machine's screenshot shows whether both phones compute the same numbers.
@MainActor
enum SelfTest {
    static func run() -> [String] {
        var out: [String] = []
        func check(_ name: String, _ ok: Bool) { out.append((ok ? "OK   " : "FAIL ") + name) }
        let s = Store.shared
        func gym(_ id: String, _ sets: Int, _ kg: String, _ rpe: String) -> JSON {
            ["id": .str(id), "type": "gym", "name": "Bench press", "sets": .str("\(sets)"), "reps": "5", "kg": .str(kg), "rpe": .str(rpe)]
        }
        func result(_ ses: String, _ ath: String, _ item: String, _ rpeLast: String?, _ kg: [Double]) {
            var en: [JSON] = []
            for (i, k) in kg.enumerated() {
                var e: JSON = ["kg": .str(SessionCopy.text(k)), "reps": "5", "done": true]
                if i == kg.count - 1, let r = rpeLast { e["rpe"] = .str(r) }
                en.append(e)
            }
            s.put(Store.results, ["id": .str(Model.resultId(ses, ath)), "sessionId": .str(ses), "athleteId": .str(ath),
                                  "date": "2026-12-07", "entries": .obj([item: .arr(en)])])
        }
        let src: JSON = ["id": "st_src", "date": "2026-12-07", "title": "Teretana", "time": "17:00", "items": .arr([gym("b", 3, "100", "8")])]
        s.put(Store.sessions, src)
        result("st_src", "demo_ivan", "b", nil, [100, 100, 90])
        result("st_src", "demo_luka", "b", nil, [100, 100, 100])
        result("st_src", "demo_marko", "b", "10", [100, 100, 100])
        let item = src["items"][0]
        let at = SessionCopy.athletes(s, src, item, percent: 5, step: 0.5)
        func find(_ id: String) -> SessionCopy.Athlete? { at.first { $0.id == id } }
        check("Ivan 105/105/94,5", find("demo_ivan")?.scaled == [105, 105, 94.5])
        check("Ivan bez upozorenja, @8 iz plana", find("demo_ivan")?.warn == false && find("demo_ivan")?.rpe == 8)
        check("Marko @10 upozorenje", find("demo_marko")?.warn == true && find("demo_marko")?.rpe == 10)
        check("Petra plan", find("demo_petra")?.fromDone == false)
        check("setsText", SessionCopy.setsText(find("demo_ivan")?.base ?? []) == "100 / 100 / 90")
        let n = SessionCopy.make(s, src, date: "2026-12-14", ticked: ["b"], percent: 5, step: 0.5, fromDone: true, keep: ["b|demo_marko"])
        let b = n["items"][0]
        check("vrijeme kopirano", n.string("time") == "17:00")
        check("tim 105", b.string("kg") == "105")
        check("Ivan kgs", b["per"]["demo_ivan"].string("kgs") == "105;105;94.5" && b["per"]["demo_ivan"].string("kg") == "105")
        check("Luka bez per", !b["per"].has("demo_luka"))
        check("Marko NE = 100", b["per"]["demo_marko"].string("kg") == "100" && !b["per"]["demo_marko"].has("kgs"))
        let fi = Model.forAthlete(b, "demo_ivan")
        check("kgAt", Model.kgAt(fi, 0) == "105" && Model.kgAt(fi, 2) == "94.5")
        check("plan line", Model.plan(fi).contains("105 / 105 / 94,5 kg"))
        let n2 = SessionCopy.make(s, src, date: "2026-12-14", ticked: ["b"], percent: 5, step: 0.5, fromDone: true, keep: [])
        check("Marko DA = tim", !n2["items"][0]["per"].has("demo_marko"))
        let n3 = SessionCopy.make(s, src, date: "2026-12-14", ticked: ["b"], percent: 5, step: 0.5)
        check("plan mod bez per", !n3["items"][0].has("per"))
        let n4 = SessionCopy.make(s, n, date: "2026-12-21", ticked: ["b"], percent: 10, step: 0.5)
        check("kgs +10%", n4["items"][0]["per"]["demo_ivan"].string("kgs") == "115.5;115.5;104")
        check("deload bez upozorenja", SessionCopy.athletes(s, src, item, percent: -10, step: 0.5).first { $0.id == "demo_marko" }?.warn == false)
        check("0,5 zadano", SessionCopy.defaultStep == 0.5 && SessionCopy.scale(90, 5, 0.5) == 94.5 && SessionCopy.scale(110, 5, 2.5) == 115)
        check("timeOf", Model.timeOf("17", "") == "17:00" && Model.timeOf("7", "5") == "07:05" && Model.timeOf("24", "0") == "" && Model.timeOf("", "30") == "")
        check("time", Model.time(["time": "25:00"]) == "" && Model.withTime("Danas", ["time": "17:00"]) == "Danas  ·  17:00")
        // a session 90 min ahead: within 2 h
        let soon = Date().addingTimeInterval(90 * 60)
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: soon)
        let iso = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        s.put(Store.sessions, ["id": "st_soon", "date": .str(iso), "time": .str(String(format: "%02d:%02d", c.hour!, c.minute!)), "title": "Teretana", "items": .arr([gym("b", 3, "100", "8")])])
        let up = TrainingAlerts.upcoming(s, "demo_ivan", Date()).first { $0.session.string("id") == "st_soon" }
        check("upcoming", up != nil)
        if let u = up {
            check("naslov za 2 sata", TrainingAlerts.title(u, u.at) == "Trening za 2 sata")
            check("naslov za 30 min", TrainingAlerts.title(u, u.start.addingTimeInterval(-30 * 60)) == "Trening za 30 min")
            check("tekst", TrainingAlerts.text(u).contains("Bench press"))
        }
        // "Drugačije za" on the track: the coach's own rest for one athlete
        let own: JSON = ["a": ["rest": "5:00"], "b": ["distance": "300", "reps": "4", "rest": "2:30"], "c": ["target": "1:27.5"]]
        let track: JSON = ["id": "r", "type": "run", "distance": "400", "reps": "5", "target": "1:30", "rest": "1:30", "per": own]
        let ra = Model.forAthlete(track, "a"), rb = Model.forAthlete(track, "b"), rc = Model.forAthlete(track, "c")
        check("vlastita pauza", ra.string("rest") == "5:00" && ra.string("target") == "1:30" && ra.string("reps") == "5")
        check("pauza uz drugu dionicu", rb.string("rest") == "2:30" && !rb.has("target"))
        check("bez vlastite = plan", rc.string("rest") == "1:30" && Model.forAthlete(track, "x").string("rest") == "1:30")
        check("pauza u planu", Model.plan(ra) == "prolaz 1:30  ·  pauza 5:00" && Model.plan(rc) == "prolaz 1:27,5  ·  pauza 1:30")
        check("pauza tekst", Model.ownText(track, "a") == "pauza 5:00" && Model.ownText(track, "b") == "300m  ·  4×  ·  bez prolaza  ·  pauza 2:30")
        let trackDay: JSON = ["id": "st_track", "date": "2026-12-07", "title": "Dionice", "items": .arr([track])]
        let n5 = SessionCopy.make(s, trackDay, date: "2026-12-14", ticked: [], percent: 0, step: 0.5)
        check("kopija drži pauzu", n5["items"][0]["per"]["a"].string("rest") == "5:00")
        check("sekunde uz minutu plana", TimeFieldView.takesMinute("28", 90) && !TimeFieldView.takesMinute("59", 60)
              && !TimeFieldView.takesMinute("90", 240) && !TimeFieldView.takesMinute("", 90))
        check("lijepljenje", Fmt.glue("4 × 5  ·  Petra N.") == "4\u{00A0}×\u{00A0}5\u{00A0}\u{00A0}·  Petra\u{00A0}N." && Fmt.comma("1:02.45") == "1:02,45")
        // 2.12 / 1.6: an isometric hold with reps (3 × 5 × 3 s), also someone's own reps
        var hold = gym("h", 3, "", "")
        hold["unit"] = "s"; hold["reps"] = "3"; hold["hreps"] = "5"
        check("izometrija s ponavljanjima", Model.plan(hold) == "3 × 5 × 3 s")
        hold["per"] = ["a": ["hreps": "4"]]
        check("vlastita ponavljanja izometrije", Model.plan(Model.forAthlete(hold, "a")) == "3 × 4 × 3 s" && Model.ownText(hold, "a") == "4 pon.")
        var plain = gym("p", 3, "100", "8")
        plain["hreps"] = "5"; plain["per"] = ["a": ["hreps": "4"]]
        check("hreps samo uz sekunde", Model.plan(plain) == "3 × 5  ·  100 kg  ·  @8" && Model.own(plain, "a") == nil)
        var old = gym("o", 3, "", "")
        old["unit"] = "s"; old["reps"] = "45"
        check("stara izometrija ista", Model.plan(old) == "3 × 45 s")
        body(s, check)
        for id in ["st_src", "st_soon"] { s.delete(Store.sessions, id) }
        for a in ["demo_ivan", "demo_luka", "demo_marko"] { s.delete(Store.results, Model.resultId("st_src", a)) }
        return out
    }

    /// The body in the morning questionnaire (BodyTest on Android).
    private static func body(_ s: Store, _ check: (String, Bool) -> Void) {
        let taps: [(Side?, Side, Side?)] = [(nil, .left, .both), (nil, .both, .both), (.both, .both, nil), (.both, .left, .right),
                                            (.both, .right, .left), (.left, .left, nil), (.left, .right, .both), (.right, .right, nil)]
        check("dodir mišića", taps.allSatisfy { BodyMap.next($0.0, $0.1) == $0.2 })
        check("redom uz čitač", BodyMap.turn(nil, sided: true) == .both && BodyMap.turn(.both, sided: true) == .left && BodyMap.turn(.left, sided: true) == .right
              && BodyMap.turn(.right, sided: true) == nil && BodyMap.turn(nil, sided: false) == .both && BodyMap.turn(.both, sided: false) == nil)
        /// The names as they come back after reading them.
        func again(_ names: JSON) -> String { BodyMap.write(BodyMap.read(names)).list.map { $0.asString }.joined(separator: ", ") }
        var all = true
        for m in BodyMap.muscles {
            let sides: [Side] = m.sided ? [.both, .left, .right] : [.both]
            for side in sides {
                let j = JSON.arr([.str(m.label(side))])
                if BodyMap.read(j)[m.key] != side || again(j) != m.label(side) { all = false }
            }
        }
        check("nazivi mišića", all && BodyMap.muscles.count == 19)
        let old = Model.defaultQuestionnaire()["questions"][3]["options"]
        check("stari odgovori", again(old) == "Listovi, Stražnja loža, Prednja loža, Kukovi, Prepone, Gornja leđa, Donja leđa, Stopala, Ramena")
        check("lijevi + desni = oba", again(["Lijevi list", "Desni list"]) == "Listovi")
        check("trenerovo pitanje", again(["Lakat", " lijevi kuk ", ""]) == "Lakat, Lijevi kuk" && BodyMap.extra(old).isEmpty
              && BodyMap.extra(["Listovi", "Lakat", "leđa", "Desno rame", "Lakat"]) == ["Lakat"])
        check("pitanje na tijelu", BodyMap.asks(["id": "q_where", "type": "multi", "text": "Gdje?"])
              && BodyMap.asks(["id": "q_x", "type": "multi", "text": "Imaš li UPALU negdje?"])
              && !BodyMap.asks(["id": "q_where", "type": "text", "text": "Gdje?"]) && !BodyMap.asks(["id": "q_y", "type": "multi", "text": "Što si jučer radio?"]))

        let ivan = BodyMap.rows(s, "demo_ivan", Date())
        check("Ivan 2 retka", ivan.map { BodyMap.label($0.key, $0.side) } == ["Lijeva stražnja loža", "Listovi"])
        check("Ivan 4. dan", ivan.first?.text == "4. dan, ista strana" && ivan.first?.warn == true && ivan.first?.week == [false, false, false, true, true, true, true])
        check("Ivan listovi", ivan.last?.text == "2. dan zaredom" && ivan.last?.warn == false && ivan.last?.week == [false, true, false, false, false, true, true])
        check("Petra bez upale", BodyMap.rows(s, "demo_petra", Date()).isEmpty && BodyMap.rows(s, Demo.me, Date()).isEmpty)

        func put(_ daysAgo: Int, _ names: JSON?) {
            let date = Fmt.iso(Fmt.addDays(Date(), -daysAgo)), id = Model.dailyId("st_x", date)
            guard let n = names else { s.delete(Store.daily, id); return }
            s.put(Store.daily, ["id": .str(id), "athleteId": "st_x", "date": .str(date), "wellness": ["q_where": n], "wellnessDone": true])
        }
        func row() -> BodyMap.Row? { BodyMap.rows(s, "st_x", Date()).first }
        let hips: [JSON?] = [["Lijevi kuk"], ["Lijevi kuk"], ["Kukovi"], ["Lijevi kuk"], nil, ["Lijevi kuk"], ["Lijevi kuk"]]
        for (i, h) in hips.enumerated() { put(i, h) }
        check("jutro bez upitnika", row()?.week == [true, true, nil, true, true, true, true] && row()?.run == 4 && row()?.same == 2)
        check("2. dan", row()?.text == "2. dan, ista strana" && row()?.warn == false)
        put(0, ["Desni kuk"])
        check("druga strana", row()?.text == "4. dan zaredom")
        put(0, ["Donja leđa"])
        put(1, ["Leđa"])
        check("stara leđa", row()?.text == "2. dan zaredom")
        put(0, ["Desno rame"])
        check("jedna strana", row()?.text == "Samo jedna strana")
        put(0, ["Vrat"])
        check("prvi dan", row()?.text == "Prvi dan")
        put(0, [])
        check("ništa ne boli", row() == nil)
        for i in 0..<12 { put(i, ["Lijevi list"]) }
        check("12. dan", row()?.text == "12. dan, ista strana" && row()?.warn == true)
        for i in 0..<12 { put(i, nil) }

        guard let art = BodyArt.shared else { check("slike tijela", false); return }
        // every muscle on the pictures can be hit, and the finger finds it where it is drawn
        var hits = 0, misses = 0
        for v in 0..<2 {
            var sum: [String: (x: CGFloat, y: CGFloat, n: CGFloat)] = [:]
            for y in 0..<350 {
                for x in 0..<150 {
                    guard let spot = art.find(v, (CGFloat(x) + 0.5) / 150, (CGFloat(y) + 0.5) / 350) else { continue }
                    let pieces = art.pieces(v, spot.key, spot.side)
                    if pieces.count != 1 { misses += 1; continue }
                    let was = sum[pieces[0]] ?? (0, 0, 0)
                    sum[pieces[0]] = (was.x + CGFloat(x) * 4 + 2, was.y + (CGFloat(y) + 0.5) * 1403 / 350, was.n + 1)
                }
            }
            for name in art.names(v) {
                guard let c = sum[name] else { misses += 1; continue }
                // the tap area of a narrow muscle reaches past its edge, so its middle may be a little outside
                if art.place(v, name).insetBy(dx: -12, dy: -12).contains(CGPoint(x: c.x / c.n, y: c.y / c.n)) { hits += 1 } else { misses += 1 }
            }
        }
        check("mišići na slici: \(hits)", hits == 44 && misses == 0)
        check("glava i šake", art.find(0, 0.5, 0.04) == nil && art.find(1, 0.5, 0.04) == nil && art.find(0, 0.02, 0.02) == nil && art.find(1, 1.2, 0.5) == nil)
        check("licenca", BodyArt.licence.contains("MIT License"))
    }
}

struct SelfTestView: View {
    @State private var lines: [String] = []
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text(lines.contains { $0.hasPrefix("FAIL") } ? "SELFTEST: FAIL" : "SELFTEST: OK (\(lines.count))")
                    .font(.system(size: 20, weight: .heavy))
                // what failed first: the screenshot shows only one screen
                ForEach(lines.filter { $0.hasPrefix("FAIL") } + lines.filter { !$0.hasPrefix("FAIL") }, id: \.self) { l in
                    Text(l).font(.system(size: 10, design: .monospaced)).foregroundColor(l.hasPrefix("FAIL") ? .red : .primary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 60).padding(.horizontal, 16)
        }
        .onAppear { lines = SelfTest.run() }
    }
}
#endif
