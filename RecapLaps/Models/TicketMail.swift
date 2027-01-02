import Foundation

/// The email for changes made by hand in Jira (0.83, drawing 112): only what to change, each in a box that holds nothing but the text to paste.
enum TicketMail {
    struct Step: Equatable { var what: String; var paste: String }

    static func steps(_ changes: [JiraChange]) -> [Step] {
        let order = ["Status", "Assignee", JiraBook.targetEnd, "Sprint", "Summary", "Description", "Acceptance Criteria", "Epic Link", "Parent Link", "Priority"]
        return changes.filter { $0.kind != .create }
            .sorted { (order.firstIndex(of: $0.field) ?? 99, $0.at) < (order.firstIndex(of: $1.field) ?? 99, $1.at) }
            .map { c in
                if c.kind == .link { return Step(what: "Add a link", paste: c.to) }
                let whole = ["Description", "Acceptance Criteria"].contains(c.field) && !c.from.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                return Step(what: c.field + (whole ? ", replace it all" : c.to.isEmpty ? ", clear it" : ""), paste: paste(c))
            }
    }

    /// As Jira takes it: criteria as a list, everything else as it is.
    static func paste(_ c: JiraChange) -> String {
        c.field == "Acceptance Criteria" ? JiraItem.lines(c.to).map { "* " + $0 }.joined(separator: "\n") : c.to
    }

    static func count(_ n: Int) -> String { n == 1 ? "1 change to make" : "\(n) changes to make" }
    static func subject(_ key: String, _ changes: [JiraChange]) -> String { "\(key): \(count(steps(changes).count))" }

    /// One ticket, or every one on the list. `title`: a ticket's summary, said when there's more than one.
    static func plain(_ changes: [JiraChange], title: (String) -> String?) -> String {
        groups(changes).map { k, cs, many in
            (many ? [k + (title(k).map { ", \($0)" } ?? "")] : []) + steps(cs).enumerated().map { "\($0.offset + 1). \($0.element.what)" + ($0.element.paste.isEmpty ? "" : "\n\n\($0.element.paste)") + "\n" }
        }
        .map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
    }

    static func html(_ changes: [JiraChange], title: (String) -> String?) -> String {
        let all = groups(changes), n = all.reduce(0) { $0 + steps($1.1).count }
        var out = "<div style=\"font-family:-apple-system,Segoe UI,Arial,sans-serif;font-size:15px;color:#141517\"><p>\(count(n)) in Jira.</p>"
        for (k, cs, many) in all {
            if many { out += "<p style=\"margin:26px 0 6px;font-size:17px\"><b>\(safe(k))</b>\(title(k).map { ", " + safe($0) } ?? "")</p>" }
            for (i, s) in steps(cs).enumerated() {
                out += "<p style=\"margin:16px 0 6px\"><b>\(i + 1). \(safe(s.what))</b></p>"
                guard !s.paste.isEmpty else { continue }
                // A table, since Outlook draws a border and a ground round nothing else.
                out += "<table cellpadding=\"10\" cellspacing=\"0\" width=\"100%\" style=\"border-collapse:collapse\"><tr><td bgcolor=\"#F0F1F3\" style=\"border:1px solid #C9CCD2;font-family:Consolas,Menlo,monospace;font-size:14px;line-height:1.45\">"
                    + safe(s.paste).replacingOccurrences(of: "\n", with: "<br>") + "</td></tr></table>"
            }
        }
        return out + "</div>"
    }

    private static func groups(_ changes: [JiraChange]) -> [(String, [JiraChange], Bool)] {
        let by = Dictionary(grouping: changes.filter { $0.kind != .create }, by: \.key)
        return by.keys.sorted { ($0.count, $0) < ($1.count, $1) }.map { ($0, by[$0] ?? [], by.count > 1) }
    }
    private static func safe(_ t: String) -> String {
        t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\r\n", with: "\n")
    }
}
