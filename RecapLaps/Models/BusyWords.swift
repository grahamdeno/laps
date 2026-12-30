import Foundation

/// What Jonas says he's doing while Today refreshes (0.54, drawing 43). When it's known, it's said exactly: "Comparing notes from Orion sync". Each line stands for
/// something this refresh really reads; nothing is named that it doesn't. The playful words are only for what's left of a wait.
enum RefreshWords {
    static func gathering(synced: Bool, summary: String?) -> String {
        if let t = summary { return "Writing the summary of \(t)" }
        return synced ? "Getting what\u{2019}s new from your other devices" : "Reading your meetings"
    }
    static let calendar = "Checking your calendar"
    static let nothingNew = "Looking for anything you haven\u{2019}t seen"

    /// What the working through reads, in the order it's told to work: the meetings, Jira, the questions, who owes what, the dates, then the page itself.
    /// `jiraIsNew`: an export came in since the last time.
    static func thinking(_ f: DayFacts, meetings: [String], jiraIsNew: Bool, hour: Int) -> [String] {
        func count(_ kind: String) -> Int { f.refs.values.filter { $0.kind == kind }.count }
        var out: [String] = []
        if meetings.count == 1 { out.append("Comparing notes from \(meetings[0])") } else if meetings.count > 1 { out.append("Comparing notes from \(meetings.count) meetings") }
        let tickets = count("ticket")
        if tickets > 0 { out.append(jiraIsNew ? "Reviewing Jira tickets for changes" : tickets == 1 ? "Checking 1 Jira ticket" : "Checking \(tickets) Jira tickets") }
        if count("question") > 0 { out.append("Compiling answers to your open questions") }
        if count("action") > 0 { out.append("Checking who owes what") }
        if count("date") > 0 { out.append("Checking your dates against the plan") }
        out.append(hour < 12 ? "Writing your morning brief" : hour >= 16 ? "Writing your evening brief" : "Working out what needs you")
        return out
    }

    static func result(_ new: Int) -> String { new == 0 ? "You\u{2019}re caught up" : new == 1 ? "1 new thing" : "\(new) new things" }
}

/// The playful ones. None comes back until the rest have had a turn. Words that say he's lost, stalling or making a mess of it are left out: it's the user's work.
struct BusyWords {
    static let all = [
        "Gathering", "Mustering", "Herding", "Burrowing", "Channeling", "Gallivanting", "Galloping", "Meandering", "Moseying", "Perusing", "Spelunking", "Cascading", "Flowing", "Whirring", "Newspapering", "Choreographing",
        "Coalescing", "Combobulating", "Recombobulating", "Computing", "Considering", "Crunching", "Deciphering", "Hashing", "Inferring", "Puzzling", "Reticulating", "Synthesizing", "Crystallizing", "Accomplishing",
        "Architecting", "Baking", "Beaming", "Beboppin\u{2019}", "Boogieing", "Booping", "Bootstrapping", "Brewing", "Caramelizing", "Catapulting", "Cerebrating", "Churning", "Cogitating", "Composing", "Concocting",
        "Contemplating", "Cooking", "Crafting", "Cultivating", "Doodling", "Drizzling", "Elucidating", "Embellishing", "Envisioning", "Fermenting", "Fiddle-faddling", "Finagling", "Flamb\u{E9}ing", "Flibbertigibbeting",
        "Fluttering", "Forging", "Frolicking", "Frosting", "Garnishing", "Hatching", "Ideating", "Imagining", "Improvising", "Incubating", "Julienning", "Kneading", "Leavening", "Levitating", "Marinating", "Metamorphosing",
        "Moonwalking", "Mulling", "Nesting", "Noodling", "Philosophizing", "Photosynthesizing", "Puttering", "Razzle-dazzling", "Razzmatazzing", "Roosting", "Spinning", "Sprouting", "Tempering", "Thinking", "Transfiguring",
        "Transmogrifying", "Transmuting", "Undulating", "Whatchamacalliting", "Whirlpooling", "Whisking", "Wibbling"
    ]
    private var left: [String] = []

    mutating func next() -> String {
        if left.isEmpty { left = Self.all.shuffled() }
        return left.removeLast()
    }
}
