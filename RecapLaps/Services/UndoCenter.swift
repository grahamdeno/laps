import SwiftUI
#if os(iOS)
import UIKit
#endif

/// One Undo for the whole app (0.8.3). Every change a person makes records how to put it back: a bar at the bottom
/// offers Undo for 8 seconds, shaking the iPhone undoes the latest, and Settings, Recent changes lists the last 30.
/// Kept in memory only: a restart clears the list (summaries keep their own earlier versions on disk).
@MainActor
final class UndoCenter: ObservableObject {
    static let shared = UndoCenter()

    struct Entry: Identifiable {
        let id = UUID()
        let label: String
        let at: Date
        let undo: () -> Void
        /// Runs after it's undone, from wherever (0.9.6: a receipt in a chat says so).
        var after: (() -> Void)? = nil
    }

    @Published private(set) var recent: [Entry] = []
    /// The entry the bar is showing, if any.
    @Published private(set) var showing: Entry?
    private var hideTask: Task<Void, Never>?

    func record(_ label: String, undo: @escaping () -> Void) {
        let e = Entry(label: label, at: Date(), undo: undo)
        recent = Array(([e] + recent).prefix(30))
        showing = e
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !Task.isCancelled, self?.showing?.id == e.id { self?.showing = nil }
        }
    }

    func whenUndone(_ id: UUID, _ then: @escaping () -> Void) {
        guard let i = recent.firstIndex(where: { $0.id == id }) else { return }
        recent[i].after = then
    }

    func undo(_ id: UUID) {
        guard let i = recent.firstIndex(where: { $0.id == id }) else { return }
        let e = recent.remove(at: i)
        if showing?.id == id { showing = nil }
        e.undo()
        e.after?()
        Platform.announce("Undone: \(e.label)")
    }

    func undoLatest() {
        guard let e = recent.first else { return }
        undo(e.id)
    }
}

/// The Undo bar, shown at the bottom of every screen after a change.
struct UndoBar: View {
    @ObservedObject var center = UndoCenter.shared
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var onDesk: Bool { sizeClass == .regular }
    #else
    private let onDesk = true
    #endif

    var body: some View {
        // iPad and Mac (0.9.9): a small bar at the bottom right, clear of the sidebar, and
        // above the reply bars that sit at the bottom of a chat.
        VStack { bar }
            .frame(maxWidth: .infinity, alignment: onDesk ? .trailing : .center)
            .animation(.easeOut(duration: 0.2), value: center.showing?.id)
    }

    @ViewBuilder private var bar: some View {
        if let e = center.showing {
            HStack(spacing: 12) {
                Text(e.label).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(2)
                Spacer(minLength: 8)
                Button("Undo") { center.undo(e.id) }
                    .font(Theme.callout.weight(.semibold))
                    .foregroundStyle(Theme.accentText)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: onDesk ? 460 : .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
            .padding(.horizontal, 16)
            .padding(.bottom, 92)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Undo") { center.undo(e.id) }
        }
    }
}

#if os(iOS)
extension Notification.Name { static let deviceShaken = Notification.Name("RecapLapsDeviceShaken") }

extension UIWindow {
    /// Shake to undo (0.8.3).
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .deviceShaken, object: nil) }
        super.motionEnded(motion, with: event)
    }
}
#endif
