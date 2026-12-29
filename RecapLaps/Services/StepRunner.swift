import SwiftUI

/// The run through one project's page: what's open in the details, and what comes next (0.47).
@MainActor
final class StepRunner: ObservableObject {
    @Published private(set) var run = StepRun()
    /// Just finished: the button rests, so a second tap can't finish the next one too.
    @Published private(set) var resting = false
    /// Details are open. Without them the order is let go a little after the last tick.
    private var isOpen = false
    private var letGo: Task<Void, Never>?

    /// Opens one of the page's steps. One that isn't in the list (from Jira, or done) opens by itself.
    func open(_ s: WorkStep, of steps: [WorkStep]) {
        letGo?.cancel()
        if !run.isOn { run = StepRun(steps) }
        if !run.show(s.id) { run = StepRun() }
        isOpen = run.isOn
        resting = false
    }

    func close() { isOpen = false; run = StepRun(); resting = false }

    /// Ticked on its row. With details open on it, they move on.
    func ticked(_ id: String, of steps: [WorkStep]) {
        letGo?.cancel()
        if !run.isOn { run = StepRun(steps) }
        if isOpen, run.at == id { finished(id, StepRun.done) } else { note(id, StepRun.done) }
        guard !isOpen else { return }
        letGo = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, let self, !self.isOpen else { return }
            withAnimation(.easeOut(duration: 0.2)) { self.run = StepRun() }
        }
    }

    /// The one on screen is dealt with: a moment to see it, then the next.
    func finished(_ id: String, _ words: String) {
        note(id, words)
        resting = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard let self else { return }
            if self.run.at == id {
                withAnimation(.easeOut(duration: 0.2)) { self.run.next() }
                Platform.announce(self.run.entry.map { "\(words). Next: \($0.title)" } ?? "\(words). That\u{2019}s the end of the list")
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
            self.resting = false
        }
    }

    private func note(_ id: String, _ words: String) {
        let undo = UndoCenter.shared.showing?.id
        run.leave(id, words, undo: undo)
        // Undo brings it back, open and in its place.
        if let undo { UndoCenter.shared.whenUndone(undo) { [weak self] in guard let self, self.run.isOn else { return }; if self.isOpen { self.run.back(id) } else { let was = self.run.at; self.run.back(id); if let was { self.run.show(was) } } } }
    }

    func next() { withAnimation(.easeOut(duration: 0.2)) { run.next() } }
    func earlier() { withAnimation(.easeOut(duration: 0.2)) { run.earlier() } }
    func show(_ id: String) { withAnimation(.easeOut(duration: 0.2)) { _ = run.show(id) } }
    /// "Not done yet", from an earlier one.
    func reopened(_ id: String) { run.back(id) }
}
