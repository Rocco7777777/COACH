#if DEBUG
import SwiftUI
import UIKit

/// `-shot sheets` (Debug builds only): draws every screen at other phone widths and text sizes, as one tall picture
/// each, into Documents/sheets. So the build machine shows what a small phone, big letters, long names and two groups
/// do to a screen, also below the fold. Demo data only.
@MainActor
enum Sheets {
    struct Look {
        let name: String
        let width: CGFloat
        var big = false
        var dark = false
        /// Long name, two groups, own numbers on every exercise.
        var stress = false
    }

    static let looks = [
        Look(name: "375", width: 375),
        Look(name: "320s", width: 320, stress: true),
        Look(name: "375xs", width: 375, big: true, stress: true),
        Look(name: "393d", width: 393, dark: true),
    ]

    static let athlete = ["training", "track", "gym", "session", "journal", "wellness", "bodycard", "body", "body-none", "body-many", "body-steps",
                          "progress", "series", "comp", "board", "podium", "settings"]
    static let coach = ["c-plan", "c-session", "c-copy", "c-pick", "c-new", "c-edit", "c-run", "c-log", "c-loggym", "c-athletes", "c-athlete",
                        "c-quest", "c-board", "c-more", "c-boards", "c-comps", "c-result", "c-discipline", "c-team", "c-groups", "c-attend"]

