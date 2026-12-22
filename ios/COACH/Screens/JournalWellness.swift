import SwiftUI

// MARK: DNEVNIK

struct JournalTab: View {
    @ObservedObject var store = Store.shared
    let openWellness: () -> Void
    @State private var day = Fmt.today()
    @State private var editWellness: String?

    private var me: String { Prefs.athleteId }

    var body: some View {
        let marked = Set(store.where(Store.daily, "athleteId", me).map { $0.string("date") })
        let d = Wellness.daily(store, me, day)
        VStack(spacing: 0) {
            DateStrip(day: $day, from: -27, count: 29, marked: marked)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(Fmt.niceRelative(day).uppercased()).font(C.display(22)).foregroundColor(C.ink)
                    Card {
                        StepRow(name: "San", unit: "sati", value: d.has("sleep") ? d.double("sleep", 8) : 8, step: 0.5, lo: 0, hi: 14, suffix: " h") { save("sleep", .num($0)) }
                        Divider().padding(.vertical, 10)
                        StepRow(name: "Proteini", unit: "mjerice", value: d.double("protein"), step: 0.5, lo: 0, hi: 10, suffix: "") { save("protein", .num($0)) }
                        Divider().padding(.vertical, 10)
                        StepRow(name: "Kreatin", unit: "grama", value: d.double("creatine"), step: 1, lo: 0, hi: 30, suffix: " g") { save("creatine", .num($0)) }
                        Divider().padding(.vertical, 10)
                        Text("Vitamini i ostalo").font(C.bold(14)).foregroundColor(C.ink)
                        let on = Set(d["vitamins"].list.map { $0.asString })
                        FlowLayout(spacing: 6) {
                            ForEach(Model.vitamins, id: \.self) { v in
                                Chip(title: on.contains(v) ? "✓ " + v : v, on: on.contains(v)) {
                                    var next = on
                                    if next.contains(v) { next.remove(v) } else { next.insert(v) }
                                    save("vitamins", .arr(Model.vitamins.filter { next.contains($0) }.map { .str($0) }))
                                }
                            }
                        }
                        .padding(.top, 6)
                    }
                    Card {
                        let done = d.bool("wellnessDone")
                        HStack {
                            Label12("Jutarnji upitnik")
                            Spacer(minLength: 6)
                            Tag(text: done ? "Ispunjeno" : "Nije ispunjeno", fg: done ? .white : C.ink, bg: done ? C.green : C.coralSoft)
                        }
                        if done {
                            Text(Self.summary(d)).font(C.text(13)).foregroundColor(C.ink).padding(.top, 8)
                        }
                        GhostButton(title: done ? "Uredi odgovore" : "Ispuni upitnik") { editWellness = day }
                            .padding(.top, 12)
                    }
                }
                .padding(16)
            }
        }
        .sheet(item: Binding(get: { editWellness.map { DayId(id: $0) } }, set: { editWellness = $0?.id })) { x in
            WellnessView(date: x.id) { editWellness = nil }
        }
    }

    struct DayId: Identifiable { let id: String }

    private func save(_ field: String, _ v: JSON) {
        var d = Wellness.daily(store, me, day)
        d[field] = v
        d["athleteName"] = .str(Prefs.name)
        store.put(Store.daily, d)
    }

    static func summary(_ d: JSON) -> String {
        let w = d["wellness"]
        var lines: [String] = []
        for k in w.keys.sorted() {
            let v = w[k]
            let txt = v.isArray ? v.list.map { $0.asString }.joined(separator: ", ") : v.asString
            if txt.isEmpty { continue }
            let label = d["wellnessLabels"].string(k, k)
            lines.append(label + ": " + txt)
        }
        return lines.joined(separator: "\n")
    }
}

