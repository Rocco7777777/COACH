import SwiftUI

/// The two living bodies of the popup (BodyView.java): they rise from the floor, a red light runs down them once, red
/// spreads from the finger, lit muscles glow and the bodies breathe. Every picture is worked out from the time alone, so
/// any moment of it can be drawn again. With Reduce Motion on nothing moves.
final class BodyStage: ObservableObject {
    /// How long things take, in milliseconds.
    private enum Long {
        static let rise = 500.0, reveal = 460.0, fade = 190.0, sweep = 1250.0, pulse = 1700.0, breath = 4600.0, ring = 500.0
    }

    /// A lit piece: since when the red spreads and from where (picture pixels).
    private struct Lit {
        let piece: String
        let start: Double
        let from: CGPoint
    }

    /// A piece going dark: since when.
    private struct Leaving {
        let piece: String
        let start: Double
    }

    let art: BodyArt
    let calm: Bool
    /// Changes with every touch, so a picture without a clock is drawn again too.
    @Published private(set) var version = 0
    private let born: Double
    private var on: [[Lit]] = [[], []]
    private var off: [[Leaving]] = [[], []]
    private var pressed: [[String]] = [[], []]
    private var ring: (at: CGPoint, start: Double)?

    /// Milliseconds, the clock of everything here.
    static func ms(_ d: Date = Date()) -> Double { d.timeIntervalSinceReferenceDate * 1000 }

    /// What is marked when the popup opens is simply lit.
    init(_ art: BodyArt, _ sore: Sore, calm: Bool, born: Double = BodyStage.ms()) {
        self.art = art
        self.calm = calm
        self.born = born
        for v in 0..<2 { on[v] = art.pieces(v, sore).map { Lit(piece: $0, start: 0, from: .zero) } }
    }

    // MARK: what happens

    /// The choice changed. view and point: the finger was on this body there (picture pixels), so the red spreads from
    /// there and a moment later from the same place on the other side; elsewhere it follows from the middle of a muscle.
    func aim(_ sore: Sore, view: Int? = nil, point: CGPoint = .zero, now: Double = BodyStage.ms()) {
        for v in 0..<2 {
            let want = art.pieces(v, sore)
            off[v].removeAll { now - $0.start >= Long.fade || want.contains($0.piece) }
            if !calm { off[v] += on[v].filter { !want.contains($0.piece) }.map { Leaving(piece: $0.piece, start: now) } }
            on[v].removeAll { !want.contains($0.piece) }
            for piece in want where !isOn(v, piece) {
                let r = art.place(v, piece)
                var from = CGPoint(x: r.midX, y: r.midY), wait = 140.0
                if v == view {
                    let near = point.x > r.minX - 40 && point.x < r.maxX + 40
                    from = CGPoint(x: near ? point.x : BodyArt.size.width - point.x, y: point.y)
                    wait = near ? 0 : 70
                }
                from.x = max(r.minX + 4, min(r.maxX - 4, from.x))
                from.y = max(r.minY + 4, min(r.maxY - 4, from.y))
                on[v].append(Lit(piece: piece, start: calm ? 0 : now + wait, from: from))
            }
        }
        version += 1
    }

    /// The pieces under a finger that is still down.
    func press(_ view: Int?, _ pieces: [String]) {
        let next: [[String]] = (0..<2).map { $0 == view ? pieces : [] }
        if next == pressed { return }
        pressed = next
        version += 1
    }

    /// A circle that grows from the finger; at is a point of the stage.
    func circle(_ at: CGPoint, now: Double = BodyStage.ms()) {
        if !calm { ring = (at, now) }
    }

    private func isOn(_ v: Int, _ piece: String) -> Bool { on[v].contains { $0.piece == piece } }

    // MARK: one picture

