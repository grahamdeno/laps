import SwiftUI

// Today is the conversation (0.65, drawing 72, approved 2026-12-30): what's said is typed on the page and answered there, under the thing it's about. The box grows
// upward as it's typed in, and the page moves up with it.

/// What Today puts into its conversation.
struct TodayPage {
    /// The day, how many need the user, the play button and Settings.
    var header: AnyView
    /// The one thing on top.
    var item: AnyView
    /// Quiet words that lead somewhere, and when it was worked out.
    var links: AnyView
    /// iPad and Mac: what sits beside it.
    var side: AnyView?
    /// What's on top, so talk about it stays under it, and moves above when the next thing comes.
    var key: String
    var title: String
    var suggestions: [String]
    var find: () -> Void
    var refresh: () -> Void
}

/// Which conversation is today's, and what each question was about. On this device only; the conversation itself is kept with the others.
enum TodayThread {
    private static let dayKey = "todayThread", aboutKey = "todayThreadAbout"

    static func id(_ now: Date = Date(), _ d: UserDefaults = .standard) -> UUID {
        let day = TodayLog.day(now), kept = (d.string(forKey: dayKey) ?? "").split(separator: "|").map(String.init)
        if kept.count == 2, kept[0] == day, let id = UUID(uuidString: kept[1]) { return id }
        let id = UUID()
        d.set("\(day)|\(id.uuidString)", forKey: dayKey)
        d.removeObject(forKey: aboutKey)
        return id
    }

    static func tag(_ turn: UUID, key: String, title: String, _ d: UserDefaults = .standard) {
        var all = d.dictionary(forKey: aboutKey) as? [String: String] ?? [:]
        all[turn.uuidString] = key + "\n" + title
        d.set(all, forKey: aboutKey)
    }

    struct Group: Identifiable, Equatable { var key: String; var title: String; var turns: [UUID]; var id: UUID { turns[0] } }

    /// Questions in a row about the same thing go together. The last group is the one still on top when its key is `key`.
    static func groups(_ turns: [UUID], _ d: UserDefaults = .standard) -> [Group] {
        let all = d.dictionary(forKey: aboutKey) as? [String: String] ?? [:]
        var out: [Group] = []
        for t in turns {
            let parts = (all[t.uuidString] ?? "").split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let key = parts.first ?? "", title = parts.count > 1 ? parts[1] : ""
            if let last = out.last, last.key == key { out[out.count - 1].turns.append(t) } else { out.append(Group(key: key, title: title, turns: [t])) }
        }
        return out
    }
}

/// Short ways to answer or ask, over the box while it's empty.
struct TodaySuggestions: View {
    let list: [String]
    let send: (String) -> Void
    let find: () -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(list, id: \.self) { q in Button { send(q) } label: { face(q) }.buttonStyle(.plain) }
                Menu {
                    ForEach(["What do I owe this week?", "What changed since Monday?", "What\u{2019}s at risk right now?"], id: \.self) { q in Button(q) { send(q) } }
                    if store.isOn(.jobs) {
                        Section("Give Jonas a job") { ForEach([JobKind.agenda, .premortem, .themes], id: \.self) { k in Button(k.title) { AskAnywhere.shared.go = .jobStart(k, "") } } }
                    }
                    Button("Find something", action: find)
                } label: { face("More") }
            }
            .padding(.horizontal, 20)
        }
    }

    private func face(_ t: String) -> some View {
        Text(t).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).lineLimit(1).padding(.horizontal, 14).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1))
            .contentShape(Rectangle())
    }
}
