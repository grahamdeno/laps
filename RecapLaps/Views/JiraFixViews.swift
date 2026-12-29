import SwiftUI

/// The answer to one gap in Jira, worked out when it opens (0.45, drawing approved 2026-12-28): what to do, what to ask, what it rests on.
struct JiraFixView: View {
    let gap: JiraGap
    var wide = false
    /// Answered: on to the next.
    let done: () -> Void
    let skip: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var fixer = JiraFixer.shared
    /// What the user unticked, by option and place.
    @State private var off: [UUID: Set<Int>] = [:]
    @State private var changing = false
    @State private var words = ""
    @State private var telling: Tell?
    @FocusState private var typing: Bool

    private var fix: JiraFix? { store.jiraFix(gap) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if fixer.working == gap.id {
                HStack(spacing: 10) { ProgressView().tint(Theme.accentText); Text("Working it out from your meetings and Jira").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.frame(minHeight: 44)
            } else if let p = fixer.problem[gap.id] {
                Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                FlowButtons {
                    Button("Try again") { run() }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("Skip", action: skip).buttonStyle(SmallButtonStyle(primary: false))
                }
            } else if let f = fix { answer(f) }
        }
        .task(id: gap.id) { if fix == nil, fixer.problem[gap.id] == nil { await fixer.work(gap, store: store) } }
        .sheet(item: $telling) { t in
            TellPanel(tell: t) { telling = nil }.environmentObject(store).presentationDetents([.height(480), .large]).presentationDragIndicator(.visible).sheetStyle()
        }
    }

    private func run(_ words: String = "") { Task { await fixer.work(gap, store: store, words: words) } }

