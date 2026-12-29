import SwiftUI

// What Jonas learns from the user (0.18): thumbs on what the AI wrote, quick checks, a line's history, and the page with all of it.

/// Great or off, on something the AI wrote. Good needs no tap. The thumb is kept at once; why is optional.
struct ThumbBar: View {
    let kind: String
    let target: String
    let text: String
    var project: String?
    var meetingID: UUID?
    /// Asks Jonas to fix the records too, once the user said what's true.
    var fix: ((String) -> Void)?
    /// Other small buttons on the same line (0.27).
    var before: AnyView?
    @EnvironmentObject private var store: MeetingStore
    @State private var asking = false

    private var mine: Thumb? { store.learned.thumb(kind, target) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: before == nil ? 8 : 0) {
                if let before { before.padding(.trailing, 10) }
                button(true)
                button(false)
                // Marked off during the meeting, where nothing opens: the reason can be given here, or never.
                if before == nil, !asking, let t = mine, !t.up, t.reasons.isEmpty, t.note == nil {
                    Button("What was off?") { asking = true }.buttonStyle(SmallButtonStyle(primary: false))
                }
                if before == nil, let c = mine?.correction { Text("You corrected this: \(c)").font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(3) }
                Spacer(minLength: 0)
            }
            if before != nil, let c = mine?.correction { Text("You corrected this: \(c)").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            if asking, let t = mine { panel(t) }
        }
    }

    private func button(_ up: Bool) -> some View {
        let on = mine?.up == up
        return Button {
            if on { asking.toggle() } else {
                store.setThumb(up, kind: kind, target: target, text: text, project: project, meetingID: meetingID)
                asking = true
            }
        } label: {
            Image(systemName: (up ? "hand.thumbsup" : "hand.thumbsdown") + (on ? ".fill" : ""))
                .font(Theme.icon).foregroundStyle(on ? Theme.accentText : Theme.inkSecondary)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(before == nil ? Theme.surfaceRaised : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(up ? "This was great" : "This was off")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func panel(_ t: Thumb) -> some View {
        ThumbPanel(thumb: t, kind: kind, canFix: fix != nil, save: { reasons, note in
            store.setThumb(t.up, kind: kind, target: target, text: text, project: project, meetingID: meetingID, reasons: reasons, note: note)
            asking = false
            Platform.announce("Saved")
            if !t.up, let note, !note.isEmpty, let fix {
                fix("This was wrong: \u{201C}\(text.prefix(300))\u{201D} What's true: \(note). What should change in my records?")
            }
        }, remove: {
            store.setThumb(nil, kind: kind, target: target, text: text, project: project, meetingID: meetingID)
            asking = false
        })
        .id(t.up)
    }
}

/// Great or off while a meeting records: one tap fills it, a second takes it back, and nothing opens (product owner, 2026-12-27).
struct QuickThumbs: View {
    let up: Bool?
    let rate: (Bool?) -> Void

    var body: some View {
        HStack(spacing: 0) {
            button(true)
            button(false)
        }
    }

    private func button(_ which: Bool) -> some View {
        let on = up == which
        return Button {
            rate(on ? nil : which)
            Platform.announce(on ? "Taken back" : "Saved")
        } label: {
            Image(systemName: (which ? "hand.thumbsup" : "hand.thumbsdown") + (on ? ".fill" : ""))
                .font(Theme.icon).foregroundStyle(on ? Theme.pink : Theme.inkSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(which ? "This was great" : "This was off")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct ThumbPanel: View {
    let thumb: Thumb
    let kind: String
    let canFix: Bool
    let save: ([String], String?) -> Void
    let remove: () -> Void
    @State private var picked: Set<String> = []
    @State private var note = ""

    private var choices: [String] { thumb.up ? Thumb.great.filter { $0 != "The question" || kind == "brief" } : Thumb.off }
    private var wantsNote: Bool { !thumb.up && (picked.contains(Thumb.notTrue) || picked.contains(Thumb.wrongPerson)) }
    private var said: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var footnote: String {
        if thumb.up { return "Jonas shows the AI this one as an example of what you like." }
        guard wantsNote else { return "The AI is told, so the next ones are better." }
        return canFix ? "Jonas remembers it, and suggests what to change in your records. You confirm each change."
            : "The briefs and summary that follow use what you say here."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(thumb.up ? "What made this one great?" : "What was off?").font(Theme.heading()).foregroundStyle(Theme.ink)
            FlowButtons {
                ForEach(choices, id: \.self) { c in
                    let on = picked.contains(c)
                    Button { if on { picked.remove(c) } else { picked.insert(c) } } label: {
                        Text(c).font(Theme.callout.weight(.semibold)).foregroundStyle(on ? Theme.onAccent : Theme.ink)
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(on ? Theme.accent : Theme.surface))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(on ? Theme.line : Theme.hairline, lineWidth: on ? 1 : 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if wantsNote {
                TextField("What's true instead", text: $note, axis: .vertical).lineLimit(1...4).font(Theme.callout).padding(12)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).stroke(Theme.hairline, lineWidth: 0.5))
            }
            Text(footnote).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            FlowButtons {
                Button(wantsNote && canFix && !said.isEmpty ? "Fix it" : "Save") { save(choices.filter(picked.contains), wantsNote ? said : nil) }
                    .buttonStyle(SmallButtonStyle(primary: true))
                Button("Take it off", action: remove).buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).stroke(Theme.hairline, lineWidth: 0.5))
        .onAppear { picked = Set(thumb.reasons); note = thumb.note ?? "" }
    }
}

// MARK: Quick checks

/// One thing Jonas isn't sure about, answered with a tap.
struct CheckCard: View {
    let check: QuickCheck
    @EnvironmentObject private var store: MeetingStore
    @State private var changing = false
    @State private var words = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch check {
            case .rule(let r):
                Text("MAKE THIS A RULE?").sectionLabel()
                lead(r.question)
                if !r.basis.isEmpty { small(r.basis) }
                FlowButtons {
                    yes("Always do that") { store.keepRule(r, project: nil) }
                    if let p = r.project { other("Only on \(p)") { store.keepRule(r, project: p) } }
                    other("No") { store.dropRule(r) }
                }
            case .stillTrue(let project, let item, let weeks):
                Text("STILL TRUE?").sectionLabel()
                lead(item.text)
                small("Decided on \(project), \(ShelfView.day(MilestoneOrder.firstHeard(item))). Nobody has mentioned it in \(weeks) weeks.")
                if changing {
                    TextField("What it is now", text: $words, axis: .vertical).lineLimit(1...4).font(Theme.callout).padding(12)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                    FlowButtons {
                        yes("Save") { store.itChanged(item, to: words, in: project) }.disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || words == item.text)
                        other("Cancel") { changing = false }
                    }
                } else {
                    FlowButtons {
                        yes("Still true") { store.stillTrue(item, in: project) }
                        other("It changed") { words = item.text; changing = true }
                        other("Not sure") { store.notSureYet(item) }
                    }
                }
            case .replaces(let project, let new, let old):
                Text("DOES THIS REPLACE IT?").sectionLabel()
                VStack(alignment: .leading, spacing: 2) {
                    Text(old.text).font(Theme.callout).strikethrough().foregroundStyle(Theme.inkSecondary).accessibilityLabel("Earlier: \(old.text)")
                    small("Decided on \(project), \(ShelfView.day(MilestoneOrder.firstHeard(old)))")
                }
                VStack(alignment: .leading, spacing: 2) {
                    lead(new.text)
                    if let s = new.sources.last { small("\(s.meetingTitle), \(ShelfView.day(s.date))") }
                }
                FlowButtons {
                    yes("Yes, replace it") { store.answerReplaces(new, old, true, in: project) }
                    other("Keep both") { store.answerReplaces(new, old, false, in: project) }
                }
            }
        }
        .glassCard()
    }

    private func lead(_ t: String) -> some View { Text(t).font(Theme.heading()).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
    private func small(_ t: String) -> some View { Text(t).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
    private func yes(_ t: String, _ go: @escaping () -> Void) -> some View { Button(t) { withAnimation(.easeOut(duration: 0.2)) { go() } }.buttonStyle(SmallButtonStyle(primary: true)) }
    private func other(_ t: String, _ go: @escaping () -> Void) -> some View { Button(t) { withAnimation(.easeOut(duration: 0.2)) { go() } }.buttonStyle(SmallButtonStyle(primary: false)) }
}

/// Today's quick checks, at most three a day.
struct ChecksPage: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let list = store.checksToday
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                deskTitle(list.isEmpty ? "Quick checks" : list.count == 1 ? "One quick check" : "\(list.count) quick checks")
                if list.isEmpty { Text("That's all for today.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
                ForEach(list) { CheckCard(check: $0) }
                Button { push(.learned) } label: { PlaceRow(title: "What Jonas has learned", detail: "Your rules, what you like and what changed", symbol: "lightbulb") }.buttonStyle(.plain)
            }
            .padding(20)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .deskPageTitle("Quick checks")
    }
}

// MARK: History

/// "Moved twice, 10 days later than first planned", opening what the line said each time. Nothing for a line that never changed.
struct HistoryLink: View {
    let item: ProjectStatus.Item
    let project: String
    @EnvironmentObject private var store: MeetingStore
    @State private var open = false

    var body: some View {
        if let h = ItemHistory.headline(item) {
            Button { open = true } label: {
                HStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath").accessibilityHidden(true)
                    Text(h).multilineTextAlignment(.leading)
                }
                .font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows what it said before")
            .sheet(isPresented: $open) { HistorySheet(item: item, project: project).environmentObject(store).sheetStyle() }
        }
    }
}

/// Where a line came from (0.52, drawing 39): what it says now beside what it said, each meeting, email or photo that changed it, and what waits on it.
struct HistorySheet: View {
    let item: ProjectStatus.Item
    let project: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var said: Heard?
    private struct Heard: Identifiable { let id: String; let item: ProjectStatus.Item }

    var body: some View {
        // The newest copy, in case it changed while this was open.
        let it = store.project(named: project)?.items.first { $0.id == item.id } ?? item
        let all = Array(it.timeline.reversed()), days = ItemHistory.dates(it)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    BigTitle(days.isEmpty ? it.text : ProjectLine.title(it.text))
                    if let now = days.last {
                        VStack(alignment: .leading, spacing: 6) {
                            PicLabel("DATE")
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if days.count > 1 {
                                    Text(Self.day(days[days.count - 2])).strikethrough(true, color: Theme.inkSecondary).foregroundStyle(Theme.inkSecondary)
                                        .accessibilityLabel("Was \(Self.day(days[days.count - 2])), now")
                                }
                                Text(Self.day(now)).foregroundStyle(Theme.ink)
                            }
                            .font(Theme.Pic.item).accessibilityElement(children: .combine)
                            if let v = all.first, all.count > 1 { Text("Changed \(ShelfView.day(v.at) == "Today" ? "today" : ShelfView.day(v.at)).").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                            if let h = ItemHistory.headline(it) { Text(h).font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
                    } else if let h = ItemHistory.headline(it) { Text(h).font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
                    VStack(alignment: .leading, spacing: 9) {
                        PicLabel("WHERE THIS CAME FROM")
                        ForEach(Array(all.enumerated()), id: \.offset) { i, v in row(v, of: it, first: i == 0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).glassCard()
                    waiting(it)
                }
                .padding(20)
                .frame(maxWidth: 760, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .screenBackground()
            .navigationTitle(project).inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $said) { HeardContextSheet(item: $0.item, project: project, fromHistory: true).environmentObject(store).sheetStyle() }
        }
    }

    private static func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }

    @ViewBuilder private func row(_ v: ProjectStatus.Item.Version, of it: ProjectStatus.Item, first: Bool) -> some View {
        let given = v.source.flatMap { store.meeting($0.meetingID)?.given }
        let line = PicRow(title: "\(v.source?.meetingTitle ?? "You changed it"), \(Self.day(v.at))", detail: ItemHistory.said(v, of: it), first: first,
                          mark: { Image(systemName: v.source == nil ? "pencil" : given?.kind.symbol ?? "waveform").font(Theme.icon).foregroundStyle(Theme.link).frame(width: 26).accessibilityHidden(true) },
                          end: { if v.source != nil { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true) } })
        if let s = v.source {
            Button { var then = it; then.sources = [s]; said = Heard(id: v.id, item: then) } label: { line.contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityHint("Shows the words")
        } else { line }
    }

    /// Only what the user said waits on it.
    @ViewBuilder private func waiting(_ it: ProjectStatus.Item) -> some View {
        let work = store.work(for: project), mine = work.steps.first { $0.itemID == it.id }
        let after = mine.map { work.after($0.id) } ?? []
        if let mine, !after.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                PicLabel("WAITS ON THIS")
                ForEach(Array(after.enumerated()), id: \.element.id) { i, s in
                    let early = s.date.flatMap { d in mine.date.map { d < $0 } } ?? false
                    PicRow(s.title, [s.who, s.date.map { (early ? "still " : "") + Self.day($0) + (early ? ", before this" : "") } ?? "no date yet"].compactMap { $0 }.joined(separator: ", "), warn: early, first: i == 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        }
    }
}

// MARK: What Jonas has learned

struct LearnedView: View {
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @State private var adding = false
    @State private var showRated = false
    @State private var opened: Opened?
    private struct Opened: Identifiable { var id: UUID { item.id }; let item: ProjectStatus.Item; let project: String }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                deskTitle("What Jonas has learned")
                if wide { DeskColumns { score; rules; likes } right: { lately; checks } } else { score; rules; likes; lately; checks }
                Text("Your rules, and pieces you called great, go to the AI when it writes for you. Ratings stay on your devices and in your own iCloud.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle("What Jonas has learned")
        .sheet(isPresented: $adding) { NoteSheet().environmentObject(store).sheetStyle() }
        .sheet(item: $opened) { HistorySheet(item: $0.item, project: $0.project).environmentObject(store).sheetStyle() }
        .onAppear { if Demo.isOn, Demo.screen == "p-give-source", opened == nil, let l = ItemHistory.lately(store.projects).first(where: { $0.project == "Orion" }) { opened = Opened(item: l.item, project: l.project) } }
        .sheet(isPresented: $showRated) { RatedPieces().environmentObject(store).sheetStyle() }
    }

    @ViewBuilder private var score: some View {
        let now = Date(), month = store.learned.score(30, before: now), before = store.learned.score(30, before: now.addingTimeInterval(-30 * 86_400))
        DeskCard {
            if month.all == 0 {
                Text("Nothing counted yet").font(Theme.heading()).foregroundStyle(Theme.ink)
                Text("As you check what Jonas suggests, this shows how much of it you keep.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(month.kept) of \(month.all)").font(Theme.title()).foregroundStyle(Theme.ink)
                    Text("suggestions kept").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                }
                Text("Last 30 days." + (before.all > 0 ? " It was \(before.kept) of \(before.all) the month before." : "")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var rules: some View {
        let list = store.knowHow.notes.filter { $0.scope != .action }.sorted { $0.updatedAt > $1.updatedAt }
        return DeskCard(title: "YOUR RULES · \(list.count)", trailing: AnyView(Button { adding = true } label: { Label("Add", systemImage: "plus").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }.buttonStyle(.plain).accessibilityLabel("Add a rule"))) {
            if list.isEmpty { Text("None yet. When you make the same correction a few times, Jonas asks whether it should be a rule.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(list) { NoteRow(note: $0, showAbout: true) }
        }
    }

    @ViewBuilder private var likes: some View {
        let up = store.learned.reasons(up: true), down = store.learned.reasons(up: false), n = store.learned.thumbs.count
        DeskCard(title: "WHAT YOU LIKE") {
            if n == 0 { Text("Tap a thumb under a brief, summary or answer when it was great or off. Good needs no tap.").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(up, id: \.reason) { r in line(r.reason, "hand.thumbsup.fill", "\(r.count) called great") }
            ForEach(down, id: \.reason) { r in line(r.reason, "hand.thumbsdown.fill", "\(r.count) called off") }
            if n > 0 {
                Button { showRated = true } label: { Text(n == 1 ? "See the one you rated" : "See all \(n) you rated").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }.buttonStyle(.plain)
            }
        }
    }

    private func line(_ t: String, _ symbol: String, _ d: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(Theme.caption).foregroundStyle(Theme.accentText).frame(width: 22).accessibilityHidden(true)
            Text(t).font(Theme.callout).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            Text(d).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .frame(minHeight: 32)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var lately: some View {
        let list = ItemHistory.lately(store.projects).prefix(6)
        if !list.isEmpty {
            DeskCard(title: "WHAT CHANGED LATELY") {
                ForEach(list, id: \.item.id) { l in
                    Button { opened = Opened(item: l.item, project: l.project) } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.item.text).font(Theme.callout).foregroundStyle(Theme.ink)
                                Text([l.project, ItemHistory.headline(l.item)].compactMap { $0 }.joined(separator: " · ")).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder private var checks: some View {
        let list = store.everyCheck
        if !list.isEmpty {
            Text("TO CHECK · \(list.count)").sectionLabel()
            ForEach(list.prefix(10)) { CheckCard(check: $0) }
        }
    }
}

/// Every piece the user rated, to take one back.
private struct RatedPieces: View {
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(store.learned.thumbs.sorted { $0.at > $1.at }) { t in
                        VStack(alignment: .leading, spacing: 6) {
                            Label("\(t.up ? "Great" : "Off") · \(t.kind.capitalized), \(ShelfView.day(t.at))", systemImage: t.up ? "hand.thumbsup.fill" : "hand.thumbsdown.fill")
                                .font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText)
                            Text(BriefCard.markdown(t.text)).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(6)
                            if !t.reasons.isEmpty { Text(t.reasons.joined(separator: ", ")).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                            if let c = t.correction { Text("What's true: \(c)").font(Theme.callout).foregroundStyle(Theme.ink) }
                            Button("Forget it") { store.setThumb(nil, kind: t.kind, target: t.target, text: t.text, project: t.project, meetingID: t.meetingID) }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                        .glassCard()
                    }
                }
                .padding(20)
            }
            .screenBackground()
            .navigationTitle("What you rated").inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
