import Foundation

/// What kind of thing something is (0.83, drawings 106 and 107, approved by the product owner 2027-01-01). Worked out from what the app already keeps; nothing is saved.
enum ThingKind: String, CaseIterable {
    case action, ticket, date, risk, question, decision, meeting, note, mail, file, photo, report, project, person, team

    /// Said under the name, and by VoiceOver.
    var word: String {
        switch self {
        case .action: return "Action"
        case .ticket: return "Jira ticket"
        case .date: return "Date"
        case .risk: return "Risk"
        case .question: return "Question"
        case .decision: return "Decision"
        case .meeting: return "Meeting"
        case .note: return "Note"
        case .mail: return "Email"
        case .file: return "File"
        case .photo: return "Photo"
        case .report: return "Report"
        case .project: return "Project"
        case .person: return "Person"
        case .team: return "Team"
        }
    }

    init(_ k: Given.Kind) { switch k { case .email: self = .mail; case .photo: self = .photo; case .file: self = .file; case .words: self = .note } }

    /// Something needed from someone is a question.
    init(_ k: ProjectStatus.Kind) {
        switch k {
        case .milestone: self = .date
        case .risk: self = .risk
        case .decision: self = .decision
        case .ask: self = .question
        }
    }

    /// The icon, as lines in a 24 point square. Each has its own shape: never told apart by color.
    var lines: String {
        switch self {
        case .action: return "M 3.5 12 C 3.5 9.77 4.42 7.56 5.99 5.99 C 7.56 4.42 9.77 3.5 12 3.5 C 14.23 3.5 16.44 4.42 18.01 5.99 C 19.58 7.56 20.5 9.77 20.5 12 C 20.5 14.23 19.58 16.44 18.01 18.01 C 16.44 19.58 14.23 20.5 12 20.5 C 9.77 20.5 7.56 19.58 5.99 18.01 C 4.42 16.44 3.5 14.23 3.5 12 M 8 12.3 L 10.8 15.1 L 16 9.6"
        case .ticket: return "M 3.5 7 L 20.5 7 L 20.5 10.2 C 20.13 10.33 19.79 10.57 19.56 10.89 C 19.33 11.21 19.21 11.61 19.21 12 C 19.21 12.39 19.33 12.79 19.56 13.11 C 19.79 13.43 20.13 13.67 20.5 13.8 L 20.5 17 L 3.5 17 L 3.5 13.8 C 3.87 13.67 4.21 13.43 4.44 13.11 C 4.67 12.79 4.79 12.39 4.79 12 C 4.79 11.61 4.67 11.21 4.44 10.89 C 4.21 10.57 3.87 10.33 3.5 10.2 L 3.5 7 M 14.5 7.5 L 14.5 9.1 M 14.5 11.2 L 14.5 12.8 M 14.5 14.9 L 14.5 16.5"
        case .date: return "M 6 21 L 6 4 M 6 5 L 17 5 L 14.5 9 L 17 13 L 6 13"
        case .risk: return "M 12 4 L 21 20 L 3 20 L 12 4 M 12 10 L 12 14.5 M 12 17.3 L 12 17.5"
        case .question: return "M 3.5 12 C 3.5 9.77 4.42 7.56 5.99 5.99 C 7.56 4.42 9.77 3.5 12 3.5 C 14.23 3.5 16.44 4.42 18.01 5.99 C 19.58 7.56 20.5 9.77 20.5 12 C 20.5 14.23 19.58 16.44 18.01 18.01 C 16.44 19.58 14.23 20.5 12 20.5 C 9.77 20.5 7.56 19.58 5.99 18.01 C 4.42 16.44 3.5 14.23 3.5 12 M 9.7 9.6 C 9.73 8.74 10.25 7.92 11.02 7.53 C 11.79 7.15 12.77 7.22 13.47 7.71 C 14.18 8.2 14.58 9.09 14.48 9.94 C 14.39 10.8 13.8 11.58 13 11.9 C 12.3 12.2 12 12.7 12 13.4 M 12 16.3 L 12 16.5"
        case .decision: return "M 12 3 L 21 12 L 12 21 L 3 12 L 12 3 M 8.6 12.2 L 11.1 14.6 L 15.4 10"
        case .meeting: return "M 4 10 L 4 14 M 8 6.5 L 8 17.5 M 12 4 L 12 20 M 16 7.5 L 16 16.5 M 20 10.5 L 20 13.5"
        case .note: return "M 5 4 L 19 4 L 19 15 L 14 20 L 5 20 L 5 4 M 14 20 L 14 15 L 19 15 M 8.5 8.5 L 15.5 8.5 M 8.5 12 L 12.5 12"
        case .mail: return "M 3.5 6 L 20.5 6 L 20.5 18.5 L 3.5 18.5 L 3.5 6 M 4 6.8 L 12 12.8 L 20 6.8"
        case .file: return "M 7 3 L 14 3 L 19 8 L 19 21 L 7 21 L 7 3 M 14 3 L 14 8 L 19 8"
        case .photo: return "M 3.5 5 L 20.5 5 L 20.5 19 L 3.5 19 L 3.5 5 M 4 17 L 9 12.5 L 13 16 L 16 13.5 L 20 17 M 8 8.3 L 8 9.3"
        case .report: return "M 6 3.5 L 14.5 3.5 L 19 8 L 19 20.5 L 6 20.5 L 6 3.5 M 9.5 17 L 9.5 14 M 12.5 17 L 12.5 11.5 M 15.5 17 L 15.5 15"
        case .project: return "M 5.5 4 L 9.5 4 C 9.89 4 10.28 4.16 10.56 4.44 C 10.84 4.72 11 5.11 11 5.5 L 11 9.5 C 11 9.89 10.84 10.28 10.56 10.56 C 10.28 10.84 9.89 11 9.5 11 L 5.5 11 C 5.11 11 4.72 10.84 4.44 10.56 C 4.16 10.28 4 9.89 4 9.5 L 4 5.5 C 4 5.11 4.16 4.72 4.44 4.44 C 4.72 4.16 5.11 4 5.5 4 M 14.5 4 L 18.5 4 C 18.89 4 19.28 4.16 19.56 4.44 C 19.84 4.72 20 5.11 20 5.5 L 20 9.5 C 20 9.89 19.84 10.28 19.56 10.56 C 19.28 10.84 18.89 11 18.5 11 L 14.5 11 C 14.11 11 13.72 10.84 13.44 10.56 C 13.16 10.28 13 9.89 13 9.5 L 13 5.5 C 13 5.11 13.16 4.72 13.44 4.44 C 13.72 4.16 14.11 4 14.5 4 M 5.5 13 L 9.5 13 C 9.89 13 10.28 13.16 10.56 13.44 C 10.84 13.72 11 14.11 11 14.5 L 11 18.5 C 11 18.89 10.84 19.28 10.56 19.56 C 10.28 19.84 9.89 20 9.5 20 L 5.5 20 C 5.11 20 4.72 19.84 4.44 19.56 C 4.16 19.28 4 18.89 4 18.5 L 4 14.5 C 4 14.11 4.16 13.72 4.44 13.44 C 4.72 13.16 5.11 13 5.5 13 M 14.5 13 L 18.5 13 C 18.89 13 19.28 13.16 19.56 13.44 C 19.84 13.72 20 14.11 20 14.5 L 20 18.5 C 20 18.89 19.84 19.28 19.56 19.56 C 19.28 19.84 18.89 20 18.5 20 L 14.5 20 C 14.11 20 13.72 19.84 13.44 19.56 C 13.16 19.28 13 18.89 13 18.5 L 13 14.5 C 13 14.11 13.16 13.72 13.44 13.44 C 13.72 13.16 14.11 13 14.5 13"
        case .person: return "M 8 8 C 8 6.95 8.43 5.91 9.17 5.17 C 9.91 4.43 10.95 4 12 4 C 13.05 4 14.09 4.43 14.83 5.17 C 15.57 5.91 16 6.95 16 8 C 16 9.05 15.57 10.09 14.83 10.83 C 14.09 11.57 13.05 12 12 12 C 10.95 12 9.91 11.57 9.17 10.83 C 8.43 10.09 8 9.05 8 8 M 4.5 20.5 C 5.1 16.5 8.1 14.2 12 14.2 C 15.9 14.2 18.9 16.5 19.5 20.5"
        case .team: return "M 5.7 8.5 C 5.7 7.64 6.06 6.78 6.67 6.17 C 7.28 5.56 8.14 5.2 9 5.2 C 9.86 5.2 10.72 5.56 11.33 6.17 C 11.94 6.78 12.3 7.64 12.3 8.5 C 12.3 9.36 11.94 10.22 11.33 10.83 C 10.72 11.44 9.86 11.8 9 11.8 C 8.14 11.8 7.28 11.44 6.67 10.83 C 6.06 10.22 5.7 9.36 5.7 8.5 M 14.3 9.5 C 14.3 8.85 14.57 8.2 15.03 7.73 C 15.5 7.27 16.15 7 16.8 7 C 17.45 7 18.1 7.27 18.57 7.73 C 19.03 8.2 19.3 8.85 19.3 9.5 C 19.3 10.15 19.03 10.8 18.57 11.27 C 18.1 11.73 17.45 12 16.8 12 C 16.15 12 15.5 11.73 15.03 11.27 C 14.57 10.8 14.3 10.15 14.3 9.5 M 3 19.5 C 3.5 16.1 5.8 14.2 9 14.2 C 12.2 14.2 14.5 16.1 15 19.5 M 16.5 14.3 C 19.1 14.3 20.7 15.7 21.1 18.3"
        }
    }
}

/// The top of a page: its name, what kind of thing it is, and the project it's in.
struct PageTop: Equatable {
    var kind: ThingKind
    var name: String
    var project = ""
    /// False where the page has its own picture or title on top already: only the small one shows, once that has gone up.
    var big = true

    /// A ticket: its own type's mark, and "in Orion" under it, since the name says the type (drawing 110).
    var symbol: String? = nil
    var under: String? = nil
    /// Whose photo it is: their full name.
    var person: String? = nil

    /// "Action in Orion".
    var words: String { if let under { return under }; return project.isEmpty || kind == .project ? kind.word : "\(kind.word) in \(project)" }
}
