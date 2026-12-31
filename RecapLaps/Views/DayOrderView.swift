import SwiftUI

// Starting the day (0.75, drawing 87, approved 2026-12-31): the order, then "Ready to start?", then one thing at a time in the conversation. On iPad and Mac the order stays in sight beside it.

/// The day's list, with why each is there. What's done is crossed out and keeps its place.
struct DayOrderList: View {
    struct Row: Identifiable, Equatable { var id: String; var title: String; var why: String; var done: Bool }
    let rows: [Row]
    var at: String? = nil
    /// Set while the user is changing the order.
    var move: ((String, Int) -> Void)? = nil
    var open: ((String) -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { n, r in
                if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                HStack(alignment: .top, spacing: 12) {
                    if let open, !r.done { Button { open(r.id) } label: { words(n, r) }.buttonStyle(.plain).accessibilityHint("Works on this one now") } else { words(n, r) }
                    if let move {
                        HStack(spacing: 0) {
                            arrow("chevron.up", "Move \(r.title) up", off: n == 0) { move(r.id, -1) }
                            arrow("chevron.down", "Move \(r.title) down", off: n == rows.count - 1) { move(r.id, 1) }
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background { if r.id == at { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.selected) } }
                .padding(.horizontal, -12)
            }
        }
        .glassCard()
    }

    private func words(_ n: Int, _ r: Row) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Group { if r.done { Pic(.check, 20, color: Theme.live) } else { Text("\(n + 1)").font(Theme.Pic.text).foregroundStyle(Theme.link) } }.frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.named(r.title)).font(Theme.Pic.text).strikethrough(r.done).foregroundStyle(r.done ? Theme.inkSecondary : Theme.ink)
                if !r.why.isEmpty, !r.done { Text(store.named(r.why)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel("\(n + 1). \(r.title). \(r.done ? "Done" : r.why)").accessibilityAddTraits(r.id == at ? .isSelected : [])
    }

    private func arrow(_ s: String, _ said: String, off: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: s).font(Theme.icon).foregroundStyle(off ? Theme.hairline : Theme.link).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(off).accessibilityLabel(said)
    }
}

/// Why it matters, in a few lines from the records, then where to see it: the words said, or that part of the project.
struct UnderstandPart: View {
    let matter: Matter
    let push: (DeskRoute) -> Void
    let explain: () -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let g = store.group(of: matter)
        var seen = Set<UUID>()
        let meetings = (matter.how.compactMap(\.meeting) + matter.refs.compactMap(\.meeting)).filter { seen.insert($0).inserted }.compactMap { store.meeting($0) }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(matter.how.prefix(4).enumerated()), id: \.offset) { _, s in
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.named(s.text)).font(Theme.Pic.answer).foregroundStyle(Theme.ink)
                    if !s.from.isEmpty { Text(store.named(s.from)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .fixedSize(horizontal: false, vertical: true).padding(.leading, 14)
                .overlay(alignment: .leading) { Rectangle().fill(s.label == "NOT SURE YET" ? Theme.warning : Theme.name).frame(width: 3) }
            }
            if !meetings.isEmpty || !matter.project.isEmpty {
                PicLabel("SEE IT").padding(.top, 4)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(meetings.prefix(2).enumerated()), id: \.element.id) { n, m in
                        if n > 0 { line }
                        row("What was said", "\(m.title), \(m.startedAt.formatted(.dateTime.month(.wide).day()))") { push(.meeting(m.id)) }
                    }
                    if !matter.project.isEmpty {
                        if !meetings.isEmpty { line }
                        if let g { row("\(matter.project): \(g.name)", "Who has what, dates and tickets") { push(.projectGroup(matter.project, g.id)) } }
                        else { row(matter.project, "The whole project") { push(.project(matter.project)) } }
                    }
                }
                .glassCard()
            }
            WordButton("Explain it to me", explain)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var line: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
    private func row(_ t: String, _ d: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(d).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.link).accessibilityHidden(true)
            }
            .padding(.vertical, 9).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
