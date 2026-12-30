import Foundation

/// What Jonas says he's doing while Today refreshes (0.54, drawing 43): one word for each step, a new one every few seconds, none twice until the rest have had a turn.
struct BusyWords {
    enum Step: Int, CaseIterable { case gather, check, think }

    /// Words that say he's lost, stalling or making a mess of it are left out: it's the user's work.
    static let all: [Step: [String]] = [
        .gather: ["Gathering", "Mustering", "Herding", "Burrowing", "Channeling", "Gallivanting", "Galloping", "Meandering", "Moseying", "Perusing", "Spelunking", "Cascading", "Flowing", "Whirring", "Newspapering"],
        .check: ["Connecting the dots", "Choreographing", "Coalescing", "Combobulating", "Recombobulating", "Computing", "Considering", "Crunching", "Deciphering", "Hashing", "Inferring", "Puzzling", "Reticulating", "Synthesizing", "Crystallizing"],
        .think: ["Accomplishing", "Architecting", "Baking", "Beaming", "Beboppin\u{2019}", "Boogieing", "Booping", "Bootstrapping", "Brewing", "Caramelizing", "Catapulting", "Cerebrating", "Churning", "Cogitating", "Composing", "Concocting",
                 "Contemplating", "Cooking", "Crafting", "Cultivating", "Doodling", "Drizzling", "Elucidating", "Embellishing", "Envisioning", "Fermenting", "Fiddle-faddling", "Finagling", "Flamb\u{E9}ing", "Flibbertigibbeting", "Fluttering", "Forging",
                 "Frolicking", "Frosting", "Garnishing", "Hatching", "Ideating", "Imagining", "Improvising", "Incubating", "Julienning", "Kneading", "Leavening", "Levitating", "Marinating", "Metamorphosing", "Moonwalking", "Mulling",
                 "Nesting", "Noodling", "Philosophizing", "Photosynthesizing", "Puttering", "Razzle-dazzling", "Razzmatazzing", "Roosting", "Spinning", "Sprouting", "Tempering", "Thinking", "Transfiguring", "Transmogrifying", "Transmuting",
                 "Undulating", "Whatchamacalliting", "Whirlpooling", "Whisking", "Wibbling"]
    ]

    private var left: [Step: [String]] = [:]

    mutating func next(_ s: Step) -> String {
        if (left[s] ?? []).isEmpty { left[s] = Self.all[s]?.shuffled() }
        return left[s]?.popLast() ?? "Thinking"
    }

    /// What it came to, in a few words.
    static func result(_ new: Int) -> String { new == 0 ? "You\u{2019}re caught up" : new == 1 ? "1 new thing" : "\(new) new things" }
}
