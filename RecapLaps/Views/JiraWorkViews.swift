import SwiftUI
import UniformTypeIdentifiers

// Jira in Work, from the approved picture (0.31): the plan as bars, how many there are to decide, then one card at a time, one email and the proof.
// Everything else about Jira is behind "More in Jira".

/// The plan at a glance: a row per project over four months, each bar from its start to its end. Many start dates are blank in
/// Jira: then the bar is the weeks before it's due, and its beginning fades.
struct JiraBars: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    struct Bar: Identifiable { var id: String; var from: Double; var to: Double; var check: Bool; var knowsStart: Bool; var mark: JiraPlan.Mark }
    struct Row: Identifiable { var id: String; var name: String; var bars: [Bar] }

    static func rows(_ book: JiraBook, name: (String) -> String, order: [String], heard: [String: Date], now: Date = Date(), calendar: Calendar = .current) -> [Row] {
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        let end = calendar.date(byAdding: .month, value: 4, to: start) ?? now
        let span = end.timeIntervalSince(start)
        let rows: [Row] = Dictionary(grouping: book.items, by: \.project).compactMap { key, mine in
            let dated = JiraMilestones.dated(mine).filter { i in !i.isDone && (i.targetEnd.map { $0 < end } ?? false) }
            guard !dated.isEmpty else { return nil }
            var bars: [Bar] = [], last = 0.0
            for m in JiraPlan.marks(dated, all: mine, heard: heard, apart: span * 0.14, now: now, calendar: calendar) {
                let due = m.items.last?.targetEnd ?? m.date
                let look = m.check || m.late
                let ends: Double = due.timeIntervalSince(start) / span, begins: Double = m.date.timeIntervalSince(start) / span
                let to: Double = min(1, max(last + 0.09, ends))
                let lead: Double = look ? 0.16 : 0.22
                let planned: Date? = m.items.compactMap(\.targetStart).filter { $0 < due }.min()
                let starts: Double = planned.map { $0.timeIntervalSince(start) / span } ?? (begins - lead)
                let room: Double = last == 0 ? 0 : last + (planned == nil ? 0.06 : 0.02)
                let from: Double = max(room, min(to - 0.05, starts))
                guard from < to else { continue }
                bars.append(Bar(id: m.id, from: max(0, from), to: to, check: look, knowsStart: planned != nil, mark: m))
                last = to
            }
            return Row(id: key, name: name(key), bars: bars)
        }
        func place(_ r: Row) -> Int { order.firstIndex(of: MeetingLibrary.key(r.name)) ?? order.count }
        return rows.sorted { place($0) != place($1) ? place($0) < place($1) : $0.name < $1.name }
    }

    var body: some View {
        let rows = self.rows
        let names: CGFloat = rows.allSatisfy { $0.name.count < 7 } ? 58 : 100
        VStack(spacing: 14) {
            if rows.isEmpty { Text("Nothing in Jira has a date in the next four months.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, alignment: .leading) }
            ForEach(rows.prefix(8)) { r in row(r, names) }
            if rows.count > 8 { Text("\(rows.count - 8) more in the roadmap").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .padding(wide ? 22 : 16)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    /// Each Jira project under its page's name, the ones that need a look first.
    private var rows: [Row] {
        let pages: [ProjectStatus] = store.productsInOrder
        let order: [String] = pages.map { MeetingLibrary.key($0.name) }
        func name(_ k: String) -> String {
            if let page = store.pageName(forJira: k) { return page }
            return store.jira.items.first { $0.project == k }?.projectName ?? k
        }
        return Self.rows(store.jira, name: name, order: order, heard: store.jiraHeardDates())
    }

    private func row(_ r: Row, _ names: CGFloat) -> some View {
        HStack(spacing: 0) {
            Button { push(.jiraProject(r.id)) } label: {
                Text(r.name).font(Theme.Pic.button).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: names, height: 34, alignment: .leading).contentShape(Rectangle().inset(by: -5))
            }
            .buttonStyle(.plain).accessibilityHint("Opens its roadmap")
            GeometryReader { g in
                ZStack(alignment: .topLeading) {
                    lines(g.size.width)
                    ForEach(r.bars) { b in bar(b, r, g.size.width) }
                }
            }
            .frame(height: 34)
        }
    }

    private func lines(_ w: CGFloat) -> some View {
        ForEach(1..<5) { m in
            let x: CGFloat = w * CGFloat(m) / 4 - 1
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 34).offset(x: x)
        }
    }

    private func bar(_ b: Bar, _ r: Row, _ w: CGFloat) -> some View {
        let wide: CGFloat = w * CGFloat(b.to - b.from), x: CGFloat = w * CGFloat(b.from)
        return Button { open(b, r) } label: { shape(b).frame(width: wide, height: 26).contentShape(Rectangle().inset(by: -9)) }
            .buttonStyle(.plain)
            .help(b.mark.items.map(\.summary).joined(separator: "\n"))
            .accessibilityLabel(said(b, r))
            .offset(x: x, y: 4)
    }

    private func open(_ b: Bar, _ r: Row) {
        if b.mark.items.count == 1, let i = b.mark.items.first { push(.jiraItem(i.key)) } else { push(.jiraProject(r.id)) }
    }

    private func said(_ b: Bar, _ r: Row) -> String {
        let due = b.mark.date.formatted(.dateTime.month(.wide).day())
        return "\(r.name), \(b.mark.title()), due \(due)" + (b.knowsStart ? "" : ", no start date") + (b.check ? ", needs a look" : "")
    }

    @ViewBuilder private func shape(_ b: Bar) -> some View {
        let box = RoundedRectangle(cornerRadius: Theme.Radius.box, style: .continuous)
        if b.check { box.fill(Theme.surface).overlay(box.strokeBorder(Theme.warning, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))) }
        else if b.knowsStart { box.fill(Theme.accent).platinumRail(cornerRadius: Theme.Radius.box) }
        else { box.fill(LinearGradient(colors: [Theme.accent.opacity(0.15), Theme.accent, Theme.accent], startPoint: .leading, endPoint: .trailing)) }
    }
}

/// Work's Jira page.
struct JiraWork: View {
    var wide = false
    let push: (DeskRoute) -> Void
    let head: AnyView
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var ask = AskAnywhere.shared
    @State private var importing = false
    @State private var note: String?
    /// The export whose proof was read.
    @AppStorage("jiraProofSeen") private var seen = 0.0

    private var proofIsNew: Bool { store.jira.lastDiff?.proof != nil && seen != (store.jira.importedAt?.timeIntervalSince1970 ?? 1) }

    var body: some View {
        if store.jira.isEmpty {
            VStack(spacing: 0) { head.padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 22 : 12); JiraPlanView(wide: wide, push: push) }
        } else {
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: wide ? 16 : 14) {
                        if proofIsNew { JiraProofPage(push: push) { seen = store.jira.importedAt?.timeIntervalSince1970 ?? 1 } } else {
                            head
                            JiraBars(wide: wide, push: push)
                            if store.importSays { ImportRow(push: push) }
                            if !wide || ask.open { JiraReviewRow(push: push) }
                            if wide { said }
                            Button { importing = true } label: { Text("Open a new export").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
                                .buttonStyle(.plain).accessibilityHint("Shows what changed, and whether what you emailed yourself took")
                            if let note { Text(note).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity, alignment: .center).multilineTextAlignment(.center) }
                            Button { push(.jiraMore) } label: { Text("More in Jira").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }
                                .buttonStyle(.plain).accessibilityHint("The roadmap, every item, triage, your PI plan, and importing an export")
                        }
                    }
                    .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 22 : 12).padding(.bottom, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if wide, !ask.open {
                    Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
                    JiraReviewView(beside: true, push: push).frame(width: 356).background(Theme.surface.ignoresSafeArea())
                }
            }
            .screenBackground()
            .fileImporter(isPresented: $importing, allowedContentTypes: [.html, .commaSeparatedText, .plainText, .data]) { note = store.importJira(from: $0); if store.importSays { push(.jiraImport) } }
        }
    }

    /// Dates said out loud that Jira doesn't have.
    @ViewBuilder private var said: some View {
        let list = store.jiraSaid()
        if !list.isEmpty {
            DeskCard {
                PicLabel("MEETINGS SAID")
                VStack(spacing: 9) {
                    ForEach(Array(list.prefix(6).enumerated()), id: \.element.id) { n, s in
                        Button { push(.jiraItem(s.id)) } label: { PicRow(s.title, s.detail, first: n == 0).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityHint("Opens the Jira item")
                    }
                }
            }
        }
    }
}

