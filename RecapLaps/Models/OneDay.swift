import Foundation

/// Things that are only true for a day (0.35): "Tomorrow's stand-up is canceled" stops being worth saying once tomorrow has passed. They leave the lists of what was decided and
/// stop going to the AI as current; the meeting's own summary keeps them. Strict on purpose: it has to be about a meeting or who's out, and name its day.
enum OneDay {
    private static let passing = Kept<String, Bool>(most: 5_000)

    /// Whether the words are about one day's meeting, or who's away.
    static func isPassing(_ text: String) -> Bool {
        passing.value(text) {
            let t = text.lowercased()
            func has(_ p: String) -> Bool { t.range(of: p, options: .regularExpression) != nil }
            let gathering = #"\b(stand-?ups?|scrums?|sync|meetings?|calls?|huddle|session|retro|review|demo)\b"#
            // The meeting itself is off or moved, not something decided at it: they sit close together.
            let off = #"(cancell?ed|called off|skipped|rescheduled|postponed|shortened|won.t happen|not happening|is off\b)"#
            return has(gathering + #"[^.;]{0,30}"# + off) || has(off + #"[^.;]{0,20}"# + gathering) || has(#"\bno (stand-?up|scrum|sync|meeting|call|huddle)\b"#)
                || has(#"\b(is|are|will be) (out|off|on leave|out of (the )?office)\b"#)
        }
    }

    /// `said`: when it was said, which "tomorrow" counts from. With no day in it, it's never over.
    static func isOver(_ text: String, said: Date, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard isPassing(text), let day = ActionDue.date(from: text, meetingDate: said, calendar: calendar) else { return false }
        return calendar.startOfDay(for: now) > calendar.startOfDay(for: day)
    }

    /// Older summaries say "tomorrow". Read on another day, it's the wrong day, so it's shown as its date.
    static func dated(_ text: String, said: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard !calendar.isDate(said, inSameDayAs: now), let next = calendar.date(byAdding: .day, value: 1, to: said) else { return text }
        return text.replacingOccurrences(of: #"(?i)\btomorrow\b"#, with: next.formatted(.dateTime.month(.abbreviated).day()), options: .regularExpression)
    }
}
