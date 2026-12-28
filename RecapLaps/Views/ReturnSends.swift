import SwiftUI
#if os(macOS)
import AppKit
#else
import GameController
#endif

/// Return sends what was typed (0.37), on a keyboard and on screen. A field that grows with its words takes Return as a new line instead, so the new line is taken back
/// and the words go. Shift and Return aren't told apart; pasted text keeps its lines.
enum ReturnKey {
    /// The words without the new line, when one new line is all that was typed.
    static func sent(from old: String, to new: String) -> String? {
        guard new.count == old.count + 1 else { return nil }
        let same = zip(old, new).prefix { $0.0 == $0.1 }.count
        let i = new.index(new.startIndex, offsetBy: same)
        guard new[i].isNewline else { return nil }
        var back = new
        back.remove(at: i)
        return back == old ? old : nil
    }
}

/// Is Shift held on a real keyboard? Shift-Return starts a new line instead of sending (0.43).
@MainActor
enum ShiftKey {
    static var held: Bool {
        #if os(macOS)
        return NSEvent.modifierFlags.contains(.shift)
        #else
        guard let keys = GCKeyboard.coalesced?.keyboardInput else { return false }
        return keys.button(forKeyCode: .leftShift)?.isPressed == true || keys.button(forKeyCode: .rightShift)?.isPressed == true
        #endif
    }
}

extension View {
    /// Return sends, Shift-Return starts a new line. It takes the place of onSubmit, so both ways a field reports Return follow one rule.
    func returnSends(_ text: Binding<String>, _ send: @escaping () -> Void) -> some View {
        onSubmit { if ShiftKey.held { text.wrappedValue += "\n" } else { send() } }
        .onChange(of: text.wrappedValue) { old, new in
            guard !ShiftKey.held, let words = ReturnKey.sent(from: old, to: new) else { return }
            text.wrappedValue = words
            if !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { send() }
        }
        // Asked once early, so the keyboard is already known at the first Return.
        .onAppear { _ = ShiftKey.held }
    }
}
