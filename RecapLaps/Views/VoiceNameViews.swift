import SwiftUI
import UniformTypeIdentifiers

// Who is talking, on screen (0.14, approved 2026-12-25): during a meeting, afterwards, and in Settings; and adding a transcript from Teams.

/// A voice's circle: initials, or a dashed question mark until it has a name.
struct VoiceFace: View {
    let label: String
    @ScaledMetric(relativeTo: .callout) private var size: CGFloat = 32

    var body: some View {
        let named = VoiceLabel.isNamed(label)
        Text(named ? label.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased() : "?")
            .font(Theme.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(named ? Theme.onAccent : Theme.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(named ? Theme.accent : Color.clear))
            .photo(of: named ? label : nil, side: size)
            .overlay(Circle().strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1.5, dash: named ? [] : [4, 3])))
            .accessibilityHidden(true)
    }

    /// "Priya", or "Priya S." when that's all there is.
    static func short(_ l: String) -> String { l == VoiceLabel.you ? "You" : VoiceGuess.first(l) }
    /// On a button that answers "Who is this?": "Me (Alex)", among the other names (0.74, his words 2026-12-31). Everywhere else Jonas says "You".
    static func answer(_ l: String, short: Bool = false, me: String = AppSettings.userName) -> String {
        guard l == VoiceLabel.you else { return short ? VoiceGuess.first(l) : l }
        let n = VoiceGuess.first(me)
        return n.isEmpty ? "Me" : "Me (\(n))"
    }
    static func words(_ l: String) -> String { VoiceLabel.isNamed(l) ? GoesBy.shown(l) : "New voice (\(l))" }
}

/// Who said a line, on the line itself (0.78): tap to say it's you or someone else. The name goes on everything that voice said, with Undo.
struct VoiceWho: View {
    let label: String
    let meeting: Meeting
    let choose: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var typing = false
    @State private var typed = ""