struct StepRow: View {
    let name: String
    let unit: String
    let value: Double
    let step: Double
    let lo: Double
    let hi: Double
    let suffix: String
    let set: (Double) -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(C.bold(15)).foregroundColor(C.ink)
                Text(unit).font(C.text(12)).foregroundColor(C.muted)
            }
            Spacer()
            HStack(spacing: 0) {
                stepButton("−") { set(max(lo, value - step)) }
                Text(Fmt.n(value) + suffix).font(C.display(18)).foregroundColor(C.ink).lineLimit(1).fixedSize().frame(minWidth: 70)
                stepButton("+") { set(min(hi, value + step)) }
            }
        }
    }

    private func stepButton(_ t: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(C.display(20)).foregroundColor(C.ink)
                .frame(width: 44, height: 44)
                .background(Circle().fill(C.chalk))
                .overlay(Circle().stroke(C.stone, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Wraps chips onto as many lines as they need.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    /// Every line in the middle instead of from the left.
    var center = false

    /// As wide as it likes, but never wider than the row: a long chip wraps its own text.
    private func size(_ v: LayoutSubview, _ width: CGFloat) -> CGSize {
        let s = v.sizeThatFits(.unspecified)
        return s.width > width ? v.sizeThatFits(ProposedViewSize(width: width, height: nil)) : s
    }

    /// Which views share a line: as many as fit, one at least.
    private func lines(_ sizes: [CGSize], _ width: CGFloat) -> [Range<Int>] {
        var out: [Range<Int>] = []
        var first = 0, x: CGFloat = 0
        for i in sizes.indices {
            if i > first && x + sizes[i].width > width {
                out.append(first..<i)
                first = i
                x = 0
            }
            x += sizes[i].width + spacing
        }
        if first < sizes.count { out.append(first..<sizes.count) }
        return out
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let sizes = subviews.map { size($0, width) }
        var y: CGFloat = 0
        for line in lines(sizes, width) {
            y += (y > 0 ? spacing : 0) + (sizes[line].map { $0.height }.max() ?? 0)
        }
        return CGSize(width: width, height: y)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { size($0, bounds.width) }
        var y = bounds.minY
        for line in lines(sizes, bounds.width) {
            let width = sizes[line].reduce(CGFloat(line.count - 1) * spacing) { $0 + $1.width }
            var x = center ? bounds.midX - width / 2 : bounds.minX
            for i in line {
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sizes[i]))
                x += sizes[i].width + spacing
            }
            y += (sizes[line].map { $0.height }.max() ?? 0) + spacing
        }
    }
}

// MARK: Jutarnji upitnik

struct WellnessView: View {
    let date: String
    let close: () -> Void
    @ObservedObject var store = Store.shared
    @State private var answers: JSON = .object()
    @State private var loaded = false
    /// The question that's being answered on the big body.
    @State private var asked: Asked?
    /// Its card, until it drops into place when the body closes.
    @State private var dropping: String?

    private struct Asked: Identifiable { let id: String }

    private var questions: [JSON] { Wellness.questionnaire(store)["questions"].list.filter { $0.isObject } }

