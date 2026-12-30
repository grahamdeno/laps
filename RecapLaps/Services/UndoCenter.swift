import SwiftUI
#if os(iOS)
import UIKit
#endif

/// One Undo for the whole app (0.8.3). Every change a person makes records how to put it back: a bar at the bottom
/// offers Undo for 8 seconds, shaking the iPhone undoes the latest, and Settings, Recent changes lists the last 30.
/// From 0.32 the list lasts through a restart (`UndoJournal`): two weeks, on this device.
@MainActor
final class UndoCenter: ObservableObject {
    static let shared = UndoCenter()

    struct Entry: Identifiable {
        var id = UUID()
        let label: String
        let at: Date
        /// From before a restart: it can turn out that what it changed has changed since.
        var kept = false
        let undo: () -> Void
        /// Runs after it's undone, from wherever (0.9.6: a receipt in a chat says so).
        var after: (() -> Void)? = nil
        /// Someone else's work changed: the words to tell them, beside Undo (0.31).
        var tell: Tell? = nil
    }

    @Published private(set) var recent: [Entry] = []
    /// The entry the bar is showing, if any.
    @Published private(set) var showing: Entry?
    private var hideTask: Task<Void, Never>?
    /// Screens showing Undo in their own button bar; the app's bar stays away, so it never covers their buttons (0.12.1).
    /// Screens showing Undo in their own bar, each by its own mark: a count went wrong when one left twice, and the notice showed twice (0.45).
    @Published var ownBars: Set<UUID> = []
    /// The ones on a page of their own. The place around the page then leaves its notice out.
    @Published var pageBars: Set<UUID> = []
    /// Sheets that are open. Each shows Undo itself, because the app's own bar is behind it, dimmed (0.29).
    @Published var sheets = 0

    /// The words being read over, in the sheet or beside the page.
    @Published var telling: Tell?

    /// Why the last Undo did nothing.
    @Published var problem: String?

    /// The list from before the app was closed, under anything done since it opened.
    func bringBack(_ list: [KeptUndo.Entry]) {
        let have = Set(recent.map(\.id))
        let old = list.filter { !have.contains($0.id) }.map { Entry(id: $0.id, label: $0.label, at: $0.at, kept: true, undo: {}) }
        recent = Array((recent + old).sorted { $0.at > $1.at }.prefix(30))
    }

    /// Changes that can't be undone any more.
    func drop(_ ids: Set<UUID>) {
        recent.removeAll { ids.contains($0.id) }
        if let s = showing, ids.contains(s.id) { showing = nil }
    }

    /// Offers to tell someone about the change just made.
    func offer(_ tell: Tell) {
        guard let i = recent.indices.first else { return }
        recent[i].tell = tell
        if showing?.id == recent[i].id { showing = recent[i] }
    }

    /// Puts the yellow bar away; what it offered stays in the list.
    func hide() { hideTask?.cancel(); showing = nil }

    /// The sample data is put together, not changed by anyone.
    func startFresh() { recent = []; showing = nil }

    func record(_ label: String, undo: @escaping () -> Void) {
        let e = Entry(label: label, at: Date(), undo: undo)
        problem = nil
        UndoJournal.shared.begin()
        recent = Array(([e] + recent).prefix(30))
        showing = e
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !Task.isCancelled, self?.showing?.id == e.id { self?.showing = nil }
        }
    }

    /// Several changes made by one tap are one entry, so one Undo takes all of it back (0.12).
    /// How wide what sits beside the page is, by who shows it.
    @Published var panels: [String: CGFloat] = [:]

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
        let first = recent[i].after
        recent[i].after = { first?(); then() }
    }

    func undo(_ id: UUID) {
        guard let i = recent.firstIndex(where: { $0.id == id }) else { return }
        let e = recent[i]
        problem = nil
        if e.kept, !UndoJournal.shared.putBack(id) {
            problem = "\u{201C}\(e.label)\u{201D} can\u{2019}t be undone. Something it changed has changed since."
            Platform.announce(problem ?? "")
            return
        }
        recent.remove(at: i)
        TubeDrums.play(.undo)
        if showing?.id == id { showing = nil }
        e.undo()
        e.after?()
        UndoJournal.shared.listChanged()
        Platform.announce("Undone: \(e.label)")
    }

    func undoLatest() {
        // Shaking takes back what was just done, never something from before the app was closed.
        guard let e = recent.first, !e.kept else { return }
        undo(e.id)
    }
}

