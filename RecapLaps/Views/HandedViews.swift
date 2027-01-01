import SwiftUI

// Today as a loop (0.76, drawing 90, approved 2026-12-31): what's with the user, what became of it, and what that changes.

/// One thing that's with the user: done, another day, why not, or not needed.
struct HandedRow: View {
    let h: Handed
    let now: Date
    let ask: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var saying = false
    @State private var reading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.named(h.title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    Text(h.under(now)).font(Theme.Pic.sub).foregroundStyle(h.isOld(now) && !h.waits(now) ? Theme.warning : Theme.inkSecondary)
                    if let w = h.why { Text("You said: \(w)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                WordButton("Did it") { TubeDrums.play(.done); withAnimation(.easeOut(duration: 0.2)) { store.handedDid(h) } }.accessibilityLabel("Did it: \(h.title)")
                Menu {
                    Button("Tomorrow") { withAnimation { store.handedTomorrow(h, now: now) } }
                    Button("Say why not") { withAnimation { saying = true } }
                    if !h.words.isEmpty { Button(reading ? "Hide what you wrote" : "What you wrote") { withAnimation { reading.toggle() } } }
                    Button("Not needed any more", role: .destructive) { withAnimation { store.handedDrop(h) } }
                } label: { Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("More about \(h.title)")
            }
            if reading { DraftWords(words: h.words) }
            if saying { HandedWhy(h: h, now: now, ask: ask) { saying = false } }
        }
        .padding(.vertical, 8)
    }
}

/// Why it wasn't done and what should change: kept, and talked through under the page.
struct HandedWhy: View {
    let h: Handed
    let now: Date
    let ask: (String) -> Void
    let done: () -> Void
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SayBox(prompt: "Why not, and what should change?", button: "Tell Jonas") { t in
                done()
                store.handedWhy(h, t, now: now)
                HandNow.shared.latest = nil
                ask("I didn\u{2019}t do this: \(Tell.lower(h.title)). \(t)")
            }
            WordButton("Never mind", quiet: true) { withAnimation { done() } }
        }
    }
}

/// Everything with the user, and the one question after something's done.
struct HandedList: View {
    let now: Date
    var label = true
    let ask: (String) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let list = store.handedOpen(now)
        VStack(alignment: .leading, spacing: 0) {
            if label, !list.isEmpty { PicLabel("YOURS TO DO OUT THERE").padding(.bottom, 4) }
            AlsoFinished()
            ForEach(list) { h in
                Rectangle().fill(Theme.hairline).frame(height: 1)
                HandedRow(h: h, now: now, ask: ask)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Is that the whole job?": sending the ticket isn't always the end of it.
struct AlsoFinished: View {
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var hand = HandNow.shared
    var body: some View {
        if let id = hand.finishing, let (a, m) = store.openAction(id) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Is this finished too?").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                Text(store.named(a.text)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                FlowButtons {
                    Button("Yes, finished") { TubeDrums.play(.done); withAnimation { hand.finishing = nil; store.setAction(meetingID: m.id, actionID: id, done: true) } }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("There\u{2019}s more to do") { withAnimation { hand.finishing = nil } }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
        }
    }
}

/// Just given: where it is, everything that's with the user, and on to the next thing.
struct HandedTold: View {
    let h: Handed
    let now: Date
    let ask: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Pic(.check, 20, color: Theme.live)
                Text(h.known == .message ? "It\u{2019}s open for \(h.who.map(Tell.first) ?? "them"). You press Send." : "It\u{2019}s on its way to your work email.").font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            HandedList(now: now, ask: ask)
            Text("I\u{2019}ll listen for these in your meetings and look in your next Jira export, so you may not have to tell me. A screenshot or a word here works too.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            WideButton("What\u{2019}s next?") { withAnimation(.easeOut(duration: 0.2)) { HandNow.shared.latest = nil } }
        }
        .frame(maxWidth: 760, alignment: .leading)
    }
}

/// The evening's question about one: yes, tomorrow, or why not.
struct HandedCheck: View {
    let h: Handed
    let now: Date
    let ask: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var saying = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.named(h.question)).font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if saying { HandedWhy(h: h, now: now, ask: ask) { saying = false } } else {
                FlowButtons {
                    Button("Yes") { TubeDrums.play(.done); withAnimation { store.handedDid(h) } }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("No, \(TodayTalk.near(BackPlan.workday(now, 1, .current), now))") { withAnimation { store.handedTomorrow(h, now: now) } }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("No, here\u{2019}s why") { withAnimation { saying = true } }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What Jonas saw happen, with where, and Undo when it's wrong.
struct CameBack: View {
    let list: [Handed]
    var label = "DONE, I SAW IT"
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel(label).padding(.bottom, 4)
                ForEach(list) { h in
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.named(h.title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                            Text(store.named((h.quote.flatMap { $0.isEmpty ? nil : "\u{201C}\($0)\u{201D}, " } ?? "") + (h.how ?? ""))).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                        }
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        WordButton("Undo") { withAnimation { store.handedBack(h) } }.accessibilityLabel("Undo: \(h.title)")
                    }
                    .padding(.vertical, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A real decision, each way with its reason and its own button.
struct DecisionCards: View {
    let m: Matter
    let pick: (Matter.Choice) -> Void
    let words: (Matter.Choice) -> String
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(m.choices) { c in
                let best = c.id == m.best?.id
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(store.named(c.label)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(store.named((best ? "I\u{2019}d pick this. " : "") + c.why)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    Button { pick(c) } label: { Text(words(c)).frame(maxWidth: .infinity) }.buttonStyle(SmallButtonStyle(primary: best))
                }
                .glassCard()
            }
        }
    }
}

/// Several messages opened today are one question, not one each.
struct HandedMessages: View {
    let list: [Handed]
    let now: Date
    let ask: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var apart = false
    private func sentAll() {
        TubeDrums.play(.done)
        withAnimation(.easeOut(duration: 0.2)) {
            UndoCenter.shared.together("You sent \(list.count) messages") { list.forEach { store.handedDid($0) } }
        }
    }
    private var people: String { NextStep.list(list.map { h in Tell.first(h.who ?? "someone") }) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("I opened messages to \(people). Did you send them?").font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            if apart {
                ForEach(list) { h in HandedRow(h: h, now: now, ask: ask) }
            } else {
                FlowButtons {
                    Button("Yes, all") { sentAll() }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("Not all of them") { withAnimation { apart = true } }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