    var body: some View {
        Menu {
            let named = (meeting.voices ?? []).map(\.label).filter { VoiceLabel.isNamed($0) && $0 != label }
            Section("Who is this? It goes on everything this voice said") {
                if label != VoiceLabel.you { Button(VoiceFace.answer(VoiceLabel.you), systemImage: "person.crop.circle") { choose(VoiceLabel.you) } }
                ForEach(store.voiceChoices(meeting, for: label).filter { $0 != VoiceLabel.you && !named.contains($0) }.prefix(8), id: \.self) { n in Button(VoiceFace.answer(n)) { choose(n) } }
            }
            // One person can be heard as two voices.
            let others = named.filter { $0 != VoiceLabel.you }
            if !others.isEmpty { Section("Already in this meeting") { ForEach(others, id: \.self) { n in Button(n) { choose(n) } } } }
            Button("Someone else\u{2026}", systemImage: "person.badge.plus") { typed = ""; typing = true }
        } label: {
            HStack(spacing: 5) {
                Text(VoiceFace.words(label)).font(Theme.caption.weight(.bold))
                Image(systemName: "chevron.down").font(Theme.caption2.weight(.bold))
            }
            .foregroundStyle(Theme.link).frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .menuOrder(.fixed).buttonStyle(.plain)
        .accessibilityLabel("\(VoiceFace.words(label)). Change who this is")
        .alert("Whose voice is it?", isPresented: $typing) {
            TextField("Name", text: $typed)
            Button("Save") { if !typed.trimmingCharacters(in: .whitespaces).isEmpty { choose(typed) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// Names to choose for a voice, and one to type.
struct VoiceChoices: View {
    let names: [String]
    /// Why each could be it (0.60). Those with a reason are rows of their own.
    var reasons: [String: String] = [:]
    var later: (() -> Void)?
    var laterTitle = "Later"
    let choose: (String) -> Void
    @State private var typing = false
    @State private var typed = ""

    var body: some View {
        let told = names.filter { reasons[$0] != nil }.prefix(3)
        VStack(alignment: .leading, spacing: 8) {
        ForEach(told, id: \.self) { n in
            Button { choose(n) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(VoiceFace.answer(n)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(reasons[n] ?? "").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14).padding(.vertical, 9).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                // The box as tall as its words, however many lines: fixed inside it, the words ran over its edges (0.73).
                .fixedSize(horizontal: false, vertical: true)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        }
        FlowButtons {
            ForEach(names.filter { n in !told.contains(n) }.prefix(told.isEmpty ? 6 : 3), id: \.self) { n in Button(VoiceFace.answer(n)) { choose(n) }.buttonStyle(SmallButtonStyle(primary: false)) }
            Button("Someone else") { typed = ""; typing = true }.buttonStyle(SmallButtonStyle(primary: false))
            if let later { Button(laterTitle, action: later).buttonStyle(SmallButtonStyle(primary: false)) }
        }
        }
        .alert("Whose voice is it?", isPresented: $typing) {
            TextField("Name", text: $typed)
            Button("Save") { choose(typed) }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// On the live screen: the last things said and by whom, and "Who is this?" for a new voice. Nothing here stops the recording.
struct TalkingPanel: View {
    @ObservedObject var session: MeetingSession
    @ObservedObject var transcriber: LiveTranscriber
    var wide = false

    var body: some View {
        let lines = session.talking
        let new = session.unnamedVoice
        VStack(alignment: .leading, spacing: 10) {
            if wide, !lines.isEmpty {
                Text("WHO IS TALKING").sectionLabel()
                ForEach(Array(lines.enumerated()), id: \.element.index) { i, l in line(l, last: i == lines.count - 1) }
            } else if !wide, new == nil, let l = lines.last(where: { !$0.who.isEmpty }) {
                line(l, last: true).lineLimit(1)
            }
            if let g = session.guess, g.label == new?.label || new == nil {
                GuessCard(guess: g, session: session)
            } else if let new {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Who is this?").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let why = session.reason(for: new.label) {
                        Text(why).font(Theme.caption).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    } else if let l = lines.last(where: { $0.who == new.label }) {
                        Text("\u{201C}\(LiveMeetingView.tail(l.text, words: 14))\u{201D}").font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(2)
                    }
                    VoiceChoices(names: Array(session.choices(for: new.label).prefix(wide ? 6 : 3)), later: { session.askAboutVoiceLater(new.label) }) { session.nameVoice(new.label, $0) }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            }
        }
        .padding(wide ? 14 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { if wide { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface) } }
    }

    private func line(_ l: VoiceLabel.Run, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VoiceFace(label: l.who.isEmpty ? "Voice 0" : l.who)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.who.isEmpty ? "Not sure who" : VoiceFace.words(l.who)).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.accentText)
                Text(LiveMeetingView.tail(l.text, words: 24)).font(Theme.callout).foregroundStyle(last ? Theme.ink : Theme.inkSecondary).lineLimit(wide ? 3 : 1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Is this Priya?" and why. Yes names everything the voice said; No offers the others.
struct GuessCard: View {
    let guess: VoiceGuess
    @ObservedObject var session: MeetingSession

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VoiceAskHead(title: guess.question, detail: guess.why())
            FlowButtons {
                if let other = guess.other {
                    Button(VoiceFace.short(guess.name)) { session.sayYes(guess, guess.name) }.buttonStyle(SmallButtonStyle(primary: false))
                    Button(VoiceFace.short(other)) { session.sayYes(guess, other) }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("Neither") { session.sayNo(guess) }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("Later") { session.askAboutVoiceLater(guess.label) }.buttonStyle(SmallButtonStyle(primary: false))
                } else {
                    Button("Yes") { session.sayYes(guess, guess.name) }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityLabel("Yes, it\u{2019}s \(VoiceGuess.first(guess.name))")
                    Button("No") { session.sayNo(guess) }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
    }
}

private struct VoiceAskHead: View {
    let title: String, detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VoiceFace(label: VoiceLabel.unnamed(0))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if !detail.isEmpty { Text(detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// On the live screen (0.58, drawing 54): a good guess about a new voice, for 20 seconds; then it waits in the menu and on the meeting's page. A voice with no clue never shows here.
struct VoiceAsk: View {
    @ObservedObject var session: MeetingSession
    /// Asked here already, so it doesn't come back for the same reason.
    @State private var had: Set<String> = []
    @State private var showing: VoiceGuess?
    /// After No: the others, for this voice.
    @State private var others: String?
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken

    private func id(_ g: VoiceGuess) -> String { g.label + "|" + g.name + "|" + (g.other ?? "") }

    var body: some View {
        VStack(spacing: 10) {
            if let n = session.named { UndoNotice(text: n.text, undo: n.undo) }
            else if let label = others { card { choose(label) } }
            else if let g = showing, session.guess == g { card { GuessCard(guess: g, session: session) } }
        }
        .animation(still ? nil : .easeOut(duration: 0.2), value: showing)
        .animation(still ? nil : .easeOut(duration: 0.2), value: others)
        .onAppear { look(session.guess) }
        .onChange(of: session.guess) { was, now in
            // No, just now: offer the others for the same voice.
            if let was, was == showing, now?.label != was.label, session.named == nil, !session.askLater.contains(was.label),
               (session.meeting.voices ?? []).contains(where: { $0.label == was.label }), VoiceNo.names(session.meeting.id, was.label).contains(was.name) { others = was.label; showing = nil; return }
            look(now)
        }
        .onChange(of: session.meeting.voices?.map(\.label)) { _, now in if let o = others, now?.contains(o) != true { others = nil } }
        .task(id: showing) {
            // Nobody is hurried who has it read out.
            guard showing != nil, !spoken, !Demo.isOn else { return }
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            if !Task.isCancelled { showing = nil }
        }
    }

    private func look(_ g: VoiceGuess?) {
        guard let g else { showing = nil; return }
        if Demo.screen == "p-guess-no", Demo.isOn { others = g.label; return }
        guard !had.contains(id(g)) else { return }
        had.insert(id(g))
        showing = g
        Platform.announce(g.question)
    }

    private func choose(_ label: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VoiceAskHead(title: "Who is this?", detail: session.reason(for: label) ?? session.lastSaid(by: label).map { "\u{201C}\($0)\u{201D}" } ?? "")
            VoiceChoices(names: Array(session.choices(for: label).prefix(3)), later: { session.askAboutVoiceLater(label); others = nil }) { n in
                others = nil
                session.sayYes(VoiceGuess(label: label, name: n, clues: []), n)
            }
        }
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c().padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.pink, lineWidth: 1.5))
            .transition(.opacity)
    }
}

/// A row that opens the naming page, on a meeting that has voices (or could have a Teams transcript).
struct VoicesRow: View {
    let meeting: Meeting
    @State private var showing = Demo.isOn && Demo.screen == "p-voices"
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        let voices = meeting.voices ?? []
        let new = voices.filter { !$0.isNamed }.count
        if !voices.isEmpty {
            Button { showing = true } label: {
                PlaceRow(title: "Who was talking", detail: new == 0 ? NextStep.list(voices.prefix(4).map(\.label)) : new == 1 ? "1 voice has no name yet" : "\(new) voices have no name yet",
                         symbol: "person.wave.2", count: new == 0 ? nil : new)
            }
            .buttonStyle(.plain)
            #if os(iOS)
            // iPad: the names and the words side by side need the whole screen (0.60).
            .sheet(isPresented: Binding(get: { showing && sizeClass != .regular }, set: { showing = $0 })) { VoiceNamesView(meetingID: meeting.id).sheetStyle() }
            .fullScreenCover(isPresented: Binding(get: { showing && sizeClass == .regular }, set: { showing = $0 })) { VoiceNamesView(meetingID: meeting.id).sheetStyle() }
            #else
            .sheet(isPresented: $showing) { VoiceNamesView(meetingID: meeting.id).sheetStyle() }
            #endif
        }
    }
}

/// Who was talking in a finished meeting: a name for each voice, what each said, and whether to know them next time.
struct VoiceNamesView: View {
    let meetingID: UUID
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var known = KnownVoices.shared
    @Environment(\.dismiss) private var dismiss
    @State private var changing: String?
    @State private var importing = false
    @State private var only: String?
    /// The guess whose words are beside the names (iPad and Mac). Nil: the first one; "" after it's closed.
    @State private var why: String?
    /// Said no to, just now.
    @State private var no = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var wide: Bool { sizeClass == .regular }
    #else
    private let wide = true
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                if let m = store.meeting(meetingID) {
                    let lines = m.voiceLines, guesses = found(m, lines)
                    VStack(alignment: .leading, spacing: 14) {
                        deskTitle("Who was talking?", count(m))
                        if wide {
                            let shown = why == "" ? nil : guesses.first { $0.label == why } ?? guesses.first
                            DeskColumns(rightWidth: 440) { who(m, guesses, shown: shown); next(m) } right: {
                                if let shown { proof(shown, lines) } else { words(m) }
                                teams
                            }
                        } else { who(m, guesses, shown: nil); next(m); teams; words(m) }
                    }
                    .padding(20)
                    .frame(maxWidth: 1080, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
            .screenBackground()
            .inlineTitle()
            #if os(iOS)
            // What's said doesn't run under Done.
            .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $importing) { TranscriptImportView(joining: meetingID).environmentObject(store).sheetStyle() }
        }
        #if os(macOS)
        .frame(minWidth: 900, minHeight: 620)
        #endif
    }

    private func count(_ m: Meeting) -> String {
        let all = (m.voices ?? []).count, new = (m.voices ?? []).filter { !$0.isNamed }.count
        return (all == 1 ? "1 voice." : "\(all) voices.") + (new == 0 ? " Names go on the transcript, actions and decisions." : new == 1 ? " 1 needs a name." : " \(new) need a name.")
    }

    /// Who each voice without a name probably is (0.58). `no` makes it look again.
    private func found(_ m: Meeting, _ lines: [VoiceLine]) -> [VoiceGuess] {
        _ = no
        return (m.voices ?? []).filter { !$0.isNamed }.compactMap {
            VoiceGuess.about($0.label, lines: lines, invited: MeetingFocus.invited(m.attendees ?? [], people: store.people), people: store.people.map(\.name), me: store.myFullName, voices: m.voices ?? [], not: VoiceNo.names(m.id, $0.label), past: store.voicePast(m))
        }
    }

    /// The ones that need a name first, a good guess before no guess; the known ones under them.
    @ViewBuilder private func who(_ m: Meeting, _ guesses: [VoiceGuess], shown: VoiceGuess?) -> some View {
        let new = (m.voices ?? []).filter { !$0.isNamed }, sorted = new.filter { v in guesses.contains { $0.label == v.label } } + new.filter { v in !guesses.contains { $0.label == v.label } }
        let named = (m.voices ?? []).filter(\.isNamed)
        if !sorted.isEmpty {
            DeskCard {
                ForEach(Array(sorted.enumerated()), id: \.element.id) { i, v in
                    if i > 0 { Divider().overlay(Theme.hairline) }
                    unnamed(v, m, guesses.first { $0.label == v.label }, shown: shown)
                }
            }
        }
        if !named.isEmpty {
            DeskCard {
                ForEach(Array(named.enumerated()), id: \.element.id) { i, v in
                    if i > 0 { Divider().overlay(Theme.hairline) }
                    known(v, m)
                }
            }
        }
    }

    private func unnamed(_ v: MeetingVoice, _ m: Meeting, _ g: VoiceGuess?, shown: VoiceGuess?) -> some View {
        UnnamedVoiceRow(voice: v, quote: m.quote(v.label), guess: g, names: choices(m, for: v.label), reasons: g == nil ? reasons(m, v.label) : [:],
                        why: whyRow(g, shown: shown),
                        refuse: { refuse($0) }) { name(v.label, $0) }
    }

    private func whyRow(_ g: VoiceGuess?, shown: VoiceGuess?) -> UnnamedVoiceRow.Why {
        guard let g, shown?.label != g.label else { return .hidden }
        return wide ? .beside { why = g.label } : .page(WhyVoice(meetingID: meetingID, guess: g))
    }

    private func reasons(_ m: Meeting, _ label: String) -> [String: String] { store.voiceRanked(m, label).0 }

    private func known(_ v: MeetingVoice, _ m: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                VoiceFace(label: v.label)
                VStack(alignment: .leading, spacing: 2) {
                    Text(v.label).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(length(v.seconds) + (v.known == true ? ". Knew the voice." : "")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                Spacer(minLength: 8)
                Button(changing == v.label ? "Cancel" : "Change") { changing = changing == v.label ? nil : v.label }
                    .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44)
                    .accessibilityLabel("Change \(v.label)")
            }
            if let q = quote(v.label, m) { Text("\u{201C}\(q)\u{201D}").font(Theme.caption).foregroundStyle(Theme.ink).lineLimit(3) }
            if changing == v.label { VoiceChoices(names: choices(m, for: v.label)) { name(v.label, $0); changing = nil } }
        }
        .padding(.vertical, 4)
    }

    private func name(_ label: String, _ to: String) { store.nameVoice(label, to, in: meetingID); why = nil; if only == label { only = to.trimmingCharacters(in: .whitespacesAndNewlines) } }
    private func refuse(_ g: VoiceGuess) { VoiceNo.add(g, meetingID); no += 1; why = nil }

    /// The words behind the guess, beside the names.
    private func proof(_ g: VoiceGuess, _ lines: [VoiceLine]) -> some View {
        DeskCard(title: g.other == nil ? "WHY I THINK IT\u{2019}S \(VoiceGuess.first(g.name).uppercased())" : "WHAT I HEARD",
                 trailing: AnyView(Button("Everything said") { why = "" }.font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).buttonStyle(.plain).frame(minHeight: 44))) {
            VoiceProof(guess: g, lines: lines)
        }
    }

    private var teams: some View {
        Button { importing = true } label: { PlaceRow(title: "Have the Teams transcript?", detail: "It has everyone's name already", symbol: "doc.text") }.buttonStyle(.plain)
    }

    /// For each named voice still in memory: know them next time.
    @ViewBuilder private func next(_ m: Meeting) -> some View {
        let able = (m.voices ?? []).filter { v in v.isNamed && VoiceMemory.shared.vector(v.label, in: meetingID) != nil }
        if AppSettings.knowVoices, !able.isEmpty {
            DeskCard(title: "KNOW THEM NEXT TIME") {
                ForEach(able) { v in
                    Toggle(isOn: Binding(get: { known.knows(v.label) }, set: { on in
                        if on, let x = VoiceMemory.shared.vector(v.label, in: meetingID) { known.learn(v.label, x) } else { known.forget(v.label) }
                    })) { Text(v.label == VoiceLabel.you ? "Your own voice" : v.label).font(Theme.callout).foregroundStyle(Theme.ink) }
                    .tint(Theme.switchOn).frame(minHeight: 44)
                }
                Text("Ask them first. It stays on your own devices, and you can turn it off here or in Settings, Meetings.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
        }
    }

    private func words(_ m: Meeting) -> some View {
        let runs = m.laps.flatMap { l in VoiceLabel.runs(l.threadPieces, l.said ?? []).map { (lap: l.id, run: $0) } }.filter { only == nil || $0.run.who == only }
        return DeskCard(title: "WHAT WAS SAID", trailing: AnyView(filter(m))) {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(runs.enumerated()), id: \.offset) { _, x in
                    HStack(alignment: .top, spacing: 10) {
                        VoiceFace(label: x.run.who.isEmpty ? "Voice 0" : x.run.who)
                        VStack(alignment: .leading, spacing: 1) {
                            if x.run.who.isEmpty { Text("Not sure who").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.accentText) } else { VoiceWho(label: x.run.who, meeting: m) { name(x.run.who, $0) } }
                            ReadingText(x.run.text)
                        }
                    }
                    .accessibilityElement(children: .contain)
                }
            }
        }
    }

    private func filter(_ m: Meeting) -> some View {
        Menu {
            Button("Everyone") { only = nil }
            ForEach(m.voices ?? []) { v in Button(VoiceFace.words(v.label)) { only = v.label } }
        } label: { Text(only.map(VoiceFace.words) ?? "Everyone").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44) }
    }

    private func choices(_ m: Meeting, for label: String) -> [String] { store.voiceChoices(m, for: label) }
    private func quote(_ label: String, _ m: Meeting) -> String? { m.quote(label) }
    private func length(_ s: Double) -> String { UnnamedVoiceRow.length(s) }
}

extension Meeting {
    /// The voice's longest line, short enough to read at a glance.
    @MainActor func quote(_ label: String) -> String? {
        var longest = ""
        for l in laps {
            for (piece, who) in zip(l.pieces ?? [], l.said ?? []) where who == label && piece.count > longest.count { longest = piece }
        }
        return longest.split(separator: " ").count > 3 ? LiveMeetingView.tail(longest, words: 18) : nil
    }
}

extension MeetingStore {
    /// What earlier meetings say about who could be in this one (0.60).
    func voicePast(_ m: Meeting, with more: [Meeting] = []) -> VoiceHistory {
        more.isEmpty ? once("voicePast|\(m.id)") { VoiceHistory.about(m, in: keptMeetings) } : VoiceHistory.about(m, in: keptMeetings + more)
    }

    /// Why each name could be this voice, and the names, likeliest first.
    func voiceRanked(_ m: Meeting, _ label: String, with more: [Meeting] = []) -> ([String: String], [String]) {
        let r = VoiceGuess.ranked(label, lines: m.voiceLines, invited: MeetingFocus.invited(m.attendees ?? [], people: people), people: people.map(\.name), me: myFullName, voices: m.voices ?? [], not: VoiceNo.names(m.id, label), past: voicePast(m, with: more))
        return (VoiceGuess.reasons(r), r.map(\.name))
    }

    /// Likeliest first, without the ones the user said no to (0.58).
    func voiceChoices(_ m: Meeting, for label: String, with more: [Meeting] = []) -> [String] {
        let taken = Set((m.voices ?? []).map { KnowHow.plain($0.label) }), me = KnowHow.plain(myFullName)
        let list = MeetingFocus.speakerChoices(attendees: m.attendees ?? [], people: people, heard: []).filter { !taken.contains(KnowHow.plain($0)) && KnowHow.plain($0) != me }
        let no = VoiceNo.names(m.id, label), all = ((taken.contains("you") ? [] : [VoiceLabel.you]) + list).filter { !no.contains($0) }
        guard !VoiceLabel.isNamed(label) else { return all }
        // Someone from earlier meetings can be neither invited nor in People.
        let likely = voiceRanked(m, label, with: more).1
        return likely + all.filter { !likely.contains($0) }
    }
}

/// A finished meeting's voice without a name: the guess and why, or who it could be.
struct UnnamedVoiceRow: View {
    enum Why { case hidden, page(WhyVoice), beside(() -> Void) }
    let voice: MeetingVoice
    /// "Orion sync, Dec 9", when voices of several meetings are together.
    var place: String?
    var quote: String?
    let guess: VoiceGuess?
    let names: [String]
    var reasons: [String: String] = [:]
    var why = Why.hidden
    var skip: (() -> Void)?
    let refuse: (VoiceGuess) -> Void
    let choose: (String) -> Void
    @EnvironmentObject private var store: MeetingStore

    static func length(_ s: Double) -> String { s < 60 ? "Under a minute" : Int((s / 60).rounded()) == 1 ? "1 minute" : "\(Int((s / 60).rounded())) minutes" }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VoiceFace(label: voice.label)
            VStack(alignment: .leading, spacing: 9) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(guess?.question ?? "Who is this?").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text((place ?? Self.length(voice.seconds)) + ". " + (guess?.why(all: true) ?? "Nobody said a name I can use.")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                if let quote { Text("\u{201C}\(quote)\u{201D}").font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(3) }
                if let g = guess {
                    FlowButtons {
                        if let other = g.other {
                            Button(VoiceFace.answer(g.name, short: true)) { choose(g.name) }.buttonStyle(SmallButtonStyle(primary: false))
                            Button(VoiceFace.answer(other, short: true)) { choose(other) }.buttonStyle(SmallButtonStyle(primary: false))
                            Button("Neither") { refuse(g) }.buttonStyle(SmallButtonStyle(primary: false))
                        } else {
                            Button("Yes") { choose(g.name) }.buttonStyle(SmallButtonStyle(primary: true)).accessibilityLabel("Yes, it\u{2019}s \(VoiceGuess.first(g.name))")
                            Button("No") { refuse(g) }.buttonStyle(SmallButtonStyle(primary: false))
                        }
                    }
                    if g.clues.contains(where: { !$0.lines.isEmpty }) {
                        switch why {
                        case .hidden: EmptyView()
                        case .page(let p): NavigationLink { p.environmentObject(store) } label: { seeWhere }
                        case .beside(let show): Button(action: show) { seeWhere }
                        }
                    }
                } else { VoiceChoices(names: names, reasons: reasons, later: skip, laterTitle: "Skip", choose: choose) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }

    private var seeWhere: some View {
        HStack(spacing: 4) { Text("See where"); Image(systemName: "chevron.right").imageScale(.small) }
            .font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44).contentShape(Rectangle())
    }
}

/// The lines a guess rests on, marked, with what was said between them.
struct VoiceProof: View {
    let guess: VoiceGuess
    let lines: [VoiceLine]

    var body: some View {
        let marked = Set(guess.clues.flatMap(\.lines)), shown = VoiceGuess.proof(guess.clues, of: lines.count)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(shown, id: \.self) { i in
                let l = lines[i]
                HStack(alignment: .top, spacing: 10) {
                    VoiceFace(label: l.who.isEmpty ? VoiceLabel.unnamed(0) : l.who)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(l.who.isEmpty ? "Not sure who" : VoiceLabel.isNamed(l.who) ? l.who : l.who == guess.label ? "This voice" : "New voice").font(Theme.Pic.subStrong).foregroundStyle(Theme.ink)
                            Spacer(minLength: 8)
                            if let at = l.at { Text(at.formatted(date: .omitted, time: .shortened)).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                        }
                        Text(words(i, l.text)).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(marked.contains(i) ? Theme.selected : Color.clear))
                .accessibilityElement(children: .combine)
            }
            let past = guess.clues.filter { !$0.isHere }
            if !past.isEmpty {
                Text("FROM EARLIER MEETINGS").sectionLabel().padding(.top, 6)
                ForEach(Array(past.enumerated()), id: \.offset) { _, c in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.kind == .work ? "\(VoiceFace.short(c.name)): \(c.earlier)" : VoiceGuess.words(c)).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        if c.kind == .work { Text("Action from \(c.by)").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.selected))
                    .accessibilityElement(children: .combine)
                }
            }
            if shown.contains(where: { lines[$0].at != nil }) { Text("Times are close, not exact.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }

    /// The part that matters, with the words of the clue in bold.
    private func words(_ i: Int, _ text: String) -> AttributedString {
        let c = guess.clues.first { $0.lines.contains(i) && !$0.quote.isEmpty && text.contains(Self.plain($0.quote)) }
        guard let c else { return AttributedString(Self.head(text, 34)) }
        let q = Self.plain(c.quote)
        let short = text.split(separator: " ").count <= 40 ? text : c.kind == .called ? LiveMeetingView.tail(text, words: 34) : Self.head(text, 34)
        var out = AttributedString(short.contains(q) ? short : text)
        if let r = out.range(of: q) { out[r].font = Theme.callout.weight(.bold) }
        return out
    }
    private static func plain(_ q: String) -> String { q.replacingOccurrences(of: "\u{2026}", with: "") }
    private static func head(_ t: String, _ n: Int) -> String {
        let p = t.split(separator: " ")
        return p.count <= n ? t : p.prefix(n).joined(separator: " ") + "\u{2026}"
    }
}

/// iPhone: the words behind a guess, on a page of their own.
struct WhyVoice: View {
    let meetingID: UUID
    let guess: VoiceGuess
    /// A meeting that isn't in Jonas yet (0.60), and what yes and no do there.
    var meeting: Meeting?
    var yes: ((String) -> Void)?
    var no: (() -> Void)?
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            if let m = meeting ?? store.meeting(meetingID) {
                VStack(alignment: .leading, spacing: 14) {
                    BigTitle(guess.question)
                    DeskCard { VoiceProof(guess: guess, lines: m.voiceLines) }
                    FlowButtons {
                        if let other = guess.other {
                            Button("It\u{2019}s \(VoiceGuess.first(guess.name))") { name(guess.name) }.buttonStyle(SmallButtonStyle(primary: false))
                            Button("It\u{2019}s \(VoiceGuess.first(other))") { name(other) }.buttonStyle(SmallButtonStyle(primary: false))
                            Button("Neither", action: refuse).buttonStyle(SmallButtonStyle(primary: false))
                        } else {
                            Button("Yes, it\u{2019}s \(VoiceGuess.first(guess.name))") { name(guess.name) }.buttonStyle(SmallButtonStyle(primary: true))
                            Button("No", action: refuse).buttonStyle(SmallButtonStyle(primary: false))
                        }
                    }
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .screenBackground().inlineTitle().roomForBar(meeting != nil)
    }

    private func name(_ n: String) { if let yes { yes(n) } else { store.nameVoice(guess.label, n, in: meetingID) }; dismiss() }
    private func refuse() { VoiceNo.add(guess, meetingID); no?(); dismiss() }
}

// MARK: A transcript from Teams

struct TranscriptImportView: View {
    var joining: UUID?
    var added: ((UUID) -> Void)?
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var lines: [TranscriptFile.Line] = []
    @State private var title = ""
    @State private var when = Date()
    @State private var join: UUID?
    @State private var problem: String?

    /// Recorded here within half a day of it.
    private var near: [Meeting] {
        store.keptMeetings.filter { !$0.laps.isEmpty && (abs($0.startedAt.timeIntervalSince(when)) < 12 * 3600 || $0.id == joining) }.sorted { $0.startedAt > $1.startedAt }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { picking = true } label: { Label(lines.isEmpty ? "Choose the file" : "Choose another file", systemImage: "doc.text").frame(minHeight: 32) }
                    if let problem { Text(problem).font(Theme.callout).foregroundStyle(Theme.warning) }
                } footer: {
                    Text("In Teams, open the meeting's transcript and download it as Word or .vtt. Your organization has to allow transcripts.")
                }
                if !lines.isEmpty {
                    let voices = TranscriptFile.voices(lines, me: AppSettings.userName)
                    Section(voices.count == 1 ? "1 person" : "\(voices.count) people") {
                        ForEach(voices.prefix(12)) { v in HStack(spacing: 12) { VoiceFace(label: v.label); Text(v.label).font(Theme.callout) } }
                        if voices.isEmpty { Text("This file has no names in it.").font(Theme.callout) }
                    }
                    Section {
                        Picker("Same meeting as", selection: $join) {
                            Text("A new meeting").tag(UUID?.none)
                            ForEach(near) { m in Text("\(m.title), \(ShelfView.day(m.startedAt))").tag(UUID?.some(m.id)) }
                        }
                        if join == nil {
                            TextField("Title", text: $title)
                            DatePicker("Started", selection: $when)
                        }
                    } footer: {
                        Text(join == nil ? "Jonas writes the summary as usual." : "Your recording keeps its briefs and notes. The words and names come from the transcript, and the summary is written again; the earlier one is kept.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("Add a Teams transcript").inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add") { add() }.disabled(lines.isEmpty) }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [UTType(filenameExtension: "vtt") ?? .plainText, UTType(filenameExtension: "docx") ?? .data, .plainText, .data]) { read($0) }
            .onAppear {
                join = joining
                if let id = joining, let m = store.meeting(id) { when = m.startedAt }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 520)
        #endif
    }

    private func read(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count < 20_000_000 else { problem = "That file can't be read here."; return }
        guard let file = TeamsFile.read(data, name: url.lastPathComponent) else { lines = []; problem = "That isn't a transcript from Teams. In Teams, download it as Word or .vtt."; return }
        problem = nil
        let found = file.lines
        lines = found
        if title.isEmpty { title = file.title }
        guard joining == nil else { return }
        if let d = file.start { when = d; join = near.first { MeetingLibrary.key($0.title) == MeetingLibrary.key(title) }?.id; return }
        // A download's own date is close to when the call ended.
        if let made = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate { when = made.addingTimeInterval(-(found.last?.end ?? 0)) }
        join = near.first { MeetingLibrary.key($0.title) == MeetingLibrary.key(title) }?.id
    }

    private func add() {
        guard let id = store.addTranscript(lines, title: title.trimmingCharacters(in: .whitespacesAndNewlines), startedAt: when, joining: join) else { return }
        dismiss()
        added?(id)
    }
}

// MARK: Settings

struct VoicesSettings: View {
    @ObservedObject private var known = KnownVoices.shared
    @State private var tell = AppSettings.tellVoices
    @State private var know = AppSettings.knowVoices
    @State private var forgetting = false

    var body: some View {
        List {
            Section {
                Toggle("Tell voices apart", isOn: $tell).onChange(of: tell) { _, v in AppSettings.tellVoices = v }
                Toggle("Know people next time", isOn: $know).onChange(of: know) { _, v in AppSettings.knowVoices = v }
            } footer: {
                Text("Worked out on this \(Platform.deviceWord) while it records; needs iOS 26, iPadOS 26 or macOS 26. Only people you turn on, one by one, are known next time. It can be wrong: check names before you rely on them.")
            }
            Section("People Jonas knows by voice") {
                if known.people.isEmpty { Text("Nobody yet. After a meeting, open Who was talking.").foregroundStyle(Theme.inkSecondary) }
                ForEach(known.people.sorted { $0.name < $1.name }) { p in
                    HStack(spacing: 12) {
                        VoiceFace(label: p.name)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(GoesBy.shown(p.name))
                            Text("Turned on \(p.learnedAt.formatted(.dateTime.month(.abbreviated).day().year()))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                        }
                        Spacer()
                        Button("Forget") { known.forget(p.name) }.foregroundStyle(Theme.warning).buttonStyle(.plain).frame(minHeight: 44).accessibilityLabel("Forget \(p.name)")
                    }
                }
                if !known.people.isEmpty { Button("Forget every voice", role: .destructive) { forgetting = true } }
            }
            Section("What is kept") {
                Text("A set of numbers that describes a voice, not a recording. It's in your own iCloud Keychain, encrypted by Apple, and never goes to the AI, Google Drive or anyone else.")
            }
            Section("Credits") {
                Text("Voices are told apart with pyannote segmentation 3.0 (MIT License, Hervé Bredin and others) and WeSpeaker ResNet34-LM (Creative Commons Attribution 4.0), converted for Apple devices by Fluid Inference.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            }
        }
        .font(Theme.callout)
        .tint(Theme.switchOn)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Voices").inlineTitle()
        .onAppear { known.reload() }
        .confirmationDialog("Forget every voice?", isPresented: $forgetting, titleVisibility: .visible) {
            Button("Forget every voice", role: .destructive) { known.forgetAll() }
        } message: { Text("On all your devices. Names already on meetings stay.") }
    }
}