/// What just happened, and Undo: one look everywhere, yellow so it stands out from the page (0.12.2).
struct UndoNotice: View {
    let text: String
    var large = false
    var tell: Tell? = nil
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(large ? Theme.heading() : Theme.Pic.button).foregroundStyle(Theme.onNotice).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(action: undo) {
                HStack(spacing: 5) { Pic(.undo, 18, color: Theme.notice); Text("Undo").font(Theme.Pic.button).foregroundStyle(Theme.notice) }
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.onNotice))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel("Undo: \(text)")
            if let tell {
                Button { UndoCenter.shared.telling = tell } label: {
                    Text("Tell \(Tell.first(tell.who))").font(Theme.Pic.button).foregroundStyle(Theme.onNotice).lineLimit(1)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.onButtonAlways))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).fixedSize()
            }
        }
        .padding(.leading, 16).padding(.trailing, 9).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).fill(Theme.notice))
    }
}

/// Undo as a line inside a screen's own button bar (0.12.1).
struct InlineUndo: View {
    /// The place's own notice, over every page in it.
    var around = false
    @ObservedObject private var center = UndoCenter.shared
    @State private var mark = UUID()
    var body: some View {
        // A stack, not a group: it has to be there with nothing to undo, to say it's here.
        VStack(spacing: 0) {
            if let e = center.showing, !around || center.pageBars.isEmpty {
                UndoNotice(text: e.label, tell: e.tell) { center.undo(e.id) }.padding(.bottom, 4)
            }
        }
        .preference(key: OwnUndo.self, value: true)
        .onAppear { center.ownBars.insert(mark); if !around { center.pageBars.insert(mark) } }
        .onDisappear { center.ownBars.remove(mark); center.pageBars.remove(mark) }
    }
}

/// Set by a screen that shows Undo in its own button bar.
struct OwnUndo: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Undo inside a sheet, unless the sheet has its own (0.29).
struct SheetUndo: ViewModifier {
    @ObservedObject private var center = UndoCenter.shared
    @State private var own = false
    /// The bars there before the sheet opened. Another one since is this sheet's own.
    @State private var under = UndoCenter.shared.ownBars

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(OwnUndo.self) { v in Task { @MainActor in own = v } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if !own, center.ownBars.subtracting(under).isEmpty, let e = center.showing {
                        UndoNotice(text: e.label) { center.undo(e.id) }.frame(maxWidth: 640).padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: center.showing?.id)
            }
            .onAppear { center.sheets += 1 }
            .onDisappear { center.sheets = max(0, center.sheets - 1) }
    }
}

/// The app with its Undo bar over the page. The page keeps its place in the tree, so turning an iPad or sharing its screen never restarts what's open.
struct WithUndoBar<Content: View>: View {
    @ViewBuilder let content: Content
    @ObservedObject private var center = UndoCenter.shared

    var body: some View {
        // Over the page everywhere (0.33): the page used to move up to make room for it on iPad and Mac.
        content
        .overlay(alignment: .bottom) { if center.ownBars.isEmpty, center.sheets == 0 { UndoBar() } }
        .animation(.easeOut(duration: 0.2), value: center.showing?.id)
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
        // Clear of a panel beside the page (0.43).
        let panel: CGFloat = onDesk ? center.panels.values.max() ?? 0 : 0
        // iPad and Mac: in the middle and larger, because the corner was out of sight (0.12.2).
        return VStack { bar }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.trailing, panel)
            .animation(.easeOut(duration: 0.2), value: center.showing?.id)
    }

    @ViewBuilder private var bar: some View {
        if let e = center.showing {
            UndoNotice(text: e.label, large: onDesk, tell: e.tell) { center.undo(e.id) }
            .frame(maxWidth: onDesk ? 640 : .infinity)
            .padding(.horizontal, 16)
            .padding(.bottom, onDesk ? 22 : 132)
            .transition(.move(edge: .bottom).combined(with: .opacity))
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
