import SwiftUI

/// KOPIRAJ TRENING: the day to copy to and which gym exercises get a changed weight (SessionCopyScreen.java).
/// Tick the key exercises, type a percentage: only their kg changes, sets, reps and RPE stay.
struct CopySessionForm: View {
    let source: JSON
    let done: (JSON) -> Void
    @ObservedObject var store = Store.shared
    @State private var date: Date
    @State private var calendar = false
    @State private var percent: String
    @State private var step: Double
    @State private var ticked: Set<String>
    @State private var needPercent = false
    @State private var sent = false
    @State private var fromDone: Bool
    /// "Jeste li sigurni?": one per athlete and exercise whose last @ was 9 or 10; NE = they keep what they lifted.
    @State private var asks: [Ask] = []
    @State private var askAt: Int?
    @State private var keep: Set<String> = []

    struct Ask {
        let key: String, name: String, exercise: String, rpe: Double, from: String, to: String
    }

    init(source: JSON, date: Date, done: @escaping (JSON) -> Void) {
        self.source = source
        self.done = done
        let fd = Prefs.copyFromDone
        let items = SessionCopy.scalable(Store.shared, source, fromDone: fd)
        var on = SessionCopy.preticked(source, items)
        // the build machine's screenshot shows the feature in use
        if Shot.name == "c-copy" { on = Set(items.prefix(2).map { $0.string("id") }) }
        _fromDone = State(initialValue: fd)
        _date = State(initialValue: date)
        _percent = State(initialValue: SessionCopy.defaultPercent)
        _step = State(initialValue: SessionCopy.step)
        _ticked = State(initialValue: on)
    }

    var body: some View {
        let items = SessionCopy.scalable(store, source, fromDone: fromDone)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                sourceCard
                dayCard
                if items.isEmpty {
                    Text("Ovaj trening nema vježbi s upisanom kilažom.")
                        .font(C.text(13)).foregroundColor(C.muted).padding(.horizontal, 2)
                } else {
                    kgCard(items)
                }
                if needPercent {
                    Text("Upiši postotak, npr. 5.").font(C.bold(13)).foregroundColor(C.red).padding(.horizontal, 2)
                }
                PillButton(title: "Kopiraj") { copy() }.padding(.top, 6)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(C.chalk)
        .keyboardDone()
        .onChange(of: percent) { _ in needPercent = false }
        .alert("Jeste li sigurni?", isPresented: Binding(get: { askAt != nil }, set: { _ in })) {
            Button("NE", role: .cancel) { answer(false) }
            Button("DA") { answer(true) }
        } message: {
            Text(askText)
        }
        .onChange(of: date) { _ in calendar = false } // a day was picked: the calendar folds away
    }

    // MARK: parts

    private var sourceCard: some View {
        let items = source["items"].list.filter { $0.isObject }.map { Model.title($0) }.filter { !$0.isEmpty }.joined(separator: "  ·  ")
        return Card {
            Label12("Kopiraš")
            Text(source.string("title", "Trening").uppercased()).font(C.display(16)).foregroundColor(C.ink).padding(.top, 4)
            Text(Fmt.nice(source.string("date"))).font(C.text(13)).foregroundColor(C.muted).padding(.top, 2)
            if !items.isEmpty { Text(Fmt.glue(items)).font(C.text(13)).foregroundColor(C.muted).padding(.top, 4) }
        }
    }

