import SwiftUI
import UIKit

/// The pictures of the body (Resources/Body, the same drawing as in the Android app). For the front and the back: the
/// grey body, all red muscles packed in one sheet with their places in sprites.json, and a small map that says which
/// muscle is under a finger. A muscle with two sides has two pieces, "listovi:l" and "listovi:r", by the VIEWER's half:
/// seen from the front, the left half is the athlete's right side.
final class BodyArt {
    static let front = 0, back = 1
    /// Size of the body picture; every place in sprites.json is in these pixels.
    static let size = CGSize(width: 600, height: 1403)
    static let whole = CGRect(origin: .zero, size: size)

    /// Read once. nil when the pictures can't be read; the question then falls back to chips.
    static let shared: BodyArt? = BodyArt()

    /// Reads the pictures ahead of time, so the first tap on DA doesn't wait for them.
    static func preload() {
        DispatchQueue.global(qos: .userInitiated).async { _ = shared }
    }

    private static let views = ["front", "back"]
    private static let hitWidth = 150, hitHeight = 350, hitRight = 32

    /// A muscle under the finger and the athlete's side.
    struct Spot: Equatable {
        let key: String
        let side: Side
    }

    let base: [Image]
    /// Every muscle red at once, for the light that runs down the body.
    let allRed: [Image]
    private let body: [UIImage]
    private let muscles: [[String: UIImage]]
    private let places: [[String: CGRect]]
    private let hit: [[UInt8]]
    private var glows: [[String: (Image, CGRect)]] = [[:], [:]]

    private init?() {
        guard let url = Bundle.main.url(forResource: "sprites", withExtension: "json"),
              let data = try? Data(contentsOf: url), let sprites = try? JSON(data: data) else { return nil }
        var body: [UIImage] = [], muscles: [[String: UIImage]] = [], places: [[String: CGRect]] = [], all: [Image] = [], hit: [[UInt8]] = []
        for v in Self.views {
            guard let grey = Self.picture("base-" + v), let sheet = Self.picture("heat-" + v)?.cgImage,
                  let map = Bundle.main.url(forResource: "hit-" + v, withExtension: "bin").flatMap({ try? Data(contentsOf: $0) }),
                  map.count == Self.hitWidth * Self.hitHeight else { return nil }
            var pieces: [String: UIImage] = [:], at: [String: CGRect] = [:]
            for (name, p) in sprites[v].dict {
                // x, y in the sheet, width, height, x, y on the body
                let n = p.list.map { CGFloat($0.doubleValue()) }
                guard n.count == 6, let cut = sheet.cropping(to: CGRect(x: n[0], y: n[1], width: n[2], height: n[3])) else { return nil }
                pieces[name] = UIImage(cgImage: cut)
                at[name] = CGRect(x: n[4], y: n[5], width: n[2], height: n[3])
            }
            let half = CGAffineTransform(scaleX: 0.5, y: 0.5)
            let red = Self.render(Self.size.applying(half)) { _ in
                for (name, p) in pieces { p.draw(in: at[name]!.applying(half)) }
            }
            body.append(grey)
            muscles.append(pieces)
            places.append(at)
            all.append(Image(uiImage: red))
            hit.append([UInt8](map))
        }
        self.body = body
        self.base = body.map { Image(uiImage: $0) }
        self.muscles = muscles
        self.places = places
        self.allRed = all
        self.hit = hit
    }

    /// A picture unpacked into memory at its own size, so cutting pieces out of it and drawing it cost nothing more.
    private static func picture(_ name: String) -> UIImage? {
        guard let path = Bundle.main.path(forResource: name, ofType: "webp"), let p = UIImage(contentsOfFile: path), let raw = p.cgImage else { return nil }
        let size = CGSize(width: raw.width, height: raw.height)
        return render(size) { _ in UIImage(cgImage: raw).draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// One pixel per point.
    private static func render(_ size: CGSize, _ draw: (CGContext) -> Void) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = false
        f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: f).image { draw($0.cgContext) }
    }