    static func run(_ step: @escaping (String) -> Void) async {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("sheets")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        UIView.setAnimationsEnabled(false)
        // "-only body,c-athlete" lands in UserDefaults
        let only = (UserDefaults.standard.string(forKey: "only") ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        for look in looks {
            Demo.start()
            if look.stress { stress(Store.shared) }
            Nav.shared.dark = look.dark
            for name in athlete + coach + ["login", "join"] where only.isEmpty || only.contains(name) {
                step(look.name + " " + name)
                Shot.forced = name
                Prefs.setProfile(name: Demo.team[0].1, role: name.hasPrefix("c-") ? "coach" : "athlete")
                await draw(name, look, scene, dir)
            }
        }
        Shot.forced = nil
        try? Data("done".utf8).write(to: dir.appendingPathComponent("done.txt"))
        step("done")
    }

    private static func draw(_ name: String, _ look: Look, _ scene: UIWindowScene, _ dir: URL) async {
        let w = UIWindow(windowScene: scene)
        w.frame = CGRect(x: 0, y: 0, width: look.width, height: height(name, look.width))
        w.windowLevel = .normal + 1
        if #available(iOS 17.0, *) { w.traitOverrides.preferredContentSizeCategory = look.big ? .extraExtraExtraLarge : .large }
        C.width = look.width
        C.zoom = look.big ? 1.3 : 1
        let root: AnyView
        switch name {
        case "login": root = AnyView(LoginView().preferredColorScheme(look.dark ? .dark : .light))
        case "join": root = AnyView(JoinView().preferredColorScheme(look.dark ? .dark : .light))
        case "body-steps": root = AnyView(BodySteps())
        default: root = AnyView(RootView())
        }
        let vc = UIHostingController(rootView: root)
        w.rootViewController = vc
        w.isHidden = false
        // the forms that open by themselves wait 0.9 s first
        let late = ["c-copy", "c-pick", "podium", "wellness", "bodycard", "c-result", "c-discipline"].contains(name)
        // the body opens after the questionnaire (on a slow build machine much later), then it rises and a red light runs down it
        let popup = ["body", "body-none", "body-many"].contains(name)
        for _ in 0..<80 where popup && vc.presentedViewController?.presentedViewController == nil {
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        try? await Task.sleep(nanoseconds: popup ? 3_300_000_000 : name == "body-steps" ? 4_200_000_000 : late ? 2_600_000_000 : 1_100_000_000)
        let f = UIGraphicsImageRendererFormat()
        f.scale = 2
        f.opaque = true
        let img = UIGraphicsImageRenderer(size: w.bounds.size, format: f).image { _ in
            w.drawHierarchy(in: w.bounds, afterScreenUpdates: true)
        }
        try? img.pngData()?.write(to: dir.appendingPathComponent(look.name + "_" + name + ".png"))
        vc.presentedViewController?.dismiss(animated: false)
        w.isHidden = true
        w.rootViewController = nil
    }

    /// Tall enough for all of a screen; the body fills a phone, so it gets the height of a real one.
    private static func height(_ name: String, _ width: CGFloat) -> CGFloat {
        switch name {
        case "c-athlete": return 2700 // over 2730 the 3x picture comes out empty
        case "body", "body-none", "body-many": return width < 375 ? 568 : width == 375 ? 667 : 852
        default: return 2200
        }
    }

    /// The hardest data a real team could have.
    private static func stress(_ s: Store) {
        s.seedPut(Store.athletes, ["id": "demo_ivan", "name": "Maksimilijan Aleksandrović-Petrović"])
        // the coach's own option that the body doesn't have
        var form = Model.defaultQuestionnaire()
        form["questions"][3]["options"].append("Lakat")
        s.seedPut(Store.config, form)
        s.seedPut(Store.config, ["id": .str(Groups.doc), "groups": .arr([
            ["id": "g1", "name": "Sprinteri i prepone", "members": [.str(Demo.me), "demo_ivan", "demo_petra"]],
            ["id": "g2", "name": "Skakači", "members": ["demo_luka", "demo_marko"]],
        ])])
        for var ses in s.all(Store.sessions) {
            var items = ses["items"].list
            for i in items.indices {
                switch items[i].string("type") {
                case "run":
                    items[i]["per"] = [Demo.me: ["rest": "4:30"], "demo_petra": ["target": "1:12"],
                                       "demo_ivan": ["distance": "300", "reps": "4", "target": "1:38", "rest": "5:00"]]
                case "gym":
                    items[i]["per"] = [Demo.me: ["kg": "105", "kgs": "105;105;94.5;94.5"],
                                       "demo_ivan": ["sets": "5", "reps": "3", "kg": "122.5", "rpe": "8.5"]]
                case "gps":
                    items[i]["per"] = [Demo.me: ["km": "10", "pace": "4:55"]]
                default: break
                }
            }
            ses["items"] = .arr(items)
            s.seedPut(Store.sessions, ses)
        }
        s.seedDone()
    }
}

/// The moving body as a row of pictures: how it comes in, and how red spreads from a finger on the left calf.
struct BodySteps: View {
    private let start = 1_000_000.0
    private let frames = [CGRect(x: 4, y: 8, width: 80, height: 187), CGRect(x: 90, y: 8, width: 80, height: 187)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.fixed(174)), GridItem(.fixed(174))], spacing: 6) {
                ForEach([150.0, 350, 700, 1000, 1300, 1600], id: \.self) { ms in step("ulaz \(Int(ms)) ms", BodyStage(art, Sore(), calm: false, born: start), ms) }
                ForEach([30.0, 90, 160, 240, 340, 520], id: \.self) { ms in step("dodir \(Int(ms)) ms", touched(), ms) }
            }
        }
        .background(Color(hex: 0x131619))
    }

    private var art: BodyArt { BodyArt.shared! }

    private func touched() -> BodyStage {
        let s = BodyStage(art, Sore(), calm: false, born: 0)
        var on = Sore()
        on["listovi"] = .both
        s.aim(on, view: BodyArt.back, point: CGPoint(x: 205, y: 1010), now: start)
        s.circle(CGPoint(x: 90 + 205 * 80 / 600, y: 8 + 1010 * 187 / 1403), now: start)
        return s
    }

    private func step(_ name: String, _ stage: BodyStage, _ ms: Double) -> some View {
        VStack(spacing: 2) {
            BodyScene(stage: stage, frames: frames, now: start + ms).frame(width: 174, height: 204)
            Text(name).font(.system(size: 11)).foregroundColor(.white)
        }
    }
}

struct SheetsView: View {
    @State private var now = "…"
    var body: some View {
        Text(now).font(.system(size: 20)).task { await Sheets.run { now = $0 } }
    }
}
#endif
