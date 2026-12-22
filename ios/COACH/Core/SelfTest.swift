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
        for id in ["st_src", "st_soon"] { s.delete(Store.sessions, id) }
        for a in ["demo_ivan", "demo_luka", "demo_marko"] { s.delete(Store.results, Model.resultId("st_src", a)) }
        return out
    }
}

struct SelfTestView: View {
    @State private var lines: [String] = []
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text(lines.contains { $0.hasPrefix("FAIL") } ? "SELFTEST: FAIL" : "SELFTEST: OK (\(lines.count))")
                    .font(.system(size: 20, weight: .heavy))
                ForEach(lines, id: \.self) { l in
                    Text(l).font(.system(size: 13, design: .monospaced)).foregroundColor(l.hasPrefix("FAIL") ? .red : .primary)
                }
            }
            .padding(.top, 60).padding(.horizontal, 16)
        }
        .onAppear { lines = SelfTest.run() }
    }
}
#endif
