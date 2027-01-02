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
    /// The user opened something in the side: in a narrow window it comes first.
    var sideFirst = false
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

    /// The conversation's day starts at 4 in the morning (0.85): at midnight it used to start over in front of someone still up. By the clock alone, so
    /// every device agrees on it.
    static let startsAt = 4

    static func day(_ now: Date = Date(), calendar: Calendar = .current) -> String {
        guard calendar.component(.hour, from: now) < startsAt, let before = calendar.date(byAdding: .day, value: -1, to: now) else { return TodayLog.day(now) }
        return TodayLog.day(before)
    }

    /// The last day's conversation from the week before this one, and what to call it: "Yesterday" or its weekday.
    static func before(_ all: [Discussion], now: Date = Date(), calendar: Calendar = .current) -> (id: UUID, name: String)? {
        let here = calendar.component(.hour, from: now) < startsAt ? calendar.date(byAdding: .day, value: -1, to: now) ?? now : now
        for back in 1...6 {
            guard let d = calendar.date(byAdding: .day, value: -back, to: here) else { continue }
            let id = shared(TodayLog.day(d))
            if all.contains(where: { $0.id == id && !$0.turns.isEmpty }) { return (id, back == 1 ? "Yesterday" : d.formatted(.dateTime.weekday(.wide))) }
        }
        return nil
    }

    static func id(_ now: Date = Date(), _ d: UserDefaults = .standard) -> UUID {
        let day = Self.day(now), kept = (d.string(forKey: dayKey) ?? "").split(separator: "|").map(String.init)
        if kept.count == 2, kept[0] == day, let id = UUID(uuidString: kept[1]) { return id }
        let id = shared(day)
        d.set("\(day)|\(id.uuidString)", forKey: dayKey)
        d.removeObject(forKey: aboutKey)
        return id
    }

    /// The day's own, the same on every device (0.73): each made one for itself before, so what was said on the iPhone's Today never showed on the Mac's.
    static func shared(_ day: String) -> UUID {
        func mix(_ seed: UInt64) -> [UInt8] {
            var h = seed
            for b in Array("jonas.today.\(day)".utf8) { h = (h ^ UInt64(b)) &* 1_099_511_628_211 }
            return (0..<8).map { UInt8(truncatingIfNeeded: h >> (UInt64($0) * 8)) }
        }
        let b = mix(14_695_981_039_346_656_037) + mix(7_809_847_782_465_536_322)
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], (b[6] & 0x0F) | 0x80, b[7], (b[8] & 0x3F) | 0x80, b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }

    static func tag(_ turn: UUID, key: String, title: String, _ d: UserDefaults = .standard) {
        var all = d.dictionary(forKey: aboutKey) as? [String: String] ?? [:]
        all[turn.uuidString] = key + "\n" + title
        d.set(all, forKey: aboutKey)
    }

    /// The same from the questions themselves, which say what they were about on every device (0.75).
    static func groups(_ turns: [Discussion.Turn], _ d: UserDefaults = .standard) -> [Group] {
        var out: [Group] = []
        let here = d.dictionary(forKey: aboutKey) as? [String: String] ?? [:]
        for t in turns {
            // It stays where it was said, also when its answer turned out to be about something else (0.83).
            let g = here[t.id.uuidString] != nil ? groups([t.id], d)[0] : t.aboutKey.map { Group(key: $0, title: t.aboutTitle ?? "", turns: [t.id]) } ?? groups([t.id], d)[0]
            if let last = out.last, last.key == g.key { out[out.count - 1].turns.append(t.id) } else { out.append(g) }
        }
        return out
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
