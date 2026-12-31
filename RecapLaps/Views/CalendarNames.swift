import SwiftUI

/// Names for a recording from today's calendar (0.62.1): the nearest first, so a meeting is never typed by hand when it's on the calendar.
enum CalendarNames {
    static func choices(_ today: [UpcomingMeeting], near start: Date, title: String) -> [UpcomingMeeting] {
        var seen: Set<String> = [MeetingLibrary.key(title)]
        func far(_ m: UpcomingMeeting) -> TimeInterval { if let e = m.end, m.start <= start, start <= e { return 0 }; return abs(m.start.timeIntervalSince(start)) }
        return today.sorted { (far($0), $0.start) < (far($1), $1.start) }.filter { seen.insert(MeetingLibrary.key($0.title)).inserted }
    }
}

/// Which meeting this is: one tap on a name from the calendar, or type one.
struct MeetingNameSheet: View {
    let title: String
    let started: Date
    let use: (UpcomingMeeting) -> Void
    let rename: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var list: [UpcomingMeeting] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    BigTitle("Which meeting is this?")
                    if !list.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            PicLabel("ON YOUR CALENDAR TODAY").padding(.bottom, 6)
                            ForEach(Array(list.enumerated()), id: \.offset) { _, m in
                                Rectangle().fill(Theme.hairline).frame(height: 1)
                                Button { use(m); dismiss() } label: {
                                    HStack(spacing: 12) {
                                        Text(m.title).font(Theme.Pic.text).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                                        Text(m.start.clock).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                                    }
                                    .padding(.vertical, 10).frame(minHeight: 48).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).accessibilityHint("Names this recording")
                            }
                        }
                    } else { Text("Nothing else on your calendar today.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                    PicLabel("OR TYPE A NAME").padding(.top, 8)
                    TextField("Meeting name", text: $typed).textFieldStyle(.plain).font(Theme.Pic.plain).padding(.horizontal, 14).frame(minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1))
                        .submitLabel(.done).onSubmit(save)
                    Button("Use this name", action: save).buttonStyle(PrimaryButtonStyle()).disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(18)
            }
            .screenBackground().navigationTitle("").inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .task { list = CalendarNames.choices(CalendarReminders.shared.todaysMeetings(), near: started, title: title); typed = title }
        .frame(minWidth: 320, minHeight: 420)
    }

    private func save() {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        rename(t)
        dismiss()
    }
}

/// Under a recording that has no name of its own yet: the likeliest meetings, one tap each.
struct NameItRow: View {
    let started: Date
    let use: (UpcomingMeeting) -> Void
    let other: () -> Void
    @State private var list: [UpcomingMeeting] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Which meeting is this?").font(Theme.Pic.subStrong).foregroundStyle(Theme.ink)
            WrapRow(gap: 8) {
                ForEach(Array(list.prefix(3).enumerated()), id: \.offset) { _, m in Button(m.title) { use(m) }.buttonStyle(SmallButtonStyle(primary: false)).lineLimit(1) }
                WordButton(list.isEmpty ? "Name it" : "Another name", tall: true, other)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { list = CalendarNames.choices(CalendarReminders.shared.todaysMeetings(), near: started, title: "") }
    }
}

/// The meeting's name over a recording: a tap changes it.
struct LiveTitle<Under: View>: View {
    let title: String
    let tap: () -> Void
    @ViewBuilder let under: Under
    var body: some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink).lineLimit(1)
                    Image(systemName: "chevron.down").font(Theme.caption2.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                }
                under
            }
            .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Changes the name, from your calendar or your own words")
        // Only the words and their arrow are the button, not the empty room beside them (0.73).
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