    /// frames: where the two bodies stand on the stage.
    func draw(_ c: GraphicsContext, _ frames: [CGRect], _ now: Double) {
        for v in 0..<2 { figure(c, frames[v], v, now) }
        guard let r = ring else { return }
        let t = (now - r.start) / Long.ring
        if t < 0 || t >= 1 { return }
        let e = 1 - (1 - t) * (1 - t), k = CGFloat(0.18 + 0.97 * e), radius = 31 * k
        let circle = Path(ellipseIn: CGRect(x: r.at.x - radius, y: r.at.y - radius, width: 2 * radius, height: 2 * radius))
        c.stroke(circle, with: .color(Color(hex: 0xFFE1DC).opacity(0.95 * (1 - e))), lineWidth: 2 * k)
    }

    private func figure(_ c: GraphicsContext, _ f: CGRect, _ v: Int, _ now: Double) {
        // one after the other
        let come = calm ? 1 : Self.curve((now - born - (v == BodyArt.front ? 120 : 200)) / Long.rise)
        if come <= 0 { return }
        var k = c
        k.opacity = come
        // the shadow it stands on
        var floor = k
        floor.translateBy(x: f.midX, y: f.maxY - f.height * 0.004)
        floor.scaleBy(x: f.width * 0.45, y: f.height * 0.028)
        floor.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                   with: .radialGradient(Self.shadow, center: .zero, startRadius: 0, endRadius: 1))
        k.translateBy(x: f.minX, y: f.minY + CGFloat(16 * (1 - come)))
        let grown = CGFloat(0.965 + 0.035 * come)
        scale(&k, grown, grown, about: CGPoint(x: f.width / 2, y: f.height / 2))
        if !calm {
            let b = CGFloat(Self.wave(now - born, Long.breath))
            scale(&k, 1 + 0.005 * b, 1 + 0.0085 * b, about: CGPoint(x: f.width / 2, y: f.height * 0.98))
        }
        // which side is which: seen from the front the athlete's right is on the left
        let front = v == BodyArt.front
        k.draw(side(front ? "D" : "L"), at: CGPoint(x: f.width * 0.09, y: f.height * 0.095), anchor: .topLeading)
        k.draw(side(front ? "L" : "D"), at: CGPoint(x: f.width * 0.91, y: f.height * 0.095), anchor: .topTrailing)
        k.scaleBy(x: f.width / BodyArt.size.width, y: f.height / BodyArt.size.height)
        if come < 1 {
            k.drawLayer { flesh($0, v, now) } // fades in as one picture
        } else {
            flesh(k, v, now)
        }
    }

    private func side(_ letter: String) -> Text { Text(letter).font(C.heavy(12)).foregroundColor(Color(hex: 0x8D969C)) }

    private func scale(_ c: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, about p: CGPoint) {
        c.translateBy(x: p.x, y: p.y)
        c.scaleBy(x: x, y: y)
        c.translateBy(x: -p.x, y: -p.y)
    }

    /// The body and its muscles, in picture pixels.
    private func flesh(_ c: GraphicsContext, _ v: Int, _ now: Double) {
        c.draw(art.base[v], in: BodyArt.whole)
        let light = calm ? 0.8 : 0.42 + 0.53 * Self.wave(now - born, 2 * Long.pulse)
        for l in on[v] { glow(c, v, l.piece, light * Self.unit((now - l.start) / Long.reveal)) }
        for l in off[v] { glow(c, v, l.piece, light * Self.unit(1 - (now - l.start) / Long.fade)) }
        for l in off[v] { muscle(c, v, l.piece, Self.unit(1 - (now - l.start) / Long.fade)) }
        for l in on[v] {
            let t = (now - l.start) / Long.reveal
            if t < 1 { spread(c, v, l, t) } else { muscle(c, v, l.piece, pressed[v].contains(l.piece) ? 0.5 : 1) }
        }
        for p in pressed[v] where !isOn(v, p) { muscle(c, v, p, 0.42) }
        let t = (now - born - 380) / Long.sweep - (v == BodyArt.back ? 0.05 : 0)
        if !calm && t > 0 && t < 1 { sweep(c, v, t) }
    }

    private func muscle(_ c: GraphicsContext, _ v: Int, _ piece: String, _ alpha: Double) {
        if alpha <= 0 { return }
        var k = c
        k.opacity = alpha
        k.draw(art.muscle(v, piece), in: art.place(v, piece))
    }

    private func glow(_ c: GraphicsContext, _ v: Int, _ piece: String, _ alpha: Double) {
        if alpha <= 0 { return }
        let (picture, at) = art.glow(v, piece)
        var k = c
        k.opacity = alpha
        k.blendMode = .screen
        k.draw(picture, in: at)
    }

    /// Red fills the muscle from the finger outwards behind a light edge.
    private func spread(_ c: GraphicsContext, _ v: Int, _ l: Lit, _ t: Double) {
        muscle(c, v, l.piece, 0.34)
        if t <= 0 { return }
        let r = art.place(v, l.piece), o = l.from
        let far: CGFloat = hypot(max(o.x - r.minX, r.maxX - o.x), max(o.y - r.minY, r.maxY - o.y)) / 0.7
        let radius: CGFloat = max(2, far * CGFloat(1 - pow(1 - t, 2.4)))
        let disc = Path(ellipseIn: CGRect(x: o.x - radius, y: o.y - radius, width: 2 * radius, height: 2 * radius))
        var k = c
        k.clipToLayer { $0.fill(disc, with: .radialGradient(Self.hole, center: o, startRadius: 0, endRadius: radius)) }
        k.drawLayer { red in
            muscle(red, v, l.piece, 1)
            red.blendMode = .sourceAtop
            red.fill(Path(r), with: .radialGradient(Self.edge, center: o, startRadius: 0, endRadius: radius))
        }
    }

    /// A red light runs once from head to toe: this is where you tap.
    private func sweep(_ c: GraphicsContext, _ v: Int, _ t: Double) {
        let y = CGFloat(-0.1 + 1.3 * t) * BodyArt.size.height
        var k = c
        k.clipToLayer {
            $0.fill(Path(BodyArt.whole), with: .linearGradient(Self.band, startPoint: CGPoint(x: 0, y: y - 300), endPoint: CGPoint(x: 0, y: y + 52)))
        }
        k.draw(art.allRed[v], in: BodyArt.whole)
    }

    // MARK: shades and curves

    private static func stops(_ s: [(Color, CGFloat)]) -> Gradient { Gradient(stops: s.map { Gradient.Stop(color: $0.0, location: $0.1) }) }

    private static let shadow = stops([(.black.opacity(0.72), 0), (.black.opacity(0.28), 0.6), (.black.opacity(0), 1)])
    private static let hole = stops([(.black, 0), (.black, 0.7), (.black.opacity(0), 1)])
    private static let light = Color(hex: 0xFFE2D8)
    private static let edge = stops([(light.opacity(0), 0), (light.opacity(0), 0.55), (light.opacity(0.85), 0.775), (light.opacity(0), 1)])
    private static let band = stops([(.black.opacity(0), 0), (.black.opacity(0.92), 0.8), (.black.opacity(0), 1)])

    /// 0 to 1 and back in one period, soft at both ends.
    private static func wave(_ t: Double, _ period: Double) -> Double { (1 - cos(2 * .pi * t / period)) / 2 }

    private static func unit(_ v: Double) -> Double { max(0, min(1, v)) }

    /// cubic-bezier(.2, .8, .3, 1): quick at first, then it settles.
    private static func curve(_ t: Double) -> Double {
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        func at(_ s: Double, _ a: Double, _ b: Double) -> Double { ((1 - 3 * b + 3 * a) * s + 3 * b - 6 * a) * s * s + 3 * a * s }
        var low = 0.0, high = 1.0
        for _ in 0..<16 {
            let middle = (low + high) / 2
            if at(middle, 0.2, 0.3) < t { low = middle } else { high = middle }
        }
        return at(low, 0.8, 1)
    }
}

/// Both bodies at one moment.
struct BodyScene: View {
    let stage: BodyStage
    let frames: [CGRect]
    let now: Double
    var version = 0

    var body: some View {
        Canvas { c, _ in stage.draw(c, frames, now) }
    }
}