    /// The text that has to come with the drawing.
    static var licence: String {
        guard let url = Bundle.main.url(forResource: "LICENSE-tijelo", withExtension: "txt"),
              let t = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: which pieces, and what is under a finger

    /// The pieces of a muscle in one view: none when it isn't seen from there, one or two by side.
    func pieces(_ view: Int, _ key: String, _ side: Side) -> [String] {
        let all = places[view]
        if all[key] != nil { return [key] }
        guard all[key + ":l"] != nil else { return [] }
        let left = key + (view == Self.front ? ":r" : ":l"), right = key + (view == Self.front ? ":l" : ":r")
        switch side {
        case .both: return [left, right]
        case .left: return [left]
        case .right: return [right]
        }
    }

    func pieces(_ view: Int, _ on: Sore) -> [String] { on.marks.flatMap { pieces(view, $0.key, $0.side) } }

    /// Every piece there is, for the checks.
    func names(_ view: Int) -> [String] { places[view].keys.sorted() }

    /// x and y from 0 to 1 across the body; nil on the head, the hands and next to the body.
    func find(_ view: Int, _ x: CGFloat, _ y: CGFloat) -> Spot? {
        guard x >= 0, y >= 0, x < 1, y < 1 else { return nil }
        let row = Int(y * CGFloat(Self.hitHeight)), column = Int(x * CGFloat(Self.hitWidth))
        let h = Int(hit[view][row * Self.hitWidth + column])
        let i = h % Self.hitRight - 1
        guard BodyMap.muscles.indices.contains(i) else { return nil }
        let m = BodyMap.muscles[i]
        let onRight = h >= Self.hitRight
        return Spot(key: m.key, side: !m.sided ? .both : onRight == (view == Self.front) ? .left : .right)
    }

    /// Where a piece is on the body picture.
    func place(_ view: Int, _ piece: String) -> CGRect { places[view][piece] ?? .zero }

    // MARK: drawing

    func muscle(_ view: Int, _ piece: String) -> Image { Image(uiImage: muscles[view][piece] ?? UIImage()) }

    /// The soft red light around a lit muscle: its shape blurred, at a quarter of the size, and where that goes.
    func glow(_ view: Int, _ piece: String) -> (Image, CGRect) {
        if let g = glows[view][piece] { return g }
        let r = place(view, piece), k: CGFloat = 4, room: CGFloat = 24
        let small = CGSize(width: max(1, r.width / k), height: max(1, r.height / k))
        let size = CGSize(width: small.width + 2 * room, height: small.height + 2 * room)
        let picture = Self.render(size) { c in
            // the muscle itself is drawn next to the picture, only its shadow falls into it
            c.setShadow(offset: CGSize(width: size.width, height: 0), blur: 13.7, color: UIColor(hex: 0xFF4A3A).cgColor)
            muscles[view][piece]?.draw(in: CGRect(x: room - size.width, y: room, width: small.width, height: small.height))
        }
        let g = (Image(uiImage: picture), CGRect(x: r.minX - room * k, y: r.minY - room * k, width: size.width * k, height: size.height * k))
        glows[view][piece] = g
        return g
    }

    /// A small body that stands still, for the cards.
    func still(_ view: Int, _ on: Sore, height: CGFloat) -> UIImage {
        let k = height / Self.size.height
        let scale = CGAffineTransform(scaleX: k, y: k)
        let size = Self.size.applying(scale)
        return UIGraphicsImageRenderer(size: size).image { r in
            r.cgContext.interpolationQuality = .high
            body[view].draw(in: CGRect(origin: .zero, size: size))
            for p in pieces(view, on) { muscles[view][p]?.draw(in: place(view, p).applying(scale)) }
        }
    }
}

/// The dark tile with both bodies, small and still; height is the height of a body.
struct BodyTile: View {
    let sore: Sore
    let height: CGFloat

    var body: some View {
        if let art = BodyArt.shared {
            HStack(spacing: 4) {
                Image(uiImage: art.still(BodyArt.front, sore, height: height))
                Image(uiImage: art.still(BodyArt.back, sore, height: height))
            }
            .padding(.horizontal, 9).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(
                RadialGradient(colors: [Color(hex: 0x2A3036), C.bodyTile], center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: height * 0.62)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(sore.isEmpty ? "Tijelo bez upale" : "Upaljeno: " + BodyMap.names(sore))
        }
    }
}
