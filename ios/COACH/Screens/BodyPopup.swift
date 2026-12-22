import SwiftUI
import UIKit

/// "Što je upaljeno?" (BodyPopup.java): the body from the front and from behind slides up over the questionnaire; tap
/// what hurts. Dark in both themes. Every tap is kept at once, so the button, the ✕, the dimmed page and a pull on the
/// title all just close it. It never scrolls: the bodies take the room that's left. With VoiceOver or Switch Control on
/// there is a plain list of muscles instead of the picture.
struct BodyPopup: View {
    let changed: (Sore) -> Void
    /// It starts to slide away; then it's gone.
    let closing: () -> Void
    let closed: () -> Void

    @State private var sore: Sore
    @StateObject private var stage: BodyStage
    @State private var open = false
    @State private var leaving = false
    /// How far down the title is pulled, while the finger holds it.
    @State private var pull: CGFloat = 0
    @GestureState private var pulling = false
    /// The name just added, to be scrolled into view.
    @State private var fresh: String?
    @State private var bubble: Bubble?
    @State private var hide: Task<Void, Never>?
    /// The finger is down and nothing is chosen yet.
    @State private var aiming = false
    @GestureState private var down = false
    /// The page over the questionnaire may end a few points above the bottom of the screen (iPhone 17 Pro Max with
    /// iOS 26.2), so the dark is drawn this much past its edges.
    private static let past: CGFloat = 60
    private let calm = UIAccessibility.isReduceMotionEnabled
    private let spoken = UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning

    init(art: BodyArt, sore: Sore, changed: @escaping (Sore) -> Void, closing: @escaping () -> Void, closed: @escaping () -> Void) {
        self.changed = changed
        self.closing = closing
        self.closed = closed
        _sore = State(initialValue: sore)
        _stage = StateObject(wrappedValue: BodyStage(art, sore, calm: UIAccessibility.isReduceMotionEnabled))
    }

    var body: some View {
        GeometryReader { g in
            let fit = Fit(g.size, bottom: g.safeAreaInsets.bottom)
            ZStack(alignment: .bottom) {
                Color(hex: 0x050608).opacity(open ? 0.66 : 0)
                    .padding(-Self.past)
                    .animation(calm ? nil : .easeOut(duration: 0.28), value: open)
                    .onTapGesture { dismiss() }
                    .accessibilityHidden(true)
                sheet(fit)
                    .offset(y: open ? pull : fit.height + Self.past)
                    .animation(calm ? nil : .timingCurve(0.2, 0.85, 0.25, 1, duration: open ? 0.4 : 0.3), value: open)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .ignoresSafeArea()
        }
        .allowsHitTesting(!leaving)
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { open = true }
    }

    private func dismiss() {
        if leaving { return }
        leaving = true
        closing()
        open = false
        if calm { closed() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { closed() } }
    }

    private func set(_ key: String, _ side: Side?) {
        sore[key] = side
        UISelectionFeedbackGenerator().selectionChanged()
        changed(sore)
    }

    // MARK: the sheet

    private func sheet(_ fit: Fit) -> some View {
        VStack(spacing: 0) {
            head.frame(height: fit.head)
            if spoken {
                list.frame(height: fit.stage)
            } else {
                board(fit)
            }
            Text(hint).font(C.text(14)).foregroundColor(Color(hex: 0xB9C0C4))
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(height: fit.hint)
                .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 8)
            names(fit).frame(height: fit.names)
            done.padding(.horizontal, 14).padding(.top, 8)
            Spacer(minLength: 0)
        }
        .frame(width: fit.width, height: fit.height)
        .background(Night())
        .background(alignment: .bottom) { Night.floor.frame(height: Self.past).offset(y: Self.past) }
    }

    private var head: some View {
        HStack(spacing: 10) {
            Text("ŠTO JE UPALJENO?").font(C.display(18)).tracking(0.3).foregroundColor(Color(hex: 0xF2F4F3))
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.white.opacity(0.09)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Zatvori")
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.top, 10).padding(.bottom, 2)
        .contentShape(Rectangle())
        // measured on the screen: the title itself moves with the finger
        .gesture(DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($pulling) { _, held, _ in held = true }
            .onChanged { pull = max(0, $0.translation.height) }
            .onEnded { if $0.translation.height > 90 || $0.predictedEndTranslation.height > 240 { dismiss() } })
        .onChange(of: pulling) { still in
            // let go too soon, or a call took the finger away: it slides back up
            if !still && !leaving { withAnimation(.easeOut(duration: 0.2)) { pull = 0 } }
        }
    }