    var body: some View {
        NavigationStack {
            ScrollViewReader { page in
                list
                    .fullScreenCover(item: $asked) { q in big(q.id, page) }
            }
            .background(C.chalk)
            .navigationTitle("Jutarnji upitnik")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zatvori") { close() }.foregroundColor(C.ink) }
            }
        }
        .onAppear {
            if !loaded {
                BodyArt.preload()
                answers = Wellness.daily(store, Prefs.athleteId, date)["wellness"]
                if !answers.isObject { answers = .object() }
                loaded = true
                applyShot()
            }
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("DOBRO JUTRO").font(C.display(22)).foregroundColor(C.ink).padding(.top, 6)
                Text(Fmt.niceRelative(date) + "  ·  par klikova i gotovo").font(C.text(13)).foregroundColor(C.muted)
                let qs = questions
                ForEach(Array(qs.enumerated()), id: \.offset) { i, q in
                    if shown(qs, i) {
                        let falling = dropping == q.string("id")
                        question(q)
                            .opacity(falling ? 0 : 1).offset(y: falling ? -8 : 0)
                            .id("q-" + q.string("id"))
                    }
                }
                PillButton(title: "Gotovo") { finish() }.padding(.top, 10)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// A question marked "only if yes" shows only when the yes/no right before it is answered DA.
    private func shown(_ qs: [JSON], _ i: Int) -> Bool {
        let q = qs[i]
        if !q.bool("onlyIfYes") || i == 0 { return true }
        let prev = qs[i - 1]
        if prev.string("type") != "yesno" { return true }
        return answers.string(prev.string("id")) == "da"
    }

    @ViewBuilder private func question(_ q: JSON) -> some View {
        let id = q.string("id")
        Card {
            Text(q.string("text")).font(C.bold(15)).foregroundColor(C.ink)
            switch q.string("type") {
            case "scale":
                let cur = answers.int(id)
                HStack(spacing: 8) {
                    ForEach(1...5, id: \.self) { v in
                        Button {
                            answers[id] = .num(Double(v))
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            Text("\(v)").font(C.display(18)).foregroundColor(cur == v ? .white : C.ink)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Capsule().fill(cur == v ? C.scale(v) : C.chalk))
                                .overlay(Capsule().stroke(cur == v ? C.scale(v) : C.stone, lineWidth: 1))
                                .scaleEffect(cur == v ? 1.06 : 1)
                                .animation(.spring(response: 0.25, dampingFraction: 0.5), value: cur)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)
                HStack {
                    Text(q.string("low")).font(C.text(12)).foregroundColor(C.muted)
                    Spacer()
                    Text(q.string("high")).font(C.text(12)).foregroundColor(C.muted)
                }
                .padding(.top, 4)
            case "yesno":
                let cur = answers.string(id)
                HStack(spacing: 10) {
                    ForEach(["da", "ne"], id: \.self) { opt in
                        Button { answer(id, opt) } label: {
                            Text(opt.uppercased()).font(C.display(15)).foregroundColor(cur == opt ? C.onSel : C.ink)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Capsule().fill(cur == opt ? C.sel : C.chalk))
                                .overlay(Capsule().stroke(cur == opt ? C.sel : C.stone, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 12)
            case "multi" where BodyMap.asks(q) && BodyArt.shared != nil:
                bodyCard(q)
            case "multi":
                let opts = q["options"].list.map { $0.asString }
                let on = Set(answers[id].list.map { $0.asString })
                FlowLayout(spacing: 6) {
                    ForEach(opts, id: \.self) { o in
                        Chip(title: o, on: on.contains(o)) {
                            var next = on
                            if next.contains(o) { next.remove(o) } else { next.insert(o) }
                            answers[id] = .arr(opts.filter { next.contains($0) }.map { .str($0) })
                        }
                    }
                }
                .padding(.top, 12)
            default:
                TextField("Upiši…", text: Binding(get: { answers.string(id) }, set: { answers[id] = .str($0) }), axis: .vertical)
                    .lineLimit(1...4).padding(.vertical, 10).input()
                    .padding(.top, 10)
            }
        }
    }

    // MARK: "Što je upaljeno?" on the body

    /// DA opens the body when the next question is answered on it, NE forgets what was marked.
    private func answer(_ id: String, _ opt: String) {
        answers[id] = .str(opt)
        let qs = questions
        for i in qs.indices.dropFirst() where qs[i - 1].string("id") == id && qs[i].bool("onlyIfYes") && BodyMap.asks(qs[i]) {
            let place = qs[i].string("id")
            if opt == "ne" { answers.remove(place) } else { ask(place) }
            return
        }
    }

    private func ask(_ id: String) {
        if BodyArt.shared == nil { return }
        hideKeyboard()
        still { asked = Asked(id: id) }
    }

    /// Without the system's slide: the popup brings its own motion.
    private func still(_ change: () -> Void) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t, change)
    }

    @ViewBuilder private func big(_ id: String, _ page: ScrollViewProxy) -> some View {
        if let art = BodyArt.shared {
            BodyPopup(art: art, sore: BodyMap.read(answers[id]), changed: { answers[id] = BodyMap.write($0) },
                      closing: { drop(id, page) }, closed: { still { asked = nil } })
                .seeThrough()
        }
    }

    /// The body is closing: the card drops into place and comes into view.
    private func drop(_ id: String, _ page: ScrollViewProxy) {
        if UIAccessibility.isReduceMotionEnabled {
            page.scrollTo("q-" + id)
            return
        }
        dropping = id
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.34)) {
                dropping = nil
                page.scrollTo("q-" + id)
            }
        }
    }

