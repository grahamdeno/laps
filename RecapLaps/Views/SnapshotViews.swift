import SwiftUI

/// A project on one screen (0.9.5): readable from across a table or on a shared screen, and copied as text in one tap.
struct SnapshotView: View {
    let name: String
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    private var snapshot: ProjectSnapshot? {
        guard let page = store.project(named: name) else { return nil }
        let rows = DeskProjectPage.actions(for: page.name, store: store)
        return ProjectSnapshot.build(page, actions: rows.map { (item: $0.item, meeting: $0.meeting) })
    }

    var body: some View {
        let snap = snapshot
        NavigationStack {
            ScrollView {
                if let s = snap {
                    VStack(alignment: .leading, spacing: 20) {
                        header(s)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                            tile("NEXT", s.next, empty: "No milestones yet.")
                            tile("WHAT COULD STOP IT", s.risks, empty: "No open risks.", counts: s.riskCounts)
                            tile("WITH ME", s.mine, empty: "Nothing open with you.")
                            tile("WITH OTHERS", s.others, empty: "Nothing open with others.")
                            if !s.decided.isEmpty { tile("DECIDED LATELY", s.decided, empty: "") }
                            if !s.unknown.isEmpty { tile("NOT KNOWN YET", s.unknown, empty: "") }
                        }
                        Text("Built on this \(Platform.deviceWord) from the status page and open actions. Nothing is sent.")
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .padding(20)
                    .frame(maxWidth: 1000, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .textSelection(.enabled)
                } else {
                    Text("No status page for \(name) yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).padding(20)
                }
            }
            .screenBackground()
            .navigationTitle("Snapshot")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button(copied ? "Copied" : "Copy") {
                        Platform.pasteboardString = snap?.text
                        copied = true
                        Platform.announce("Snapshot copied")
                    }
                    .disabled(snap == nil)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 760, minHeight: 620)
        #endif
    }

    private func header(_ s: ProjectSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(s.name).font(Theme.title()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                StatusPill(level: s.level)
                if let was = s.was { Text("was \(was.words)").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                if s.setByUser { Text("Set by you").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            }
            if !s.why.isEmpty { Text(s.why).font(Theme.briefLead).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            Label(s.asOf, systemImage: s.quiet ? "exclamationmark.triangle" : "clock")
                .font(Theme.caption).foregroundStyle(s.quiet ? Theme.warning : Theme.inkSecondary)
        }
    }

    private func tile(_ title: String, _ lines: [ProjectSnapshot.Line], empty: String, counts: [Int]? = nil) -> some View {
        DeskCard(title: title) {
            if let counts, counts.contains(where: { $0 > 0 }) { riskWords(counts) }
            if lines.isEmpty { Text(empty).font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
            ForEach(lines) { l in
                VStack(alignment: .leading, spacing: 1) {
                    if let lead = l.lead {
                        HStack(spacing: 4) {
                            if l.alert { Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true) }
                            Text(lead)
                        }
                        .font(Theme.caption.weight(.semibold))
                        .foregroundStyle(l.alert ? Theme.warning : Theme.accentText)
                    }
                    Text(l.text).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// "1 with no owner · 2 owned": words, with a dot of colour beside each.
    private func riskWords(_ c: [Int]) -> some View {
        let parts: [(Int, String, Color)] = [(c[0], "not ROAMed", Theme.riskRed), (c[1], "owned", Theme.riskYellow),
                                             (c[2], "mitigated", Theme.riskGreen), (c[3], "accepted", Theme.riskGrey)]
        return HStack(spacing: 10) {
            ForEach(parts.filter { $0.0 > 0 }, id: \.1) { p in
                HStack(spacing: 4) {
                    Circle().fill(p.2).frame(width: 8, height: 8).accessibilityHidden(true)
                    Text("\(p.0) \(p.1)").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
            }
        }
    }
}

/// On a Jira item's page: the meetings that talked about it (0.9.5).
struct JiraHeardCard: View {
    let item: JiraItem
    let open: (UUID) -> Void
    @EnvironmentObject private var store: MeetingStore

    /// Worked out once per item, not on every redraw: it reads every transcript.
    @State private var hits: [JiraMentions.MeetingHit] = []

    var body: some View {
        DeskCard(title: "HEARD IN MEETINGS\(hits.isEmpty ? "" : " · \(hits.count)")") {
            if hits.isEmpty {
                Text("Not heard in a meeting yet.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
            }
            ForEach(hits) { h in
                Button { open(h.meeting.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(h.meeting.title).font(Theme.callout).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                        Text(h.meeting.startedAt.formatted(date: .abbreviated, time: .shortened) + (h.exact ? " · named by its key" : " · likely, by its words"))
                            .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .task(id: "\(item.key)-\(item.summary)-\(store.keptMeetings.count)") {
            hits = JiraMentions.meetings(for: item, in: store.keptMeetings, page: store.pageName(forJira: item.project))
        }
    }
}
