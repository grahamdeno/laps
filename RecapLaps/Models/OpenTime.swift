import Foundation

/// A meeting on its way to the user's calendar (0.39, approved 2026-12-28): what Apple's event form is filled in with.
struct CalendarPut: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var notes: String
    var minutes: Int
    /// Every so many weeks; nil happens once.
    var everyWeeks: Int?
    /// When, in the user's words ("Thursday at 2"), or nil for the first open time.
    var when: String?
    /// People to invite: Apple lets no app fill them in, so these are copied for the user to paste.
    var addresses: [String] = []
    var names: [String] = []

    init(_ d: MailDraft, addresses: [String] = []) {
        title = d.subject
        minutes = OpenTime.minutes(d.length)
        everyWeeks = OpenTime.weeks(d.repeats)
        when = d.when
        names = d.to
        self.addresses = addresses
        notes = [d.purpose, (d.agenda ?? []).isEmpty ? nil : "Agenda:\n" + (d.agenda ?? []).map { "- \($0)" }.joined(separator: "\n"), d.body.isEmpty || d.body.hasPrefix("When: ") ? nil : d.body]
            .compactMap { $0 }.joined(separator: "\n\n")
    }

    /// What the screen says as the form opens.
    var hint: String {
        guard !addresses.isEmpty else { return names.isEmpty ? "" : "Add \(NextStep.list(names.map(Tell.first))) under Invitees." }
        return (addresses.count == 1 ? "The address is copied." : "\(addresses.count) addresses are copied.") + " Paste under Invitees."
    }
}

/// Lengths, repeats and the first open time on the user's own calendar. Pure, on the device.
enum OpenTime {
    static func minutes(_ words: String?) -> Int {
        let w = (words ?? "").lowercased()
        let n = w.split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { Double($0) }.first ?? (w.contains("half") ? 0.5 : w.contains("hour") ? 1 : 30)
        let m = w.contains("hour") || w.contains("hr") ? Int(n * 60) : Int(n)
        return (5...480).contains(m) ? m : 30
    }

    static func weeks(_ words: String?) -> Int? {
        let w = (words ?? "").lowercased()
        guard !w.isEmpty else { return nil }
        if ["two week", "2 week", "biweekly", "bi-weekly", "other week", "second week", "fortnight"].contains(where: w.contains) { return 2 }
        if let n = w.split(whereSeparator: { !$0.isNumber }).compactMap({ Int($0) }).first, w.contains("week"), (1...12).contains(n) { return n }
        if w.contains("three week") { return 3 }
        if w.contains("four week") { return 4 }
        return w.contains("week") ? 1 : nil
    }

    /// The first stretch free of `busy`, on the half hour, on a workday between 9 and 5, at least an hour from now. With `day`, only on that day, or nil when it's full.
    static func first(_ minutes: Int, busy: [DateInterval], now: Date, day: Date? = nil, calendar: Calendar = .current) -> Date? {
        let from = now.addingTimeInterval(3600)
        for n in 0..<(day == nil ? 21 : 1) {
            guard let d = day.map(calendar.startOfDay(for:)) ?? calendar.date(byAdding: .day, value: n, to: calendar.startOfDay(for: now)) else { continue }
            if day == nil, calendar.isDateInWeekend(d) { continue }
            for half in 18..<34 {
                guard let start = calendar.date(bySettingHour: half / 2, minute: half % 2 * 30, second: 0, of: d), let close = calendar.date(bySettingHour: 17, minute: 0, second: 0, of: d) else { continue }
                let end = start.addingTimeInterval(Double(minutes) * 60)
                guard start >= from, end <= close, !busy.contains(where: { $0.start < end && $0.end > start }) else { continue }
                return start
            }
        }
        return nil
    }

    /// The time in the user's words: "2 pm", "at 2", "14:30". Working hours when it doesn't say.
    static func clock(_ words: String) -> (hour: Int, minute: Int)? {
        let w = words.lowercased()
        if w.contains("noon") { return (12, 0) }
        guard let r = w.range(of: #"\b(at )?\d{1,2}(:\d{2})? ?([ap]\.?m\b\.?)|\bat \d{1,2}(:\d{2})?\b|\b\d{1,2}:\d{2}\b"#, options: .regularExpression) else { return nil }
        let t = String(w[r]), nums = t.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard var h = nums.first, h < 24 else { return nil }
        let m = nums.count > 1 ? nums[1] : 0, tail = t.replacingOccurrences(of: "at ", with: "").filter(\.isLetter)
        guard m < 60 else { return nil }
        if tail == "pm", h < 12 { h += 12 }
        if tail == "am", h == 12 { h = 0 }
        // "At 2" is the afternoon.
        if tail.isEmpty, (1...6).contains(h) { h += 12 }
        return (h, m)
    }

    /// Where the form starts: the user's own day and time when they gave one, else what's open.
    static func start(_ p: CalendarPut, busy: [DateInterval], now: Date, calendar: Calendar = .current) -> Date {
        let day = p.when.flatMap { ActionDue.date(from: $0, meetingDate: now, calendar: calendar) }
        if let w = p.when, let t = clock(w), let d = day ?? first(p.minutes, busy: [], now: now, calendar: calendar),
           let at = calendar.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: d) {
            // "At 2", said at 3, with no day: tomorrow's.
            return at > now || day != nil ? at : calendar.date(byAdding: .day, value: 1, to: at) ?? at
        }
        if let day, let open = first(p.minutes, busy: busy, now: now, day: day, calendar: calendar) { return open }
        return first(p.minutes, busy: busy, now: now, calendar: calendar) ?? now.addingTimeInterval(86_400)
    }
}

/// The event as a file: for the Mac's calendar app, and for Outlook by email (0.44).
enum EventFile {
    static func text(_ p: CalendarPut, start: Date, now: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        func safe(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;").replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "\\n")
        }
        var l = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Meeting//EN", "METHOD:PUBLISH", "BEGIN:VEVENT", "UID:\(p.id.uuidString)", "DTSTAMP:\(f.string(from: now))", "DTSTART:\(f.string(from: start))",
                 "DTEND:\(f.string(from: start.addingTimeInterval(Double(p.minutes) * 60)))", "SUMMARY:\(safe(p.title))"]
        if !p.notes.isEmpty { l.append("DESCRIPTION:\(safe(p.notes))") }
        if let w = p.everyWeeks { l.append("RRULE:FREQ=WEEKLY;INTERVAL=\(w)") }
        l += ["END:VEVENT", "END:VCALENDAR"]
        return l.map(folded).joined(separator: "\r\n") + "\r\n"
    }

    /// Lines over 75 bytes go on to the next one after a space, as the format asks. A letter is never cut in half.
    static func folded(_ line: String) -> String {
        var out = "", n = 0
        for ch in line {
            let size = String(ch).utf8.count
            if n + size > 74 { out += "\r\n "; n = 1 }
            out.append(ch)
            n += size
        }
        return out
    }

    /// A name any computer takes.
    static func name(_ title: String) -> String {
        let t = title.map { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" ? $0 : " " }
        let clean = String(t).split(separator: " ").joined(separator: " ")
        return (clean.isEmpty ? "Meeting" : String(clean.prefix(60))) + ".ics"
    }

    /// Said first in the email that carries the file.
    static func note(_ start: Date) -> String {
        "Open the attached file in Outlook. It starts \(start.formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute())); change the time if you need to, then add the people and send it.\n\n"
    }
}