    /// What's marked on the body, small, with the names next to it; a tap opens the big one again.
    @ViewBuilder private func bodyCard(_ q: JSON) -> some View {
        let id = q.string("id")
        let sore = BodyMap.read(answers[id])
        let extra = BodyMap.extra(q["options"])
        HStack(alignment: .top, spacing: 12) {
            Button { ask(id) } label: { BodyTile(sore: sore, height: 118) }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 3) {
                if sore.isEmpty {
                    Text("Ništa nije označeno").font(C.bold(15)).foregroundColor(C.ink)
                    Text("Stisni gdje te boli da trener zna.").font(C.text(13)).foregroundColor(C.muted)
                } else {
                    Text(BodyMap.names(sore)).font(C.bold(15)).foregroundColor(C.ink)
                }
                Spacer(minLength: 8)
                Button { ask(id) } label: {
                    Text(sore.isEmpty ? "Označi na tijelu" : "Uredi").font(C.bold(15)).foregroundColor(C.ink).multilineTextAlignment(.center)
                        .padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 42)
                        .background(Capsule().stroke(C.stone, lineWidth: 1.2))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 12)
        // the coach's own options that the body doesn't have ("Lakat")
        if !extra.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(extra, id: \.self) { o in
                    Chip(title: o, on: sore[o] != nil) {
                        var next = sore
                        next[o] = sore[o] == nil ? .both : nil
                        answers[id] = BodyMap.write(next)
                    }
                }
            }
            .padding(.top, 14)
        }
    }

    /// "body": the big body with two muscles marked (also with none and with many), "bodycard": the questionnaire after it.
    private func applyShot() {
        let marked: [String: JSON] = [
            "body": ["Lijeva stražnja loža", "Listovi"], "bodycard": ["Lijeva stražnja loža", "Listovi"], "body-none": [],
            "body-many": ["Ramena", "Desna podlaktica", "Trbuh", "Donja leđa", "Lijevi gluteus", "Desna prednja loža", "Lijeva Ahilova tetiva"],
        ]
        guard let s = Shot.name, let names = marked[s], let q = questions.first(where: { BodyMap.asks($0) }) else { return }
        answers["q_sore"] = "da"
        answers[q.string("id")] = names
        if s != "bodycard" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { ask(q.string("id")) } }
    }

    private func finish() {
        let qs = questions
        var kept = JSON.object()
        var labels = JSON.object()
        for (i, q) in qs.enumerated() {
            let id = q.string("id")
            if shown(qs, i) && answers.has(id) { kept[id] = answers[id] }
            labels[id] = .str(q.string("text"))
        }
        var d = Wellness.daily(store, Prefs.athleteId, date)
        d["wellness"] = kept
        d["wellnessLabels"] = labels
        d["wellnessDone"] = true
        d["athleteName"] = .str(Prefs.name)
        store.put(Store.daily, d)
        if date == Fmt.today() {
            Reminders.clearDelivered()
            Reminders.schedule()
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Toast.shared.show("Hvala! Ugodan trening.")
        close()
    }
}