    private var hint: String {
        if sore.isEmpty { return "Stisni mišić koji te boli." }
        let both = sore.marks.contains { $0.side == .both && BodyMap.sided($0.key) }
        return both ? "Boli samo jedna strana? Stisni zdravu." : "Stisni još ako treba."
    }

    private var done: some View {
        let none = sore.isEmpty
        return Button { dismiss() } label: {
            Text(none ? "ZATVORI" : "GOTOVO · \(sore.count)").font(C.display(16)).tracking(0.5)
                .foregroundColor(none ? Color(hex: 0xDDE1E0) : C.night)
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Capsule().fill(none ? Color.clear : C.coral))
                .overlay(Capsule().strokeBorder(Color.white.opacity(none ? 0.28 : 0), lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// The names of what's lit: one row that scrolls sideways, or rows under each other when there's height to spare.
    private func names(_ fit: Fit) -> some View {
        ScrollViewReader { all in
            ScrollView(fit.rows ? .vertical : .horizontal, showsIndicators: false) {
                chips(fit)
                    .animation(calm ? nil : .spring(response: 0.3, dampingFraction: 0.65), value: sore)
            }
            .onChange(of: fresh) { key in
                guard let key = key else { return }
                DispatchQueue.main.async { withAnimation(calm ? nil : .easeOut(duration: 0.25)) { all.scrollTo(key) } }
            }
        }
    }

    @ViewBuilder private func chips(_ fit: Fit) -> some View {
        if fit.rows {
            FlowLayout(spacing: 7, center: true) { ForEach(sore.marks) { chip($0) } }
                .frame(width: fit.width - 28).frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 7) { ForEach(sore.marks) { chip($0) } }
                .padding(.horizontal, 14).padding(.vertical, 3).frame(minWidth: fit.width)
        }
    }

    private func chip(_ m: Sore.Mark) -> some View {
        let name = BodyMap.label(m.key, m.side)
        return Button {
            set(m.key, nil)
            fresh = nil
            stage.aim(sore)
        } label: {
            HStack(spacing: 9) {
                Text(name).font(C.bold(14)).lineLimit(1).fixedSize()
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
            }
            .foregroundColor(Color(hex: 0xFFE3DF))
            .padding(.leading, 14).padding(.trailing, 12).frame(height: 38)
            .background(Capsule().fill(C.coral.opacity(0.17)))
            .overlay(Capsule().strokeBorder(C.coral.opacity(0.6), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Makni " + BodyMap.lower(name))
        .transition(.scale(scale: 0.7).combined(with: .opacity))
    }

    // MARK: with VoiceOver: every muscle by name; tap on, then left only, right only, off

    private var list: some View {
        ScrollView {
            FlowLayout(spacing: 8) {
                ForEach(BodyMap.muscles, id: \.key) { m in
                    let side = sore[m.key]
                    Button {
                        let next = BodyMap.turn(side, sided: m.sided)
                        set(m.key, next)
                        UIAccessibility.post(notification: .announcement, argument: m.label(next ?? .both) + (next == nil ? ", nije označeno" : ", upaljeno"))
                    } label: {
                        Text(m.label(side ?? .both)).font(C.bold(15)).foregroundColor(.white)
                            .padding(.horizontal, 14).frame(minHeight: 48)
                            .background(Capsule().fill(side == nil ? Color.white.opacity(0.09) : C.coral.opacity(0.35)))
                            .overlay(Capsule().strokeBorder(side == nil ? Color.white.opacity(0.2) : C.coral, lineWidth: 1.2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(m.label(side ?? .both) + (side == nil ? ", nije označeno" : ", upaljeno"))
                }
            }
            .padding(.vertical, 8)
        }
        .padding(.horizontal, 14)
    }

    // MARK: the two bodies and the finger

    private func board(_ fit: Fit) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<2, id: \.self) { v in
                Text(v == BodyArt.front ? "NAPRIJED" : "STRAGA").font(C.heavy(12)).tracking(1.6).foregroundColor(Color(hex: 0xA9B1B6))
                    .lineLimit(1)
                    .frame(width: fit.bodies[v].width + 40, height: fit.caption)
                    .offset(x: fit.bodies[v].minX - 20, y: fit.bodies[v].minY - fit.caption)
            }
            TimelineView(.animation(minimumInterval: Shot.frame, paused: calm)) { t in
                BodyScene(stage: stage, frames: fit.bodies, now: BodyStage.ms(t.date), version: stage.version)
            }
            ForEach(0..<2, id: \.self) { v in
                Color.clear
                    .frame(width: fit.bodies[v].width, height: fit.bodies[v].height)
                    .accessibilityElement()
                    .accessibilityLabel(v == BodyArt.front ? "Tijelo sprijeda" : "Tijelo straga")
                    .accessibilityIdentifier(v == BodyArt.front ? "tijelo-sprijeda" : "tijelo-straga")
                    .offset(x: fit.bodies[v].minX, y: fit.bodies[v].minY)
            }
            if let b = bubble {
                BubbleView(bubble: b, room: fit.width)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .frame(width: fit.width, height: fit.stage, alignment: .topLeading)
        .animation(calm ? nil : .linear(duration: 0.14), value: bubble == nil)
        .contentShape(Rectangle())
        .gesture(finger(fit))
        .onChange(of: down) { still in
            // a call or a system gesture took the finger away: nothing is chosen
            if !still && aiming {
                aiming = false
                stage.press(nil, [])
                say(nil)
            }
        }
    }

    /// Press shows the muscle and its name, slide to another one, let go to choose.
    private func finger(_ fit: Fit) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($down) { _, held, _ in held = true }
            .onChanged { over($0.location, fit) }
            .onEnded { pick($0.location, fit) }
    }

    /// The body, the muscle and the place on the picture under a point of the stage.
    private func find(_ p: CGPoint, _ fit: Fit) -> (view: Int, spot: BodyArt.Spot, point: CGPoint)? {
        for v in 0..<2 where fit.bodies[v].contains(p) {
            let f = fit.bodies[v]
            let x = (p.x - f.minX) / f.width, y = (p.y - f.minY) / f.height
            guard let spot = stage.art.find(v, x, y) else { return nil }
            return (v, spot, CGPoint(x: x * BodyArt.size.width, y: y * BodyArt.size.height))
        }
        return nil
    }

    private func over(_ p: CGPoint, _ fit: Fit) {
        aiming = true
        guard let hit = find(p, fit) else {
            stage.press(nil, [])
            say(nil)
            return
        }
        // a dark muscle lights up on both sides, so both answer to the finger; later only the tapped side does
        let side: Side = sore[hit.spot.key] == nil ? .both : hit.spot.side
        stage.press(hit.view, stage.art.pieces(hit.view, hit.spot.key, side))
        say(BodyMap.label(hit.spot.key, side), p)
    }

    private func pick(_ p: CGPoint, _ fit: Fit) {
        aiming = false
        stage.press(nil, [])
        guard let hit = find(p, fit) else {
            say(nil)
            return
        }
        let key = hit.spot.key
        let next = BodyMap.next(sore[key], hit.spot.side)
        set(key, next)
        fresh = next == nil ? nil : key
        stage.aim(sore, view: hit.view, point: hit.point)
        stage.circle(p)
        switch next {
        case nil: say("Ugašeno: " + BodyMap.lower(BodyMap.label(key, hit.spot.side)), p, seconds: 0.8)
        case .both?: say(BodyMap.label(key, .both), p, seconds: 1.1)
        case let side?: say("Samo " + BodyMap.lower(BodyMap.label(key, side)), p, seconds: 1.1)
        }
    }

    /// The name above the finger; nil hides it.
    private func say(_ text: String?, _ p: CGPoint = .zero, seconds: Double = 0) {
        hide?.cancel()
        bubble = text.map { Bubble(text: $0, at: p) }
        if seconds == 0 { return }
        hide = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled { bubble = nil }
        }
    }
}

/// Sizes of the popup on this phone.
private struct Fit {
    let width: CGFloat
    let height: CGFloat
    let head: CGFloat = 56
    /// Height of the part with the bodies, of the word above a body, of the hint and of the names.
    let stage: CGFloat
    let caption: CGFloat
    let hint: CGFloat
    let names: CGFloat
    /// Room for two rows of names.
    let rows: Bool
    /// Where the two bodies stand on the stage.
    let bodies: [CGRect]

    /// room: the screen without the status bar and the bar at the bottom.
    init(_ room: CGSize, bottom: CGFloat) {
        width = min(room.width, 560)
        caption = (14.4 * C.zoom).rounded(.up) + 7
        hint = (17 * C.zoom).rounded(.up)
        let all = room.height + bottom - 10, below: CGFloat = bottom > 0 ? bottom + 4 : 14
        let cell = (width - 12) / 2
        let tallest = (cell - 2) * BodyArt.size.height / BodyArt.size.width
        let need = tallest + caption + 14
        // two rows of names only when the body is as wide as it can be anyway; the area keeps its height, so the body never jumps
        let rest = all - head - (hint + 14) - (52 + 8) - below
        rows = rest - 84 >= need
        names = rows ? 84 : 44
        stage = max(0, min(rest - names, need + 64))
        height = all - (rest - names - stage)
        let tall = max(1, min(stage - caption - 14, tallest)), wide = tall * BodyArt.size.width / BodyArt.size.height
        let top = max(0, (stage - caption - tall) / 2) + caption
        bodies = [0, 1].map { v in CGRect(x: 6 + CGFloat(v) * cell + (cell - wide) / 2, y: top, width: wide, height: tall) }
    }
}

private struct Bubble: Equatable {
    let text: String
    let at: CGPoint
}

private struct BubbleView: View {
    let bubble: Bubble
    /// Width of the stage: the box stays on it.
    let room: CGFloat

    var body: some View {
        let font = UIFont.systemFont(ofSize: 14 * C.zoom, weight: .semibold)
        let text = (bubble.text as NSString).size(withAttributes: [.font: font])
        let w = min(room - 16, text.width.rounded(.up) + 26), h = text.height.rounded(.up) + 14 + BubbleShape.point
        let x = max(8, min(room - w - 8, bubble.at.x - w / 2)), y = max(-6, bubble.at.y - h - 30)
        Text(bubble.text).font(C.bold(14)).foregroundColor(C.night).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 8).padding(.bottom, BubbleShape.point)
            .frame(width: w, height: h)
            .background(BubbleShape(tip: bubble.at.x - x).fill(Color.white).shadow(color: .black.opacity(0.35), radius: 6, y: 3))
            .offset(x: x, y: y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// White box with a small point at the finger.
private struct BubbleShape: Shape {
    static let point: CGFloat = 6
    let tip: CGFloat

    func path(in r: CGRect) -> Path {
        let round: CGFloat = 10, low = r.maxY - Self.point
        let at = max(r.minX + 18, min(r.maxX - 18, r.minX + tip))
        var p = Path()
        p.move(to: CGPoint(x: r.minX + round, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: low), radius: round)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: low), tangent2End: CGPoint(x: r.minX, y: low), radius: round)
        p.addLine(to: CGPoint(x: at + 7, y: low))
        p.addLine(to: CGPoint(x: at, y: r.maxY))
        p.addLine(to: CGPoint(x: at - 7, y: low))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: low), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: round)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: round)
        p.closeSubpath()
        return p
    }
}

/// The dark room behind the bodies, with a soft light in the middle.
private struct Night: View {
    /// The colour it ends with at the bottom.
    static let floor = Color(hex: 0x0F1214)

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
        Canvas { c, s in
            let wall = Gradient(stops: [.init(color: Color(hex: 0x1B1F23), location: 0), .init(color: Color(hex: 0x131619), location: 0.58),
                                        .init(color: Self.floor, location: 1)])
            let light = Gradient(stops: [.init(color: Color(hex: 0x748694).opacity(0.36), location: 0), .init(color: Color(hex: 0x3C464E).opacity(0.13), location: 0.62),
                                         .init(color: Color(hex: 0x3C464E).opacity(0), location: 1)])
            c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(wall, startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height)))
            var k = c
            k.translateBy(x: s.width * 0.5, y: s.height * 0.4)
            k.scaleBy(x: s.width * 0.56, y: s.height * 0.44)
            k.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(light, center: .zero, startRadius: 0, endRadius: 1))
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(stops: [.init(color: .white.opacity(0.14), location: 0), .init(color: .white.opacity(0), location: 0.04)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

// MARK: over the whole screen, with the page still visible behind it

extension View {
    func seeThrough() -> some View { modifier(SeeThrough()) }
}

private struct SeeThrough: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationBackground(.clear)
        } else {
            content.background(ClearCover())
        }
    }
}

/// Before iOS 16.4 a full-screen page can only be made see-through from the inside.
private struct ClearCover: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        DispatchQueue.main.async { v.superview?.superview?.backgroundColor = .clear }
        return v
    }

    func updateUIView(_ v: UIView, context: Context) {}
}
