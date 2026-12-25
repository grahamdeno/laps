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
    /// Screens showing Undo in their own button bar; the app's bar stays away, so it never covers their buttons (0.12.1).
    @Published var ownBars = 0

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

    /// Several changes made by one tap are one entry, so one Undo takes all of it back (0.12).
    func together(_ label: String, _ work: () -> Void) {
        let before = Set(recent.map(\.id))
        work()
        let made = recent.filter { !before.contains($0.id) }   // newest first, the order to take them back in
        guard made.count > 1 else { return }
        recent.removeAll { e in made.contains { $0.id == e.id } }
        record(label) { for e in made { e.undo(); e.after?() } }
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

/// Undo as a line inside a screen's own button bar (0.12.1).
struct InlineUndo: View {
    @ObservedObject private var center = UndoCenter.shared
    var body: some View {
        // A stack, not a group: it has to be there with nothing to undo, to say it's here.
        VStack(spacing: 0) {
            if let e = center.showing {
                HStack(spacing: 12) {
                    Text(e.label).font(Theme.callout).foregroundStyle(Theme.inkSecondary).lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Undo") { center.undo(e.id) }
                        .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Undo: \(e.label)")
                }
            }
        }
        .onAppear { center.ownBars += 1 }
        .onDisappear { center.ownBars = max(0, center.ownBars - 1) }
    }
}

/// The app with its Undo bar: over the page on iPhone, in its own room under the page on iPad and Mac. The page keeps its place in
/// the tree either way, so turning an iPad or sharing its screen never restarts what's open.
struct WithUndoBar<Content: View>: View {
    @ViewBuilder let content: Content
    @ObservedObject private var center = UndoCenter.shared
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var onDesk: Bool { sizeClass == .regular }
    #else
    private let onDesk = true
    #endif

    var body: some View {
        VStack(spacing: 0) {
            content
            if onDesk, center.showing != nil, center.ownBars == 0 { UndoBar() }
        }
        .overlay(alignment: .bottom) { if !onDesk, center.ownBars == 0 { UndoBar() } }
        .animation(.easeOut(duration: 0.2), value: center.showing?.id)
    }
}

/// The Undo bar, shown at the bottom of every screen after a change.
struct UndoBar: View {
    @ObservedObject var center = UndoCenter.shared
    @AppStorage(NewLayout.key) private var newLayout = NewLayout.byDefault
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
            // On a desk it has its own room under the page, so it never covers a button (0.12).
            .padding(.top, onDesk ? 6 : 0)
            .padding(.bottom, onDesk ? 8 : newLayout ? 132 : 92)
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
