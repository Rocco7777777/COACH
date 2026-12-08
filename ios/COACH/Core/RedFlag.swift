import Foundation

/// "Sportaš u crvenom" (RedFlag.java): on a day the morning questionnaire's sleep + rest + stress, each 1 to 5
/// with 5 the best, add up to 6 or less. Read from the day's answers; nothing new is stored.
@MainActor
enum RedFlag {
    /// The three questions by their fixed ids (Model.defaultQuestionnaire), with the names the coach sees.
    static let ids = ["q_sleep", "q_fatigue", "q_stress"]
    static let names = ["San", "Odmor", "Stres"]
    /// Red when the sum is below this.
    static let below = 7
    static let top = 15

    static func counts(_ questionId: String) -> Bool { ids.contains(questionId) }

    /// "San", "Odmor", "Stres"; "" for any other question.
    static func name(_ questionId: String) -> String {
        guard let i = ids.firstIndex(of: questionId) else { return "" }
        return names[i]
    }

    /// One answer: a whole number from 1 to 5 (also written as text, "3" or "3.0"), nil for anything else.
    static func score(_ v: JSON) -> Int? {
        let x: Double
        switch v {
        case .num(let d): x = d
        case .str(let t):
            guard let d = Double(t.trimmingCharacters(in: .whitespaces)) else { return nil }
            x = d
        default: return nil
        }
        guard x.isFinite, x.rounded() == x, x >= 1, x <= 5 else { return nil }
        return Int(x)
    }

    /// The day's three answers in the order of `ids`, nil where one is missing; nil when the questionnaire isn't done.
    static func scores(_ day: JSON?) -> [Int?]? {
        guard let d = day, d.bool("wellnessDone") else { return nil }
        let w = d["wellness"]
        return ids.map { score(w[$0]) }
    }

    /// Sleep + rest + stress, nil unless all three are there.
    static func sum(_ day: JSON?) -> Int? {
        guard let s = scores(day) else { return nil }
        var t = 0
        for v in s {
            guard let v = v else { return nil }
            t += v
        }
        return t
    }

    static func isRed(_ day: JSON?) -> Bool {
        guard let s = sum(day) else { return false }
        return s < below
    }

    static func day(_ store: Store, _ athleteId: String, _ date: String) -> JSON? {
        store.doc(Store.daily, Model.dailyId(athleteId, date))
    }

    /// "San 1  ·  Odmor 2  ·  Stres 1  →  4/15"
    static func line(_ day: JSON?) -> String {
        guard let s = scores(day) else { return "" }
        let parts = s.indices.map { names[$0] + " " + (s[$0].map { String($0) } ?? "–") }
        return parts.joined(separator: "  ·  ") + (sum(day).map { "  →  \($0)/\(top)" } ?? "")
    }

    /// Red athletes first, the lowest sum first; everyone else keeps their place.
    static func redFirst(_ store: Store, _ list: [JSON], _ date: String) -> [JSON] {
        let sums: [Int] = list.map { sum(day(store, $0.string("id"), date)) ?? below }
        let red = list.indices.filter { sums[$0] < below }.sorted { a, b in sums[a] != sums[b] ? sums[a] < sums[b] : a < b }
        let rest = list.indices.filter { sums[$0] >= below }
        return (red + rest).map { list[$0] }
    }

    /// The three questions the coach's questionnaire lacks (deleted in an older version); without them nobody is red.
    static func missing(_ questionnaire: JSON) -> [String] {
        let have = Set(questionnaire["questions"].list.map { $0.string("id") })
        return ids.filter { !have.contains($0) }
    }

    /// The question as the app ships it, to put back.
    static func standard(_ questionId: String) -> JSON? {
        Model.defaultQuestionnaire()["questions"].list.first { $0.string("id") == questionId }
    }

    /// One of the three as it must stay: a 1–5 scale for everyone, with its text and labels never empty.
    static func fixed(_ q: JSON) -> JSON {
        guard let std = standard(q.string("id")) else { return q }
        var out = q
        out["type"] = "scale"
        out.remove("onlyIfYes")
        out.remove("options")
        for k in ["text", "low", "high"] where out.string(k).trimmingCharacters(in: .whitespaces).isEmpty {
            out[k] = std[k]
        }
        return out
    }
}
