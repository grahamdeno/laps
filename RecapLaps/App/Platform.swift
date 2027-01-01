import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The few things that differ between iPhone/iPad and Mac, in one place.
enum Platform {
    #if os(macOS)
    static let isMac = true
    #else
    static let isMac = false
    #endif
    #if os(iOS)
    @MainActor static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    #else
    @MainActor static var isPhone: Bool { false }
    #endif

    /// A PNG on the clipboard (0.21).
    @MainActor static func copyPicture(_ png: Data) {
        #if os(iOS)
        UIPasteboard.general.setData(png, forPasteboardType: "public.png")
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
        #endif
    }

    /// A copied picture, only when no words were copied with it.
    @MainActor static var pasteboardPicture: Data? {
        #if os(iOS)
        let b = UIPasteboard.general
        return b.hasImages && !b.hasStrings ? b.image?.jpegData(compressionQuality: 0.9) : nil
        #else
        let b = NSPasteboard.general
        return b.string(forType: .string) == nil ? b.data(forType: .png) ?? b.data(forType: .tiff) : nil
        #endif
    }

    /// Plain-text clipboard.
    @MainActor static var pasteboardString: String? {
        get {
            #if os(iOS)
            return UIPasteboard.general.string
            #else
            return NSPasteboard.general.string(forType: .string)
            #endif
        }
        set {
            #if os(iOS)
            UIPasteboard.general.string = newValue
            #else
            NSPasteboard.general.clearContents()
            if let newValue { NSPasteboard.general.setString(newValue, forType: .string) }
            #endif
        }
    }

    #if os(macOS)
    nonisolated(unsafe) private static var awakeActivity: NSObjectProtocol?
    #endif

    @MainActor static var voiceOverOn: Bool {
        #if os(iOS)
        return UIAccessibility.isVoiceOverRunning
        #else
        return NSWorkspace.shared.isVoiceOverEnabled
        #endif
    }

    @MainActor static var isPad: Bool {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad
        #else
        return false
        #endif
    }

    #if os(iOS)
    /// The font of a note being written, which is a system text view of its own.
    @MainActor static func noteFont() -> UIFont { .preferredFont(forTextStyle: .callout) }
    #endif

    /// Screen titles in the app's own ink, so one never takes a washed-out system colour on iPad (0.9.5). The typeface is Apple's own (0.34).
    @MainActor static func applyTypeface() {
        #if os(iOS)
        let nav = UINavigationBar.appearance()
        let ink = UIColor(named: Palette.prefix + "Ink") ?? .label
        nav.titleTextAttributes = [.foregroundColor: ink]
        nav.largeTitleTextAttributes = [.foregroundColor: ink]
        #endif
    }

    /// True when the user is in another app (the meeting keeps listening in the background).
    @MainActor static var isAway: Bool {
        #if os(iOS)
        return UIApplication.shared.applicationState != .active
        #else
        return !NSApplication.shared.isActive
        #endif
    }

    /// Speaks a short message to VoiceOver users (a brief arrived, your name was said).
    @MainActor static func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    /// Keeps the screen (and on Mac, the computer) awake while a meeting is being heard.
    @MainActor static func keepAwake(_ on: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = on
        #else
        if on, awakeActivity == nil {
            awakeActivity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Hearing a meeting")
        } else if !on, let a = awakeActivity {
            ProcessInfo.processInfo.endActivity(a)
            awakeActivity = nil
        }
        #endif
    }

    /// The device's name in plain words, for messages.
    static var deviceWord: String {
        #if os(macOS)
        return "Mac"
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }
}

extension View {
    /// Inline navigation titles on iPhone and iPad; Mac has no such style.
    func inlineTitle() -> some View {
        #if os(iOS)
        // A solid bar, so scrolled content never sits under the back and share buttons (0.4).
        return self.navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .crispTopEdge()
        #else
        return self
        #endif
    }

    /// For a desk page that shows its own big title: the bar keeps the name for the back button and the Mac window, and
    /// doesn't say it twice on iPad (0.9.8).
    func deskPageTitle(_ title: String) -> some View {
        #if os(iOS)
        return self.navigationTitle(title).inlineTitle()
            .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
        #else
        return self.navigationTitle(title)
        #endif
    }

    #if os(iOS)
    /// iOS 26 fades whatever is near the top edge while scrolling, titles and buttons included. A hard edge keeps
    /// them at full strength (0.9.5).
    @ViewBuilder fileprivate func crispTopEdge() -> some View {
        if #available(iOS 26.0, *) { scrollEdgeEffectStyle(.hard, for: .top) } else { self }
    }
    #endif

    /// Full-screen on iPhone and iPad; a large sheet on Mac.
    func coverOrSheet<Item: Identifiable, C: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> C) -> some View {
        #if os(iOS)
        return self.fullScreenCover(item: item, content: content)
        #else
        return self.sheet(item: item) { content($0).frame(minWidth: 520, minHeight: 760) }
        #endif
    }

    /// Full-screen on iPhone and iPad; a sheet on Mac.
    func coverOrSheet<C: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> C) -> some View {
        #if os(iOS)
        return self.fullScreenCover(isPresented: isPresented, content: content)
        #else
        return self.sheet(isPresented: isPresented) { content().frame(minWidth: 520, minHeight: 700) }
        #endif
    }

    /// Keys and codes: no automatic capitals on iPhone and iPad.
    func noAutoCaps() -> some View {
        #if os(iOS)
        return self.textInputAutocapitalization(.never)
        #else
        return self
        #endif
    }

    /// Name fields: autofill on iPhone and iPad.
    func nameContent() -> some View {
        #if os(iOS)
        return self.textContentType(.name)
        #else
        return self
        #endif
    }
}