    private var dayCard: some View {
        Card {
            HStack(spacing: 8) {
                Text("Na dan").font(C.bold(15)).foregroundColor(C.ink)
                Spacer(minLength: 8)
                Button { calendar.toggle() } label: {
                    Text("📅  " + Fmt.nice(Fmt.iso(date))).font(C.bold(14)).foregroundColor(C.ink).lineLimit(1).fixedSize()
                        .padding(.horizontal, 12).frame(minHeight: 46)
                        .background(Capsule().stroke(C.stone, lineWidth: 1.2))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            if calendar {
                DatePicker("Datum", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.locale, Locale(identifier: "hr_HR"))
                    .tint(C.coral)
                    .padding(.top, 6)
            }
        }
    }

    private func kgCard(_ items: [JSON]) -> some View {
        let p = SessionCopy.percent(percent) ?? 0
        let names = athleteNames
        return Card {
            Text("Povećaj kilažu").font(C.bold(15)).foregroundColor(C.ink)
            Group {
                if C.narrow {
                    HStack(spacing: 6) { quick(p) }
                    HStack(spacing: 6) { percentBox }
                } else {
                    HStack(spacing: 6) {
                        quick(p)
                        Spacer(minLength: 6)
                        percentBox
                    }
                }
            }
            .padding(.top, 8)
            Label12("Zaokruži na").padding(.top, 12)
            FlowLayout(spacing: 6) {
                ForEach(SessionCopy.steps, id: \.self) { st in
                    Chip(title: Fmt.n(st) + " kg", on: step == st) { step = st }
                }
            }
            .padding(.top, 6)
            // Računaj od: what each athlete lifted last time (set by set) or the plan
            if C.narrow { Label12("Računaj od").padding(.top, 12) }
            HStack(spacing: 6) {
                if !C.narrow { Text("Računaj od").font(C.text(13)).foregroundColor(C.muted).fixedSize() }
                Chip(title: "Odrađenog", on: fromDone) { setFromDone(true) }
                Chip(title: "Plana", on: !fromDone) { setFromDone(false) }
            }
            .padding(.top, C.narrow ? 6 : 12)
            if fromDone {
                Text("Svaka serija od onoga što je sportaš digao prošli put. Tko nije ništa upisao, ide od plana.")
                    .font(C.text(12)).foregroundColor(C.muted).padding(.top, 6)
            }
            Text("Označi vježbe kojima se mijenja kilaža. Ponavljanja i RPE ostaju isti.")
                .font(C.text(12)).foregroundColor(C.muted).padding(.top, 8)
            ForEach(items, id: \.idKey) { it in
                Rectangle().fill(C.stone).frame(height: 1).padding(.top, 10)
                CopyTickRow(item: it, on: ticked.contains(it.string("id")), percent: p, step: step, names: names,
                            athletes: fromDone ? SessionCopy.athletes(store, source, it, percent: SessionCopy.percent(percent), step: step)
                                .filter { $0.fromDone || $0.own } : nil) {
                    toggle(it.string("id"))
                }
            }
        }
    }

    private func quick(_ p: Double) -> some View {
        ForEach(SessionCopy.quick, id: \.self) { q in
            Chip(title: "+" + Fmt.n(q), on: p == q) { percent = Fmt.n(q) }
        }
    }

    @ViewBuilder private var percentBox: some View {
        TextField("0", text: $percent)
            .keyboardType(.numbersAndPunctuation).submitLabel(.done).autocorrectionDisabled()
            .input(center: true).frame(width: 76)
        Text("%").font(C.bold(16)).foregroundColor(C.ink)
    }

    // MARK: data

    private var athleteNames: [String: String] {
        var m: [String: String] = [:]
        for at in store.all(Store.athletes) { m[at.string("id")] = Fmt.shortName(at.string("name")) }
        return m
    }

    private func setFromDone(_ v: Bool) {
        fromDone = v
        Prefs.copyFromDone = v
        needPercent = false
    }

    private var askText: String {
        guard let i = askAt, i < asks.count else { return "" }
        let q = asks[i]
        var t = q.name + " je prošli trening na vježbi " + q.exercise + " imao/la RPE @" + Fmt.n(q.rpe)
            + (q.rpe >= 10 ? " (na otkazu)." : " (pri otkazu).")
        t += "\n\nJeste li sigurni da biste povećali kilažu?\n" + q.from + " → " + q.to + " kg"
        t += "\n\nNE = ostaje " + q.from + " kg (koliko je digao/la)."
        if asks.count > 1 { t += "\n\n\(i + 1) od \(asks.count)" }
        return t
    }

    private func answer(_ yes: Bool) {
        guard let i = askAt, i < asks.count else { askAt = nil; return }
        if !yes { keep.insert(asks[i].key) }
        if i + 1 < asks.count {
            // the next one after this alert has gone
            askAt = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { askAt = i + 1 }
        } else {
            askAt = nil
            finish()
        }
    }

    private func toggle(_ id: String) {
        if ticked.contains(id) { ticked.remove(id) } else { ticked.insert(id) }
    }

    private func copy() {
        hideKeyboard()
        let p = SessionCopy.percent(percent)
        // exercises ticked and no percentage: the coach surely didn't mean a plain copy
        if p == nil && !ticked.isEmpty {
            needPercent = true
            return
        }
        // a quick second tap must not make a second copy
        if sent { return }
        // last time at @9/@10 and the kg goes up: the coach says DA or NE for each athlete, one by one
        var list: [Ask] = []
        if fromDone, let pc = p, pc > 0 {
            for it in SessionCopy.scalable(store, source, fromDone: true) where ticked.contains(it.string("id")) {
                for at in SessionCopy.athletes(store, source, it, percent: pc, step: step) where at.warn {
                    list.append(Ask(key: it.string("id") + "|" + at.id, name: Fmt.shortName(at.name), exercise: it.string("name"),
                                    rpe: at.rpe, from: SessionCopy.setsText(at.base), to: SessionCopy.setsText(at.scaled)))
                }
            }
        }
        keep = []
        if list.isEmpty {
            finish()
        } else {
            asks = list
            askAt = 0
        }
    }

    private func finish() {
        if sent { return }
        sent = true
        let p = SessionCopy.percent(percent)
        let n = SessionCopy.make(store, source, date: Fmt.iso(date), ticked: ticked, percent: p ?? 0, step: step,
                                 fromDone: fromDone, keep: keep)
        store.put(Store.sessions, n)
        SessionCopy.remember(SessionCopy.scalable(store, source, fromDone: fromDone), ticked, step)
        done(store.doc(Store.sessions, n.string("id")) ?? n)
    }
}

/// One gym exercise that can get a changed weight: the tick, the plan with what its kg becomes,
/// and a line for every athlete who has their own kg.
struct CopyTickRow: View {
    let item: JSON
    let on: Bool
    let percent: Double
    let step: Double
    let names: [String: String]
    /// "Računaj od odrađenog": every athlete with what they lifted; nil = the plan's own-kg lines.
    var athletes: [SessionCopy.Athlete]? = nil
    let tap: () -> Void

    struct Own: Identifiable {
        let id: String
        let name: String
        let kg: String
    }

    var body: some View {
        Button(action: tap) {
            HStack(alignment: .top, spacing: 12) {
                tick
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.string("name").uppercased()).font(C.display(14)).foregroundColor(C.ink)
                        .multilineTextAlignment(.leading)
                    line(planHead, item.string("kg"), own: false)
                    if let ats = athletes {
                        ForEach(ats) { a in athleteLine(a) }
                    } else {
                        ForEach(owns) { o in line(o.name, o.kg, own: true) }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var tick: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).fill(on ? C.coral : C.field)
            RoundedRectangle(cornerRadius: 7).stroke(on ? C.coral : C.stone, lineWidth: 1.5)
            if on { Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)).foregroundColor(C.night) }
        }
        .frame(width: 28, height: 28)
    }

