import Foundation

/// Side of the athlete that a sore muscle is on.
enum Side: Int {
    case both = 1, left, right
}

/// What is marked as sore, in the order it was tapped. A name that isn't on the body (the coach's own option) is its own key.
struct Sore: Equatable {
    struct Mark: Equatable, Identifiable {
        let key: String
        var side: Side
        var id: String { key }
    }

    private(set) var marks: [Mark] = []

    var isEmpty: Bool { marks.isEmpty }
    var count: Int { marks.count }

    /// nil = not marked. A muscle that only changes its side keeps its place.
    subscript(key: String) -> Side? {
        get { marks.first { $0.key == key }?.side }
        set {
            let i = marks.firstIndex { $0.key == key }
            if let side = newValue {
                if let i = i { marks[i].side = side } else { marks.append(Mark(key: key, side: side)) }
            } else if let i = i {
                marks.remove(at: i)
            }
        }
    }
}

/// "Što je upaljeno?" marked on a body (Body.java, same rules): the muscle groups, their sides and how many mornings in
/// a row something is sore. The answer stays a plain list of names in wellness.q_where ("Listovi", "Lijevi list"), so
/// older versions, the coach's lists and the Excel file show it as it is.
enum BodyMap {
    struct Muscle {
        let key: String
        let name: String
        /// The left and the right one by name; nil for a muscle without sides.
        var left: String?
        var right: String?

        init(_ key: String, _ name: String, _ left: String? = nil, _ right: String? = nil) {
            self.key = key
            self.name = name
            self.left = left
            self.right = right
        }

        var sided: Bool { left != nil }

        func label(_ side: Side) -> String {
            switch side {
            case .both: return name
            case .left: return left ?? name
            case .right: return right ?? name
            }
        }
    }

    /// Head to toe, in the order of the tap map (hit-*.bin).
    static let muscles: [Muscle] = [
        Muscle("vrat", "Vrat"),
        Muscle("ramena", "Ramena", "Lijevo rame", "Desno rame"),
        Muscle("prsa", "Prsa"),
        Muscle("biceps", "Biceps", "Lijevi biceps", "Desni biceps"),
        Muscle("triceps", "Triceps", "Lijevi triceps", "Desni triceps"),
        Muscle("podlaktice", "Podlaktice", "Lijeva podlaktica", "Desna podlaktica"),
        Muscle("trbuh", "Trbuh"),
        Muscle("gornja_ledja", "Gornja leđa"),
        Muscle("donja_ledja", "Donja leđa"),
        Muscle("gluteus", "Gluteus", "Lijevi gluteus", "Desni gluteus"),
        Muscle("kukovi", "Kukovi", "Lijevi kuk", "Desni kuk"),
        Muscle("prepone", "Prepone", "Lijeva prepona", "Desna prepona"),
        Muscle("prednja_loza", "Prednja loža", "Lijeva prednja loža", "Desna prednja loža"),
        Muscle("straznja_loza", "Stražnja loža", "Lijeva stražnja loža", "Desna stražnja loža"),
        Muscle("koljena", "Koljena", "Lijevo koljeno", "Desno koljeno"),
        Muscle("cjevanice", "Cjevanice", "Lijeva cjevanica", "Desna cjevanica"),
        Muscle("listovi", "Listovi", "Lijevi list", "Desni list"),
        Muscle("ahilova", "Ahilove tetive", "Lijeva Ahilova tetiva", "Desna Ahilova tetiva"),
        Muscle("stopala", "Stopala", "Lijevo stopalo", "Desno stopalo"),
    ]

    static func muscle(_ key: String) -> Muscle? { muscles.first { $0.key == key } }

    static func sided(_ key: String) -> Bool { muscle(key)?.sided ?? false }

    static func label(_ key: String, _ side: Side) -> String { muscle(key)?.label(side) ?? key }

    /// "Lijevi list" inside a sentence: "lijevi list".
    static func lower(_ label: String) -> String { label.prefix(1).lowercased() + label.dropFirst() }

    static func names(_ on: Sore) -> String { on.marks.map { label($0.key, $0.side) }.joined(separator: ", ") }

