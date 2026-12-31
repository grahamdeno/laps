import Foundation

/// The kit's guess for a word on no list: espeak-ng's sounds, turned into the voice's own signs the way misaki does (0.69). iPhone and iPad only, like the voice itself.
/// GPL: only for the product owner's own devices. Swap it here before the app goes to anyone else.
enum VoiceGuess {
    static func make(_ folder: URL?) -> WordGuesser {
        #if os(iOS)
        if let f = folder?.appendingPathComponent("guess"), let g = EspeakGuesser(f) { return g }
        #endif
        return LetterGuesser()
    }

    /// espeak's signs, longest first.
    private static let swaps: [(String, String)] = [("ʔˌn\u{329}", "tn"), ("ʔn\u{329}", "tn"), ("a^ɪ", "I"), ("a^ʊ", "W"), ("d^ʒ", "ʤ"), ("e^ɪ", "A"), ("t^ʃ", "ʧ"), ("ɔ^ɪ", "Y"), ("ə^l", "ᵊl"), ("ʔn", "tn"), ("ʲo", "jo"), ("ʲə", "jə"),
                                                    ("ʔ", "t"), ("e", "A"), ("ʲ", ""), ("ɚ", "əɹ"), ("r", "ɹ"), ("x", "k"), ("ç", "k"), ("ɐ", "ə"), ("ɬ", "l"), ("\u{303}", "")]
    private static let later: [(String, String)] = [("\u{329}", ""), ("e^ə", "ɛː"), ("iə", "ɪə"), ("ə^ʊ", "Q"), ("o", "ɔ"), ("^", "")]
    private static let small = Pattern(#"(\S)\x{329}"#)

    static func british(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        func swap(_ a: String, _ b: String) { s = s.replacingOccurrences(of: a, with: b, options: .literal) }
        for (a, b) in swaps { swap(a, b) }
        s = small.swap(s) { m in "ᵊ" + m[1] }
        for (a, b) in later { swap(a, b) }
        return s
    }
}

#if os(iOS)
private final class EspeakGuesser: WordGuesser {
    private let inside: JonasGuess
    init?(_ folder: URL) { guard let g = JonasGuess(data: folder.path) else { return nil }; inside = g }
    func sounds(of word: String) -> String? { inside.sounds(of: word).map(VoiceGuess.british).flatMap { $0.isEmpty ? nil : $0 } }
}
#endif