    /// "4 × 5", "45 s" for a hold; empty when the plan has neither.
    private var planHead: String {
        let sets = item.string("sets"), reps = item.string("reps")
        if sets.isEmpty && reps.isEmpty { return "" }
        return (sets.isEmpty ? "?" : sets) + " × " + (reps.isEmpty ? "?" : reps) + (Model.hold(item) ? " s" : "")
    }

    /// Athletes with their own kg on this item, by name.
    private var owns: [Own] {
        let per = item["per"]
        var out: [Own] = []
        for id in per.keys {
            let kg = per[id].string("kg")
            if let name = names[id], Fmt.num(kg) > 0 { out.append(Own(id: id, name: name, kg: kg)) }
        }
        return out.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    /// "Ivan K.  ·  digao 100 / 100 / 90 → 105 / 105 / 94,5 kg"; a red "⚠ @10 prošli put" when the coach will be asked.
    @ViewBuilder private func athleteLine(_ a: SessionCopy.Athlete) -> some View {
        let up = on && percent != 0
        let from = SessionCopy.setsText(a.base), to = SessionCopy.setsText(a.scaled)
        let kg = up && from != to ? from + " → " + to + " kg" : from + " kg"
        let who = Fmt.shortName(a.name)
        if !a.fromDone {
            Text(Fmt.glue(who + "  ·  ništa upisano, plan  ·  " + kg)).font(C.text(13)).foregroundColor(on ? C.own : C.muted)
        } else if up && a.warn {
            Text(Fmt.glue("⚠ " + who + "  ·  @" + Fmt.n(a.rpe) + " prošli put  ·  " + kg)).font(C.bold(13)).foregroundColor(C.red)
                .fixedSize(horizontal: false, vertical: true) // the new weight is the whole point of the line
                .padding(.horizontal, 4).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 6).fill(C.redSoft))
        } else {
            Text(Fmt.glue(who + "  ·  digao " + kg)).font(C.text(13)).foregroundColor(on ? C.own : C.muted)
        }
    }

    /// "4 × 5  ·  100 kg  ·  @8"; ticked: "4 × 5  ·  100 → 105 kg  ·  @8" with the new weight in bold.
    /// The plan's RPE is there because it stays as it is. An athlete's line: "Ivan K.  ·  110 → 115 kg".
    @ViewBuilder private func line(_ head: String, _ kg: String, own: Bool) -> some View {
        let old = Fmt.num(kg) > 0 ? Model.number(kg) : ""
        let new: String? = on && percent != 0 ? SessionCopy.scaledText(kg, percent, step) : nil
        let before = old.isEmpty ? head : head + (head.isEmpty ? "" : "  ·  ") + old + (new == nil ? " kg" : " → ")
        let rpe = own ? "" : item.string("rpe").trimmingCharacters(in: .whitespaces)
        let after = rpe.isEmpty ? "" : (before.isEmpty ? "" : "  ·  ") + "@" + rpe
        let color: Color = own ? C.own : C.muted
        let font: Font = own ? C.bold(13) : C.text(13)
        if !before.isEmpty || !after.isEmpty {
            // one text, so a long line wraps as a sentence
            Text(Fmt.glue(before)).font(font).foregroundColor(color)
                + Text(new.map { Fmt.glue(Model.number($0) + " kg") } ?? "").font(C.bold(13)).foregroundColor(C.ink)
                + Text(Fmt.glue(after)).font(font).foregroundColor(color)
        }
    }
}

