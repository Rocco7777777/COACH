import Foundation

/// Copying a session to another day, with the kg of the gym exercises the coach ticks changed by a percentage
/// (Copy.java). The copy is an ordinary session document. From 1.3 "Računaj od odrađenog" scales what each athlete
/// lifted, set by set, into their own numbers (per[athleteId].kg, and kgs "105;105;94.5" when the sets differ).
@MainActor
enum SessionCopy {
    /// What a changed weight is rounded to, in kg. The coach picks one; the phone remembers it.
    static let steps: [Double] = [0.5, 1, 2.5]
    static let defaultStep = 0.5 // Rocco 2026-12-14: round to 0,5 kg (was 2,5)
    static let defaultPercent = "5"
    /// One-tap percentages next to the box.
    static let quick: [Double] = [2.5, 5, 10]

    /// "5", "7,5", "-10", "+10 %" → the percentage, kept within -50…+100. nil when the box is empty or not a number.
    static func percent(_ typed: String) -> Double? {
        var t = typed.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "–", with: "-")
            .trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("+") { t.removeFirst() }
        guard let p = Double(t), p.isFinite else { return nil }
        return min(100, max(-50, p))
    }

    /// kg × (1 + p/100) rounded to the step, halves up. Same operations in the same order as the Android app,
    /// so both phones write the same number. nil when there is no weight above zero to change.
    static func scale(_ kg: Double, _ percent: Double, _ step: Double) -> Double? {
        guard kg > 0, step > 0 else { return nil }
        let v = (kg * (1 + percent / 100) / step).rounded() * step
        return v > 0 ? v : nil
    }

    /// A weight the way the editor stores it: "105", "102.5" (dot, no trailing zero).
    static func text(_ kg: Double) -> String {
        let t = (kg * 100).rounded() / 100
        if t == t.rounded() { return String(Int64(t)) }
        var s = String(format: "%.2f", t)
        if s.hasSuffix("0") { s.removeLast() }
        return s
    }

    /// The stored kg after the change; nil when the field is empty, zero or not a number (it stays as it is).
    static func scaledText(_ kg: String, _ percent: Double, _ step: Double) -> String? {
        guard let v = scale(Fmt.num(kg), percent, step) else { return nil }
        return text(v)
    }

    /// A gym item with a weight somewhere: in the plan or in an athlete's own numbers.
    static func hasKg(_ item: JSON) -> Bool {
        guard item.isObject, item.string("type") == "gym" else { return false }
        if Fmt.num(item.string("kg")) > 0 { return true }
        return item["per"].dict.values.contains { Fmt.num($0.string("kg")) > 0 }
    }

    /// The items the coach can tick.
    static func scalable(_ session: JSON) -> [JSON] {
        session["items"].list.filter { hasKg($0) }
    }

    /// One item with the plan's kg and every athlete's own kg changed. Sets, reps and RPE are never touched.
    static func scaled(_ item: JSON, _ percent: Double, _ step: Double) -> JSON {
        var it = item
        if let v = scaledText(it.string("kg"), percent, step) { it["kg"] = .str(v) }
        var per = it["per"]
        if per.isObject {
            for k in per.keys {
                let bySet = Model.kgsList(per[k])
                if !bySet.isEmpty {
                    // kg set by set (an earlier copy from what they lifted): every set scaled, kg = the heaviest again
                    var o = per[k]
                    putSets(&o, bySet.map { Fmt.num($0) > 0 ? (scale(Fmt.num($0), percent, step) ?? Fmt.num($0)) : 0 })
                    per[k] = o
                } else if let v = scaledText(per[k].string("kg"), percent, step) { per[k]["kg"] = .str(v) }
            }
            it["per"] = per
        }
        return it
    }

    /// Writes kg per set into an athlete's own numbers: all equal = just kg; else kgs "105;105;94.5" and kg = the heaviest.
    static func putSets(_ o: inout JSON, _ sets: [Double]) {
        guard let first = sets.first, let mx = sets.max(), mx > 0 else { return }
        if !o.isObject { o = .object() }
        o["kg"] = .str(text(mx))
        if sets.allSatisfy({ abs($0 - first) < 1e-9 }) {
            o.remove("kgs")
        } else {
            o["kgs"] = .str(sets.map { $0 > 0 ? text($0) : "" }.joined(separator: ";"))
        }
    }

    /// One athlete on one exercise of the session being copied: the kg per set the % starts from, and the result.
    struct Athlete: Identifiable {
        let id: String
        let name: String
        var base: [Double] = []
        var scaled: [Double] = []
        /// true: base is what they logged; false: nothing logged, base is their plan.
        var fromDone = false
        /// The highest @ of their logged sets (a set ticked without an @ counts the planned @); 0 = none.
        var rpe: Double = 0
        /// Own numbers (item.per) on this item: listed even with nothing logged.
        var own = false

        /// Last time at @9 or @10 and the kg would go up: ask the coach first.
        var warn: Bool {
            guard fromDone && rpe >= 9 else { return false }
            return zip(base, scaled).contains { $1 > $0 + 1e-9 }
        }
    }

    /// Who the session was for (plus anyone with own numbers on it), with their base and scaled kg per set.
    /// Athletes with no kg at all (nothing logged, nothing planned) are left out.
    static func athletes(_ store: Store, _ src: JSON, _ item: JSON, percent: Double?, step: Double) -> [Athlete] {
        guard item.isObject, item.string("type") == "gym" else { return [] }
        var who = Groups.audience(store, src)
        let per = item["per"]
        if per.isObject {
            for at in store.all(Store.athletes) where per.has(at.string("id")) && !who.contains(where: { $0.string("id") == at.string("id") }) {
                who.append(at)
            }
        }
        let p = percent ?? 0
        let doScale = percent != nil && p != 0
        var out: [Athlete] = []
        for w in who {
            let id = w.string("id")
            let mine = Model.forAthlete(item, id)
            let sets = max(1, Int(Fmt.num(mine.string("sets"))))
            let en = Model.entries(store.doc(Store.results, Model.resultId(src.string("id"), id)), item.string("id"))
            var a = Athlete(id: id, name: w.string("name"))
            a.own = Model.own(item, id) != nil
            let plannedRpe = Fmt.num(mine.string("rpe"))
            var got = [Double?](repeating: nil, count: sets)
            for k in 0..<sets where k < en.count {
                let e = en[k]
                guard e.bool("done"), Fmt.num(e.string("kg")) > 0 else { continue }
                got[k] = Fmt.num(e.string("kg"))
                a.fromDone = true
                let r = Fmt.num(e.string("rpe")) > 0 ? Fmt.num(e.string("rpe")) : plannedRpe
                a.rpe = max(a.rpe, r)
            }
            var last = 0.0
            for k in 0..<sets {
                var v: Double
                if let g = got[k] { v = g } else {
                    v = Fmt.num(Model.kgAt(mine, k))      // a set not logged counts as planned
                    if v <= 0 && a.fromDone { v = last }  // no kg planned: as the set before
                }
                if v > 0 { last = v }
                a.base.append(v)
            }
            if last <= 0 { continue } // no kg anywhere: nothing to scale
            a.scaled = a.base.map { v in v > 0 && doScale ? (scale(v, p, step) ?? v) : v }
            out.append(a)
        }
        return out
    }

    /// "100 / 100 / 90"; all equal: "100".
    static func setsText(_ v: [Double]) -> String {
        guard let first = v.first else { return "" }
        if v.allSatisfy({ abs($0 - first) < 1e-9 }) { return Fmt.n(first) }
        return v.map { Fmt.n($0) }.joined(separator: " / ")
    }

    /// A gym item worth a tick: kg in the plan or own numbers, or (fromDone) any athlete logged a set with kg.
    static func canScale(_ store: Store, _ src: JSON, _ item: JSON, fromDone: Bool) -> Bool {
        if hasKg(item) { return true }
        guard fromDone, item.isObject, item.string("type") == "gym" else { return false }
        return athletes(store, src, item, percent: nil, step: 1).contains { $0.fromDone }
    }

    static func scalable(_ store: Store, _ session: JSON, fromDone: Bool) -> [JSON] {
        session["items"].list.filter { canScale(store, session, $0, fromDone: fromDone) }
    }

    /// The copy on another day: a new id, the same items (their ids too), only groups that still exist, and the
    /// ticked items' kg changed. Results and attendance belong to the source and are not copied.
    /// fromDone: each athlete's kg comes from what they lifted in the source, set by set, and is written as their
    /// own numbers. keep = "itemId|athleteId" the coach answered NE for (last @9/@10): they keep what they lifted.
    static func make(_ store: Store, _ source: JSON, date: String, ticked: Set<String>, percent: Double, step: Double,
                     fromDone: Bool = false, keep: Set<String> = []) -> JSON {
        var n = source
        n["id"] = .str(Fmt.id())
        n["date"] = .str(date)
        if percent != 0 && !ticked.isEmpty {
            var items = n["items"].list
            for i in items.indices where ticked.contains(items[i].string("id")) {
                let orig = items[i]
                let done = fromDone ? athletes(store, source, orig, percent: percent, step: step) : []
                if !hasKg(orig) && done.isEmpty { continue }
                var it = scaled(orig, percent, step)
                let team = Fmt.num(it.string("kg"))
                for at in done where at.fromDone {
                    let v = keep.contains(it.string("id") + "|" + at.id) ? at.base : at.scaled
                    // did the plan exactly and has no own numbers: the team kg already says it
                    if team > 0 && v.allSatisfy({ abs($0 - team) < 1e-9 }) && !it["per"].has(at.id) { continue }
                    var per = it["per"].isObject ? it["per"] : JSON.object()
                    var o = per[at.id].isObject ? per[at.id] : JSON.object()
                    putSets(&o, v)
                    per[at.id] = o
                    it["per"] = per
                }
                items[i] = it
            }
            n["items"] = .arr(items)
        }
        Groups.tidy(store, &n) // deleted groups dropped, all groups = whole team
        return n
    }

    // MARK: what the phone remembers

    /// The rounding step chosen last time.
    static var step: Double {
        let s = Prefs.copyStep
        return steps.contains(s) ? s : defaultStep
    }

    /// Items to tick when the screen opens: the exercises ticked the last time they were offered.
    static func preticked(_ session: JSON, _ items: [JSON]) -> Set<String> {
        let known = Set(Prefs.copyTicked)
        if known.isEmpty { return [] }
        return Set(items.filter { known.contains(ExerciseNames.fold($0.string("name"))) }.map { $0.string("id") })
    }

    /// Keeps the choice for next time: the names offered now are forgotten, the ticked ones stored again.
    /// Exercises that were not in this session stay as they were.
    static func remember(_ items: [JSON], _ ticked: Set<String>, _ step: Double) {
        var known = Set(Prefs.copyTicked)
        for it in items { known.remove(ExerciseNames.fold(it.string("name"))) }
        for it in items where ticked.contains(it.string("id")) {
            let name = ExerciseNames.fold(it.string("name"))
            if !name.isEmpty { known.insert(name) }
        }
        Prefs.copyTicked = known.sorted()
        Prefs.copyStep = step
    }
}
