import SwiftUI


/// A brief in the thread: a lap's, or a re-brief over several laps. The lap's phrases fold underneath.
struct BriefCard: View {
    let title: String
    let subtitle: String?
    let brief: String?
    var data: BriefData? = nil
    let error: String?
    var pieces: [String] = []
    var notes: [String] = []
    var speakers: [String] = []
    let isWorking: Bool
    var retry: (() -> Void)?
    /// People the user can tag as speaking in this lap.
    var people: [Person] = []
    var onTag: (([String]) -> Void)?
    /// Great or off, under a finished brief (0.18).
    var thumbs: ThumbBar? = nil

    @State private var showHeard = false
    @AppStorage("briefMode") private var modeRaw = BriefMode.understand.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).sectionLabel()
                if !speakers.isEmpty {
                    Text(speakers.joined(separator: ", "))
                        .font(Theme.caption.weight(.semibold))
                        .foregroundStyle(Theme.inkSecondary)
                }
                Spacer()
                if let subtitle {
                    Text(subtitle).sectionLabel()
                }
            }
            .accessibilityElement(children: .combine)

            if let data {
                BriefView(data: data, mode: BriefMode(rawValue: modeRaw) ?? .understand)
            } else if let brief {
                Text(Self.markdown(brief))
                    .font(Theme.body)
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
            } else if isWorking {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.accentText)
                    Text("Writing the brief…").foregroundStyle(Theme.inkSecondary)
                }
            } else if let error {
                VStack(alignment: .leading, spacing: 8) {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.warning)
                    if let retry {
                        Button("Try again", action: retry)
                            .buttonStyle(.bordered)
                            .tint(Theme.accentText)
                            .frame(minHeight: 44)
                    }
                }
            }

            if let thumbs, brief != nil || data != nil { thumbs }

            if !pieces.isEmpty || !notes.isEmpty {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { showHeard.toggle() }
                } label: {
                    Label(showHeard ? "Hide what was said" : heardLabel,
                          systemImage: showHeard ? "chevron.up" : "chevron.down")
                        .font(Theme.caption.weight(.medium))
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                if showHeard {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(pieces.enumerated()), id: \.offset) { _, p in Bubble(text: p) }
                        ForEach(Array(notes.enumerated()), id: \.offset) { _, n in Bubble(text: n, mine: true) }
                    }
                }
            }
        }
        .glassCard()
        .contextMenu {
            if let onTag, !people.isEmpty {
                Section("Who was talking?") {
                    ForEach(people) { p in
                        Button {
                            var set = speakers
                            if let i = set.firstIndex(of: p.name) { set.remove(at: i) } else { set.append(p.name) }
                            onTag(set)
                        } label: {
                            Label(p.name, systemImage: speakers.contains(p.name) ? "checkmark" : "person")
                        }
                    }
                }
            }
            if let brief {
                Button { Platform.pasteboardString = brief } label: { Label("Copy brief", systemImage: "doc.on.doc") }
            }
        }
        .accessibilityAction(named: "Show what was said") { showHeard.toggle() }
    }

    private var heardLabel: String {
        let n = pieces.count
        var s = n == 1 ? "1 line heard" : "\(n) lines heard"
        if !notes.isEmpty { s += notes.count == 1 ? ", 1 note" : ", \(notes.count) notes" }
        return s
    }

    static func markdown(_ s: String) -> AttributedString {
        var out = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
        // Bold and italics only: words heard in a meeting never become something to tap.
        out.link = nil
        return out
    }
}

extension Lap {
    /// Phrases for the thread; laps from before 0.1.3 have one piece.
    var threadPieces: [String] { pieces ?? (transcript.isEmpty ? [] : [transcript]) }
}
