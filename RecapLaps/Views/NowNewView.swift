import SwiftUI

/// What Jira says now, crossed out or BLANK, with the suggestion under it (0.49, drawing 37 approved 2026-12-29). The same wherever Jonas suggests a change to Jira.
struct NowNewView: View {
    let change: NowNew
    /// Unticked: it won't be made.
    var on = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(change.field).font(Theme.Pic.label).foregroundStyle(Theme.inkSecondary)
            if change.now.isEmpty { Text("BLANK").font(Theme.Pic.label).tracking(0.4).foregroundStyle(Theme.inkSecondary) }
            else { Text(change.now.joined(separator: "\n")).strikethrough(true, color: Theme.inkSecondary).font(Theme.Pic.soft).foregroundStyle(Theme.inkSecondary).lineLimit(10) }
            if change.new.isEmpty { Text("BLANK").font(Theme.Pic.label).tracking(0.4).foregroundStyle(on ? Theme.ink : Theme.inkSecondary) }
            else { ForEach(Array(change.new.enumerated()), id: \.offset) { _, t in Text(t).font(Theme.Pic.button).foregroundStyle(on ? Theme.ink : Theme.inkSecondary) } }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel(change.spoken)
    }
}

/// Several of them, by item.
struct NowNewList: View {
    let edits: [JiraFix.Edit]
    @EnvironmentObject private var store: MeetingStore

    private var keys: [String] { edits.reduce(into: []) { if !$0.contains($1.key) { $0.append($1.key) } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(keys, id: \.self) { k in
                Text(store.jira.item(k).map { "\(k), \($0.summary)" } ?? k).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).fixedSize(horizontal: false, vertical: true)
                ForEach(Array(edits.filter { $0.key == k }.enumerated()), id: \.offset) { n, e in
                    if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    NowNewView(change: NowNew.edit(e, store.jira) { store.jira.item($0)?.summary })
                }
            }
        }
    }
}