    /// What a tap does. Dark: both sides light up. Both: the tapped (healthy) side goes off. One side: that side goes
    /// off, the dark one joins. nil = not marked.
    static func next(_ now: Side?, _ side: Side) -> Side? {
        guard let now = now else { return .both }
        if side == .both { return nil } // no sides: on and off
        if now == .both { return side == .left ? .right : .left }
        return now == side ? nil : .both
    }

    /// With a screen reader there is no healthy side to tap: both, left, right and off come one after the other.
    static func turn(_ now: Side?, sided: Bool) -> Side? {
        switch now {
        case nil: return .both
        case .both? where sided: return .left
        case .left?: return .right
        default: return nil
        }
    }

    // MARK: the question and its answer

    /// Questions answered on the body instead of with chips: the one the app ships and any of the coach's about "upala".
    static func asks(_ question: JSON) -> Bool {
        question.string("type") == "multi" && about(question.string("id"), question.string("text"))
    }

    private static func about(_ questionId: String, _ text: String) -> Bool {
        questionId == "q_where" || text.lowercased().contains("upal")
    }

    /// Stored names as a choice. "Leđa" of the older versions counts as the upper and the lower back.
    static func read(_ names: JSON) -> Sore {
        var on = Sore()
        for n in names.list { read(n.asString, &on) }
        return on
    }

    private static func read(_ name: String, _ on: inout Sore) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if n.isEmpty { return }
        func same(_ s: String?) -> Bool { s != nil && n.caseInsensitiveCompare(s!) == .orderedSame }
        if same("Leđa") {
            on["gornja_ledja"] = .both
            on["donja_ledja"] = .both
            return
        }
        for m in muscles {
            guard let side: Side = same(m.name) ? .both : same(m.left) ? .left : same(m.right) ? .right : nil else { continue }
            let had = on[m.key]
            on[m.key] = had != nil && had != side ? .both : side // left and right on their own = both
            return
        }
        on[n] = .both
    }

    static func write(_ on: Sore) -> JSON { .arr(on.marks.map { .str(label($0.key, $0.side)) }) }

    /// The coach's own options that aren't on the body ("Lakat"): they stay chips under it.
    static func extra(_ options: JSON) -> [String] {
        var out: [String] = []
        for o in options.list {
            for m in read(.arr([o])).marks where muscle(m.key) == nil && !out.contains(m.key) { out.append(m.key) }
        }
        return out
    }

    // MARK: the coach's card "Upala danas"

    /// What was sore on a day: empty when nothing, nil when the questionnaire isn't done.
    static func of(_ daily: JSON?) -> Sore? {
        guard let d = daily, d.bool("wellnessDone") else { return nil }
        let w = d["wellness"], labels = d["wellnessLabels"]
        var on = Sore()
        for id in w.keys.sorted() where w[id].isArray && about(id, labels.string(id)) {
            for m in read(w[id]).marks { on[m.key] = m.side }
        }
        return on
    }

    struct Row: Identifiable {
        let key: String
        let side: Side
        /// The last 7 mornings, today last: sore, not sore, nil = no questionnaire.
        let week: [Bool?]
        /// Mornings in a row up to today: sore at all, and on the same single side.
        var run = 0
        var same = 0

        var id: String { key }

        /// The same single side three mornings in a row is more than sore legs.
        var warn: Bool { same >= 3 }

        var text: String {
            if same >= 2 { return "\(same). dan, ista strana" }
            if run >= 2 { return "\(run). dan zaredom" }
            return side == .both ? "Prvi dan" : "Samo jedna strana"
        }
    }

    /// One row per sore muscle of that morning; empty when nothing hurts or the questionnaire isn't done.
    @MainActor
    static func rows(_ store: Store, _ athleteId: String, _ today: Date) -> [Row] {
        func on(_ daysAgo: Int) -> Sore? { of(store.doc(Store.daily, Model.dailyId(athleteId, Fmt.iso(Fmt.addDays(today, -daysAgo))))) }
        guard let now = on(0) else { return [] }
        let week = (0..<7).reversed().map { on($0) }
        return now.marks.map { m in
            var r = Row(key: m.key, side: m.side, week: week.map { day in day.map { $0[m.key] != nil } })
            var same = m.side != .both
            while let side = on(r.run)?[m.key] {
                r.run += 1
                same = same && side == m.side
                if same { r.same += 1 }
            }
            return r
        }
    }
}