    @ViewBuilder private func answer(_ f: JiraFix) -> some View {
        let options = f.options.filter { !$0.used }
        if !f.detail.isEmpty, f.detail != gap.detail { Text(f.detail).font(Theme.Pic.sub).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
        if wide {
            let half = options.count > 1 ? (options.count + 1) / 2 : 1
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 14) { ForEach(options.prefix(half)) { card($0, f) }; rest }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 14) { ForEach(options.dropFirst(half)) { card($0, f) }; ask(f); why(f) }.frame(maxWidth: .infinity)
            }
        } else {
            ForEach(options) { card($0, f) }
            ask(f)
            why(f)
            rest
        }
    }

    // MARK: One option

    private func card(_ o: JiraFix.Option, _ f: JiraFix) -> some View {
        let dates = JiraFix.dates(o), many = f.pickOne && f.options.count > 1
        let shown = o.edits.enumerated().filter { !($0.element.act == "set" && [JiraBook.targetStart, JiraBook.targetEnd].contains($0.element.field) && $0.element.key == f.keys.first) }
        return VStack(alignment: .leading, spacing: 10) {
            if o.best, many { pill("I\u{2019}d do this") }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(o.label.isEmpty ? "What I\u{2019}d change" : o.label).font(Theme.Pic.text).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if let e = dates.end { Text((dates.start.map { JiraReview.day($0) + " to " } ?? "By ") + JiraReview.day(e)).font(Theme.Pic.subStrong).foregroundStyle(Theme.link) }
            }
            if !o.why.isEmpty { Text(o.why).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            ForEach(shown, id: \.offset) { n, e in edit(n, e, o, f) }
            if !o.cost.isEmpty { Text(o.cost).font(Theme.Pic.subStrong).foregroundStyle(many && !o.best ? Theme.warning : Theme.ink).fixedSize(horizontal: false, vertical: true) }
            Button(button(o, f)) { use(o, f) }.buttonStyle(SmallButtonStyle(primary: o.best || !many)).disabled(nothing(o, f))
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func pill(_ t: String) -> some View { Text(t).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).padding(.horizontal, 10).padding(.vertical, 5).background(Capsule().fill(Theme.selected)) }

    /// Criteria are ticked line by line; other changes one by one, when there are several.
    @ViewBuilder private func edit(_ n: Int, _ e: JiraFix.Edit, _ o: JiraFix.Option, _ f: JiraFix) -> some View {
        if e.act == "create" { ticket(e) }
        else if e.field == "Acceptance Criteria" {
            let lines = JiraItem.lines(e.to)
            if e.key != f.keys.first { Text(e.key).font(Theme.Pic.subStrong).foregroundStyle(Theme.link) }
            ForEach(Array(lines.enumerated()), id: \.offset) { i, l in tick(l, "", 1000 * (n + 1) + i, o, able: lines.count > 1 && e.key == f.keys.first) }
        } else { let t = words(e, o); tick(t.0, t.1, n, o, able: o.edits.count > 1) }
    }

    private func tick(_ title: String, _ under: String, _ n: Int, _ o: JiraFix.Option, able: Bool) -> some View {
        let on = !(off[o.id]?.contains(n) ?? false)
        let label = HStack(alignment: .top, spacing: 12) {
                if able { Image(systemName: on ? "checkmark.square.fill" : "square").font(Theme.icon).foregroundStyle(on ? Theme.link : Theme.inkSecondary).frame(width: 26).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(Theme.Pic.plain).foregroundStyle(on ? Theme.ink : Theme.inkSecondary)
                    if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: able ? 44 : 24).contentShape(Rectangle())
        // One change has nothing to pick: words, not a dimmed button.
        return Group {
            if able {
                Button { if on { off[o.id, default: []].insert(n) } else { off[o.id]?.remove(n) } } label: { label }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            } else { label }
        }
    }

    private func name(_ k: String, _ o: JiraFix.Option) -> String {
        store.jira.item(k)?.summary ?? o.edits.first { $0.act == "create" && $0.key == k }?.summary ?? k
    }

    /// What one change does, and why.
    private func words(_ e: JiraFix.Edit, _ o: JiraFix.Option) -> (String, String) {
        let i = store.jira.item(e.key), new = o.edits.contains { $0.act == "create" && $0.key == e.key }, me = new ? "The new ticket" : e.key
        let why = e.why.isEmpty ? "" : ". " + e.why
        if e.act == "link" {
            let other = o.edits.contains { $0.act == "create" && $0.key == e.to } ? "the new ticket" : e.to
            return ("\(me) \(e.field) \(other)", e.why)
        }
        switch e.field {
        case "Epic Link", "Parent Link": return (i?.summary ?? e.key, e.key + (gap.kind == .initiatives ? "" : ", under \(name(e.to, o))") + why)
        case "Status": return ("\(e.key) becomes \(e.to)", "\(i?.summary ?? ""), now \(i?.status ?? "")" + why)
        case "Component/s": return ("\(e.key) moves to \(e.to)", "Now \(i?.components.joined(separator: ", ") ?? "with nobody")" + why)
        case "Summary": return (e.to, "\(e.key), new title" + why)
        case "Description": return (e.to, "\(e.key), new description" + why)
        case "Priority": return ("\(e.key) becomes \(e.to)", "Now \(i?.priority ?? "not set")" + why)
        case "Assignee": return ("\(e.key) goes to \(e.to)", "Now with \(i?.assignee.map(PersonName.clean) ?? "nobody")" + why)
        case "Sprint": return ("\(e.key) moves to \(e.to)", "\(i?.summary ?? ""), now \(i?.sprint ?? "in no sprint")" + why)
        case JiraBook.targetStart, JiraBook.targetEnd:
            let was = e.field == JiraBook.targetStart ? i?.targetStart : i?.targetEnd
            return ("\(e.key) \(e.field == JiraBook.targetStart ? "starts" : "ends") \(JiraBook.day(e.to).map(JiraReview.day) ?? e.to)", "\(i?.summary ?? "")\(was.map { ", was \(JiraReview.day($0))" } ?? "")" + why)
        default: return (e.to, e.key)
        }
    }

    private func ticket(_ e: JiraFix.Edit) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            pill("New \(e.type.lowercased()), \(e.component.isEmpty ? e.project : e.component)")
            Text(e.summary).font(Theme.Pic.text).foregroundStyle(Theme.ink)
            if !e.description.isEmpty { Text(e.description).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            if !e.criteria.isEmpty {
                Text("Done when").font(Theme.Pic.subStrong).foregroundStyle(Theme.ink)
                ForEach(Array(e.criteria.enumerated()), id: \.offset) { _, c in Text("\u{2022} \(c)").font(Theme.Pic.sub).foregroundStyle(Theme.ink) }
            }
        }
        .fixedSize(horizontal: false, vertical: true).padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.ground))
    }

    private func criteria(_ o: JiraFix.Option, _ f: JiraFix) -> (n: Int, lines: [String])? {
        o.edits.firstIndex { $0.field == "Acceptance Criteria" && $0.key == f.keys.first }.map { ($0, JiraItem.lines(o.edits[$0].to)) }
    }
    private func kept(_ o: JiraFix.Option, _ f: JiraFix) -> [String]? {
        guard let c = criteria(o, f) else { return nil }
        return c.lines.enumerated().filter { !(off[o.id]?.contains(1000 * (c.n + 1) + $0.offset) ?? false) }.map(\.element)
    }
    private func nothing(_ o: JiraFix.Option, _ f: JiraFix) -> Bool {
        if let k = kept(o, f), k.isEmpty, o.edits.count == 1 { return true }
        return o.edits.indices.allSatisfy { off[o.id]?.contains($0) ?? false }
    }

    private func button(_ o: JiraFix.Option, _ f: JiraFix) -> String {
        let n = o.edits.indices.filter { !(off[o.id]?.contains($0) ?? false) && o.edits[$0].act != "create" }.count
        let links = o.edits.contains { $0.act == "link" }, makes = o.edits.filter { $0.act == "create" }
        if gap.kind == .initiatives { return makes.isEmpty ? (n == 1 ? "Add it" : "Add these \(n)") : "Make it, with \(n == 1 ? "this one" : "these \(n)")" }
        if !makes.isEmpty { return links ? "Add \(makes.count == 1 ? "it" : "them") and link" : makes.count == 1 ? "Add the ticket" : "Add the \(makes.count) tickets" }
        if JiraFix.dates(o).end != nil, o.best { return "Use these dates" }
        if criteria(o, f) != nil { return "Use these" }
        return f.pickOne && f.options.count > 1 ? "Use this" : links && n == 1 ? "Link them" : "Change it in my list"
    }

    private func use(_ o: JiraFix.Option, _ f: JiraFix) {
        store.useFix(f, o, off: (off[o.id] ?? []).filter { $0 < 1000 }, lines: kept(o, f))
        TubeDrums.play(.right)
        if store.jiraFix(gap).map({ $0.state != "ready" }) ?? true { done() }
    }

    // MARK: What to ask, and why

    @ViewBuilder private func ask(_ f: JiraFix) -> some View {
        if !f.questions.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                PicLabel(gap.kind == .criteria ? "ASK THE TEAM, TO SHARPEN IT" : "ONE TO CHECK")
                ForEach(Array(f.questions.enumerated()), id: \.offset) { n, q in
                    if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(q.text).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        let under = [q.who, q.why].filter { !$0.isEmpty }.joined(separator: ". ")
                        if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                        if let a = q.asked { Text("Asked \(JiraReview.day(a))").font(Theme.Pic.subStrong).foregroundStyle(Theme.link) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                let who = f.questions.filter { $0.asked == nil }.map(\.who).reduce(into: [String]()) { if !$1.isEmpty, !$0.contains($1) { $0.append($1) } }
                FlowButtons {
                    ForEach(who, id: \.self) { p in Button("Ask \(Tell.first(p))") { tell(p, f) }.buttonStyle(SmallButtonStyle(primary: false)) }
                    if who.isEmpty { Button("Copy the \(f.questions.count == 1 ? "question" : "questions")") { Platform.pasteboardString = f.questions.map(\.text).joined(separator: "\n"); Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false)) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
    }

    private func tell(_ who: String, _ f: JiraFix) {
        let mine = f.questions.filter { $0.who == who && $0.asked == nil }.map(\.text), k = f.keys.first ?? "", about = [k, store.jira.item(k)?.summary ?? gap.title].filter { !$0.isEmpty }.joined(separator: ", ")
        let first = Tell.first(who)
        var body = "\(first), about \(about): " + (mine.first ?? "")
        if mine.count > 1 {
            let lines: [String] = mine.enumerated().map { "\($0.offset + 1). \($0.element)" }
            body = "\(first), \(mine.count) questions about \(about):\n" + lines.joined(separator: "\n")
        }
        var t = Tell(who: who, project: store.jira.item(k).flatMap { store.pageName(forJira: $0.project) } ?? "", words: body, subject: "Questions about \(k.isEmpty ? gap.title : k)")
        let id = f.id
        t.done = { store.askedAbout(id, mine) }
        telling = t
    }

    @ViewBuilder private func why(_ f: JiraFix) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !f.evidence.isEmpty {
                PicLabel(gap.kind == .dates || gap.kind == .sprint ? "WHAT I PLANNED AROUND" : gap.kind == .criteria ? "WHERE IT COMES FROM" : "WHY I THINK SO")
                ForEach(Array(f.evidence.enumerated()), id: \.offset) { _, e in Text("\u{2022} \(e)").font(Theme.Pic.sub).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            }
            if let d = store.jira.importedAt {
                Text(Date().timeIntervalSince(d) > 7 * 86_400 ? "Jira as of your export from \(JiraReview.day(d)). A new one would make this surer." : "Jira as of your export from \(JiraReview.day(d)).").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private var rest: some View {
        VStack(alignment: .leading, spacing: 10) {
            if changing {
                TextField("Say what to change", text: $words, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(Theme.Pic.plain).focused($typing).submitLabel(.send).returnSends($words, again)
                    .padding(.horizontal, 15).padding(.vertical, 12).overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                Button("Work it out again", action: again).buttonStyle(SmallButtonStyle(primary: true)).disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            FlowButtons {
                if !changing { Button("Change it") { changing = true; typing = true }.buttonStyle(SmallButtonStyle(primary: false)) }
                Button("It\u{2019}s fine as it is") { store.jiraFine(gap); done() }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Skip", action: skip).buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("It comes back with your next export")
            }
            Text("What you use goes on your Jira list. Nothing changes in Jira until you load it.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }

    private func again() {
        let w = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !w.isEmpty else { return }
        words = ""; changing = false; off = [:]
        run(w)
    }
}
