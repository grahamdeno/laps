import SwiftUI

/// One shelf on Home: a project, series or person, with the last thing said and what's still open. From 0.5.
struct ShelfCard: View {
    let shelf: MeetingLibrary.Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(shelf.name).font(Theme.heading()).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                Text(shelf.meetingIDs.count == 1 ? "1 meeting" : "\(shelf.meetingIDs.count) meetings")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
            if !shelf.lastLine.isEmpty {
                (Text("Last time: ").foregroundColor(Theme.inkSecondary) + Text(shelf.lastLine).foregroundColor(Theme.ink))
                    .font(Theme.subheadline).lineLimit(2)
            }
            HStack(spacing: 6) {
                if shelf.openCount > 0 {
                    Text("\(shelf.openCount) open").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.warning)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Theme.warning.opacity(0.14)))
                }
                if shelf.includesShared {
                    Text("includes shared meetings").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
                }
            }
        }
        .glassCard()
        .accessibilityElement(children: .combine)
    }
}