/// The form on its own sheet, from "Kopiraj" on the coach's session screen.
struct CopySessionSheet: View {
    let source: JSON
    let date: Date
    let done: (JSON) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CopySessionForm(source: source, date: date, done: done)
                .sheetBar("Kopiraj trening") { dismiss() }
        }
    }
}

/// "Kopiraj stari trening" on a new, still empty session: pick an earlier one from the list, then the same form.
struct PickSessionSheet: View {
    /// The day being planned.
    let date: String
    let done: (JSON) -> Void
    @ObservedObject var store = Store.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            list
                .background(C.chalk)
                .sheetBar("Odaberi trening") { dismiss() }
                .navigationDestination(for: String.self) { id in
                    PickedSession(id: id, date: date, done: done)
                }
        }
    }

    /// Sessions up to the day being planned, of the group the coach is looking at (as on TRENINZI), newest first.
    private var sessions: [JSON] {
        let gid = Groups.selected(store)
        return store.all(Store.sessions)
            .filter { $0.string("date") <= date && !$0["items"].list.isEmpty && Groups.forGroup(store, $0, gid) }
            .sorted { a, b in
                let da = a.string("date"), db = b.string("date")
                return da != db ? da > db : a.string("title") < b.string("title")
            }
    }

    private var list: some View {
        let all = sessions
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if all.isEmpty {
                    EmptyCard(title: "Nema treninga", text: "Još nema treninga za kopiranje.")
                }
                ForEach(all, id: \.idKey) { s in
                    NavigationLink(value: s.string("id")) { PickRow(session: s) }
                        .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
    }
}

/// "Kopiraj stari trening" at the top of a new, still empty session (the + DODAJ path).
struct CopyOldButton: View {
    /// The day being planned.
    let date: String
    let picked: (JSON) -> Void
    @State private var picking = false
    @State private var copied: JSON?

    var body: some View {
        GhostButton(title: "Kopiraj stari trening", color: C.blue) { picking = true }
            .sheet(isPresented: $picking, onDismiss: {
                // handed over once the sheet is gone: the editor then shows the copy and drops this button
                if let n = copied {
                    copied = nil
                    picked(n)
                }
            }) {
                PickSessionSheet(date: date) { n in
                    copied = n
                    picking = false
                }
            }
            .task {
                // screenshot mode: the list of past sessions open
                if Shot.name == "c-pick" {
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    picking = true
                }
            }
    }
}

/// One past session in the list: title, day, what was in it.
struct PickRow: View {
    @ObservedObject var store = Store.shared
    let session: JSON

    var body: some View {
        let items = session["items"].list.filter { $0.isObject }.map { Model.title($0) }.filter { !$0.isEmpty }.joined(separator: "  ·  ")
        let groups = Groups.tag(store, session)
        Card(padding: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.string("title", "Trening").uppercased()).font(C.display(15)).foregroundColor(C.ink)
                Spacer(minLength: 8)
                Text(Fmt.niceRelative(session.string("date"))).font(C.bold(12)).foregroundColor(C.muted).lineLimit(1).fixedSize()
            }
            if !items.isEmpty {
                Text(Fmt.glue(items)).font(C.text(13)).foregroundColor(C.muted).multilineTextAlignment(.leading).padding(.top, 4)
            }
            if !groups.isEmpty { Tag(text: groups, fg: C.blue, bg: C.blueSoft).padding(.top, 6) }
        }
        .contentShape(Rectangle())
    }
}

/// The form for the session picked from the list.
struct PickedSession: View {
    let id: String
    let date: String
    let done: (JSON) -> Void
    @ObservedObject var store = Store.shared

    var body: some View {
        if let s = store.doc(Store.sessions, id) {
            CopySessionForm(source: s, date: Fmt.date(date), done: done)
                .sheetBar("Kopiraj trening", close: nil)
        } else {
            VStack {
                EmptyCard(title: "Trening je obrisan", text: "").padding(16)
                Spacer()
            }
            .background(C.chalk)
        }
    }
}

extension View {
    /// The app's dark header on a sheet; "Odustani" on the sheet's first screen.
    func sheetBar(_ title: String, close: (() -> Void)?) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if close != nil {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("Odustani") { close?() }.foregroundColor(.white)
                    }
                }
            }
            .toolbarBackground(C.header, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