/// "19 of 21 are in Jira": what the newest export says about what was emailed, once, on its own.
struct JiraProofPage: View {
    let push: (DeskRoute) -> Void
    let done: () -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        if let p = store.jira.lastDiff?.proof {
            let left = store.jira.changes.filter { p.missing.contains($0.id) }
            VStack(spacing: 16) {
                PicTick()
                Text("\(p.sent - left.count) of \(p.sent) are in Jira").font(Theme.Pic.big).tracking(-0.47).foregroundStyle(Theme.ink).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                Text(left.isEmpty ? "All of them took" : left.count == 1 ? "1 didn\u{2019}t take" : "\(left.count) didn\u{2019}t take").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .padding(.top, 22).frame(maxWidth: .infinity)
            if !left.isEmpty {
                DeskCard {
                    VStack(spacing: 9) {
                        ForEach(Array(left.prefix(8).enumerated()), id: \.element.id) { n, c in
                            PicRow(title: c.key, detail: c.kind == .create ? "New item" : c.field == JiraBook.targetEnd ? "Date" : c.field == "Assignee" ? "Owner" : c.field, first: n == 0) { EmptyView() } end: {
                                Button("Try again") { push(.jiraSend) }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("Try \(c.key) again")
                            }
                        }
                    }
                    if left.count > 8 { Text("and \(left.count - 8) more").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
            }
            Button(action: done) { Text("Back to Jira").font(Theme.Pic.button).foregroundStyle(Theme.link).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
        }
    }
}

/// The end of the review: how many, one question, one button.
struct JiraDone: View {
    var beside = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("jiraAdmin") private var admin = ""

    var body: some View {
        let n = store.jira.changes.count, skipped = store.jira.skipped
        VStack(alignment: .leading, spacing: 14) {
            PicTick()
            BigTitle(n == 0 ? "Nothing to change" : "\(n) to change" + (skipped > 0 ? ", \(skipped) skipped" : ""))
            if n == 0 {
                Text(skipped > 0 ? "\(skipped) skipped. They come back with your next export." : "New suggestions come with your next export or meeting.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            } else {
                DeskCard {
                    Text("Are you a Jira administrator?").font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    FlowButtons {
                        ForEach([("yes", "Yes"), ("no", "No"), ("unsure", "Not sure")], id: \.0) { v, t in
                            Button(t) { admin = v }.buttonStyle(SmallButtonStyle(primary: admin == v)).accessibilityAddTraits(admin == v ? .isSelected : [])
                        }
                    }
                    if admin.isEmpty { Text("It decides which steps you get.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What the email holds: the files, the steps in a line each, and Send, which opens Mail.
struct JiraEmailPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("jiraAdmin") private var admin = ""
    @State private var mail: OutgoingMail?
    @State private var notice: String?
    @State private var askingEmail = false
    @State private var typed = ""
    @State private var reading = false

    private var isAdmin: Bool { admin == "yes" }

    var body: some View {
        let files = JiraMail.files(store.jira, admin: isAdmin), names = files.names, steps = JiraMail.short(store.jira, admin: isAdmin)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if store.jira.changes.isEmpty { Text("Nothing to send yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) } else {
                    PicRow("To me", "Your Jira changes")
                    if admin.isEmpty { JiraDone(push: push) }
                    ForEach(names, id: \.self) { n in
                        HStack(spacing: 10) { Pic(.clip, 20); Text(n).font(Theme.Pic.text).foregroundStyle(Theme.ink); Spacer(minLength: 0) }
                            .padding(13)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                            .accessibilityElement(children: .combine).accessibilityLabel("File: \(n)")
                    }
                    VStack(alignment: .leading, spacing: 11) {
                        Text("\(files.updates == nil && files.new == nil ? "Change them" : "Load them"), \(steps.count) steps").font(Theme.Pic.text)
                        ForEach(Array(steps.enumerated()), id: \.offset) { i, s in HStack(alignment: .firstTextBaseline, spacing: 5) { Text("\(i + 1).").monospacedDigit(); Text(s) }.font(Theme.Pic.plain).padding(.leading, 7).accessibilityElement(children: .combine) }
                    }
                    .foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if let at = store.jira.importedAt, Date().timeIntervalSince(at) > 3 * 86_400, isAdmin {
                        Label("Your export is from \(JiraReview.day(at)). Export and import it again first, so the files don't carry old values.", systemImage: "exclamationmark.triangle").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                    }
                    if let notice { Text(notice).font(Theme.Pic.sub).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                    VStack(spacing: 0) {
                        word("Read the whole email") { reading = true }
                        word("See every change") { push(.jiraChanges) }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 14)
            .frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
        }
        .safeAreaInset(edge: .bottom) {
            if !store.jira.changes.isEmpty {
                Button { send() } label: { Text("Send").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle()).disabled(admin.isEmpty)
                    .accessibilityHint("Opens Mail with the files attached. You press Send there.")
                    .frame(maxWidth: 620).padding(.horizontal, wide ? 28 : 18).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: wide ? .leading : .center).background(Theme.ground)
            }
        }
        .screenBackground().deskPageTitle("Email")
        .sheet(isPresented: $reading) {
            NavigationStack {
                ScrollView { ReadingText(JiraMail.body(store.jira, admin: isAdmin)).frame(maxWidth: .infinity, alignment: .leading).padding(20) }
                    .screenBackground().navigationTitle("The email").inlineTitle()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { reading = false } } }
            }
            #if os(macOS)
            .frame(minWidth: 520, minHeight: 520)
            #endif
            .environmentObject(store).sheetStyle()
        }
        .mailing($mail, notice: { notice = $0; store.jiraSent() }, outcome: { said in
            if said == "Not sent" || said.hasPrefix("Mail couldn't") { notice = said + "."; return }
            store.jiraSent()
            var h = Handed(title: "Load your Jira changes", kind: .ticket); h.jira = "*"
            store.handOver(h)
            notice = "\(said). After you load them, export from Jira again and open it here: Jonas tells you which took."
        })
        .alert("Your work email", isPresented: $askingEmail) {
            TextField("you@work.com", text: $typed).emailContent()
            Button("Continue") {
                let e = typed.trimmingCharacters(in: .whitespaces)
                guard e.contains("@") else { notice = "That doesn't look like an email address."; return }
                AppSettings.workEmail = e
                send()
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The files and steps go here. You can change it in Settings, Email.") }
        .onDisappear { JiraFiles.clear() }
    }

    private func word(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).padding(.horizontal, 20).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    /// Changed one by one in Jira: each ticket with boxes to copy from (0.83). With new items, or files to load, the steps are needed too.
    private var byHand: String? {
        guard !isAdmin, !store.jira.changes.contains(where: { $0.kind == .create }) else { return nil }
        return TicketMail.html(store.jira.changes) { store.jira.item($0)?.summary }
    }

    private func send() {
        guard !AppSettings.workEmail.isEmpty else { askingEmail = true; return }
        let n = store.jira.changes.count
        mail = OutgoingMail(to: [AppSettings.workEmail], subject: "Your Jira changes, \(n)", body: JiraMail.body(store.jira, admin: isAdmin), files: JiraFiles.write(store.jira, admin: isAdmin), html: byHand)
    }
}

extension MeetingStore {
    struct JiraSaid: Identifiable { var id: String; var title: String; var detail: String; var due: Date }

    /// Dates meetings gave for Jira items that Jira has differently, soonest first.
    func jiraSaid() -> [JiraSaid] {
        var out: [JiraSaid] = []
        for page in projects {
            let cands = JiraMilestones.dated(jiraItems(forPage: page.name))
            guard !cands.isEmpty else { continue }
            for r in MilestoneOrder.rows(page.open(.milestone)) {
                guard let due = r.due, r.item.reportUses != "jira", let l = JiraMilestones.link(r.item, among: cands), let end = l.item.targetEnd, abs(due.timeIntervalSince(end)) > 2 * 86_400,
                      !out.contains(where: { $0.id == l.item.key }) else { continue }
                let who = r.item.roamOwner.map { MeetingBrief.first($0) }, at = r.item.sources.last?.meetingTitle
                out.append(JiraSaid(id: l.item.key, title: "\(ProjectLine.title(r.item.text)), \(due.formatted(.dateTime.month(.wide).day()))", detail: [who, at].compactMap { $0 }.joined(separator: ", "), due: due))
            }
        }
        return out.sorted { $0.due < $1.due }
    }
}
