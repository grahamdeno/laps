import SwiftUI

/// One question a report can't answer yet (ASK THESE, 0.9.3): Asked, Answered (with an optional
/// answer that goes to the project's status), Not needed, Later, Discuss. The same buttons wherever it shows; the
/// choice applies to every project asking the same question. Every choice can be undone.
struct GapRow: View {
    let text: String
    var why: String? = nil
    let projects: [String]
    var meetingID: UUID? = nil
    var discuss: (() -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore
    @State private var answering = false
    @State private var answer = ""

    /// Each project's own wording of this question (near-identical ones are shown once).
    private func own(_ p: String) -> String { store.project(named: p)?.gaps.first { GapMatch.similar($0, text) } ?? text }

    private var state: ProjectStatus.GapState? {
        projects.lazy.compactMap { p in store.project(named: p)?.gapState(own(p)) }.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(text).font(Theme.callout).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                if state?.state == .asked {
                    Text("Waiting on an answer").font(Theme.caption2.weight(.bold)).foregroundStyle(Theme.accentText)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.line.opacity(0.12)))
                }
            }
            if let why { Text(why).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            FlowButtons {
                if !projects.isEmpty {
                    if state?.state != .asked {
                        Button("Asked") { set(.asked) }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                    Button("Answered") { answer = ""; answering = true }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("Not needed") { set(.notNeeded) }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("Later") { set(.later) }.buttonStyle(SmallButtonStyle(primary: false))
                } else if let id = meetingID {
                    Button("Asked") { store.markAsked(text, inMeeting: id) }.buttonStyle(SmallButtonStyle(primary: false))
                    Button("Not needed") { store.markAsked(text, inMeeting: id) }.buttonStyle(SmallButtonStyle(primary: false))
                }
                if let discuss { Button("Discuss", action: discuss).buttonStyle(SmallButtonStyle(primary: false)) }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .alert("Answered", isPresented: $answering) {
            TextField("The answer (optional)", text: $answer)
            Button("Save") { set(.answered, answer: answer) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("The answer goes to \(projects.joined(separator: " and "))'s status, and the question stops showing.")
        }
    }

    private func set(_ s: ProjectStatus.GapState.State, answer: String? = nil) {
        for p in projects { store.setGap(own(p), s, answer: answer, in: p) }
        Platform.announce(s == .notNeeded ? "Removed" : s == .later ? "Hidden until the next meeting" : "Saved")
    }
}

/// The status with why: the level, who set it, the note, and the signals from the user's own records. Tap Change to
/// set it yourself (0.9.3); it stays until you change it or say yes to the AI's suggestion.
struct StatusCard: View {
    let status: ProjectStatus
    /// False inside a desk card, so there's one edge, not two (0.9.5).
    var framed = true
    @EnvironmentObject private var store: MeetingStore
    @State private var setting = false

    var body: some View {
        let s = status
        let signals = StatusSignals.reasons(s, jira: store.jiraItems(forPage: s.name))
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                StatusPill(level: s.level)
                Text(s.levelSetByUser == true ? "Set by you" : "Set by the AI").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                if let was = s.previousLevel, was != s.level, was != .unknown, let when = s.levelChangedAt {
                    Text("· was \(was.words) \(ShelfView.day(when))").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                }
                Spacer(minLength: 0)
                Button("Change") { setting = true }.buttonStyle(SmallButtonStyle(primary: false))
            }
            if !s.note.isEmpty { Text(s.note).font(Theme.callout).foregroundStyle(Theme.ink).textSelection(.enabled) }
            if !signals.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("FROM YOUR RECORDS").font(Theme.caption2.weight(.bold)).foregroundStyle(Theme.inkSecondary)
                    ForEach(signals, id: \.self) { r in
                        Label(r, systemImage: "exclamationmark.triangle").font(Theme.caption).foregroundStyle(Theme.warning)
                    }
                }
            }
            if let p = s.proposals.last(where: { $0.action == .status }), s.levelSetByUser == true, let new = p.newLevel, new != s.level {
                HStack(spacing: 8) {
                    Text("The AI suggests \(new.words)").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.ink)
                    Button("Use it") {
                        let before = s
                        store.saveProject(StatusBook.confirm(p.id, in: s))
                        UndoCenter.shared.record("Status to \(new.words)") { [store] in store.saveProject(before) }
                    }
                    .buttonStyle(SmallButtonStyle(primary: true))
                    Button("Keep mine") {
                        let before = s
                        store.saveProject(StatusBook.reject(p.id, in: s))
                        UndoCenter.shared.record("Kept your status") { [store] in store.saveProject(before) }
                    }
                    .buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
        .modifier(CardFrame(on: framed))
        .sheet(isPresented: $setting) { SetStatusSheet(status: s).environmentObject(store).sheetStyle() }
    }
}

private struct CardFrame: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.glassCard() } else { content.frame(maxWidth: .infinity, alignment: .leading) }
    }
}

struct SetStatusSheet: View {
    let status: ProjectStatus
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var level: ProjectStatus.Level = .unknown
    @State private var reason = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Status", selection: $level) {
                        ForEach([ProjectStatus.Level.onTrack, .atRisk, .offTrack, .unknown], id: \.self) { Text($0.words).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { Text("Status") } footer: {
                    Text("On track: dated milestones holding and every serious risk owned. At risk: a milestone likely to slip, or a likely, high-impact risk or blocker nobody owns. Off track: a committed date missed, needing help from above.")
                }
                Section {
                    TextField("Why (goes in reports)", text: $reason, axis: .vertical).lineLimit(2...6)
                }
                if status.levelSetByUser == true {
                    Section {
                        Button("Let the AI set it again") { store.setStatus(nil, reason: "", in: status.name); dismiss() }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .screenBackground()
            .navigationTitle("\(status.name) status")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { store.setStatus(level, reason: reason, in: status.name); dismiss() }
                }
            }
            .onAppear { level = status.level; reason = status.levelReason ?? "" }
        }
    }
}
