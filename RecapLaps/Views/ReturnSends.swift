import SwiftUI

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

extension View {
    func returnSends(_ text: Binding<String>, _ send: @escaping () -> Void) -> some View {
        onChange(of: text.wrappedValue) { old, new in
            guard let words = ReturnKey.sent(from: old, to: new) else { return }
            text.wrappedValue = words
            if !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { send() }
        }
    }
}
