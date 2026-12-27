import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// Select words, ask Jonas (0.28, approved 2026-12-26). SwiftUI's own Text can only be copied whole on iPhone and iPad and can't add to the menu,
// so text to read is shown by the system's text view.

private struct AskSelectedKey: EnvironmentKey { static let defaultValue: (@MainActor (String) -> Void)? = nil }

extension EnvironmentValues {
    /// What "Ask Jonas" does with selected words here. Nil: they can only be copied.
    var askSelected: (@MainActor (String) -> Void)? {
        get { self[AskSelectedKey.self] }
        set { self[AskSelectedKey.self] = newValue }
    }
}

/// A sheet closes before the conversation opens: two can't be up at once.
struct AskFromSheet: ViewModifier {
    @Environment(\.askSelected) private var ask
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.environment(\.askSelected, ask.map { go -> (@MainActor (String) -> Void) in
            return { words in
                dismiss()
                Task { try? await Task.sleep(nanoseconds: 450_000_000); go(words) }
            }
        })
    }
}

/// Text to read: any part of it can be selected, copied or asked about.
struct ReadingText: View {
    private let words: AttributedString
    private let style: Theme.Reading
    private let color: Color
    @Environment(\.askSelected) private var ask
    @Environment(\.dynamicTypeSize) private var size

    init(_ text: String, _ style: Theme.Reading = .callout, color: Color = Theme.ink) { self.init(AttributedString(text), style, color: color) }
    init(_ text: AttributedString, _ style: Theme.Reading = .body, color: Color = Theme.ink) {
        words = text
        self.style = style
        self.color = color
    }

    var body: some View {
        let plain = String(words.characters)
        if let ask, !plain.isEmpty {
            TextBox(words: Self.styled(words, style, color), key: "\(plain.hashValue) \(style) \(size)", ask: ask)
                .alignmentGuide(.firstTextBaseline) { _ in style.ascent }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(plain)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityAction(named: "Ask Jonas about this") { ask(plain) }
        } else {
            Text(words).font(style.font).foregroundStyle(color).textSelection(.enabled)
        }
    }

    static func styled(_ s: AttributedString, _ style: Theme.Reading, _ color: Color) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for run in s.runs {
            let how = run.inlinePresentationIntent ?? []
            var look: [NSAttributedString.Key: Any] = [.font: style.face(strong: how.contains(.stronglyEmphasized))]
            #if os(iOS)
            look[.foregroundColor] = UIColor(color)
            #else
            look[.foregroundColor] = NSColor(color)
            #endif
            if how.contains(.emphasized) { look[.obliqueness] = 0.18 }
            if how.contains(.strikethrough) { look[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            out.append(NSAttributedString(string: String(s[run.range].characters), attributes: look))
        }
        return out
    }
}

#if os(iOS)
private struct TextBox: UIViewRepresentable {
    let words: NSAttributedString
    /// Changes when the text or its size does; setting the text again would drop the selection.
    let key: String
    let ask: @MainActor (String) -> Void

    func makeCoordinator() -> Helper { Helper() }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isEditable = false
        v.isSelectable = true
        v.isScrollEnabled = false
        v.backgroundColor = .clear
        v.textContainerInset = .zero
        v.textContainer.lineFragmentPadding = 0
        v.tintColor = UIColor(Theme.accentText)
        v.delegate = context.coordinator
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.ask = ask
        guard context.coordinator.key != key else { return }
        context.coordinator.key = key
        v.attributedText = words
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: UITextView, context: Context) -> CGSize? {
        let most = CGFloat.greatestFiniteMagnitude
        var width = proposal.width ?? most
        if !width.isFinite { width = most }
        guard width > 1 else { return CGSize(width: 0, height: 20) }
        let s = v.sizeThatFits(CGSize(width: width, height: most))
        return CGSize(width: min(ceil(s.width), width), height: ceil(s.height))
    }

    final class Helper: NSObject, UITextViewDelegate {
        var ask: (@MainActor (String) -> Void)?
        var key = ""

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.length > 0, let ask, let r = Range(range, in: textView.text) else { return UIMenu(children: suggestedActions) }
            let picked = String(textView.text[r])
            let go = UIAction(title: "Ask Jonas", image: UIImage(systemName: "sparkles")) { _ in ask(picked) }
            return UIMenu(children: [go] + suggestedActions)
        }
    }
}
#else
private struct TextBox: NSViewRepresentable {
    let words: NSAttributedString
    let key: String
    let ask: @MainActor (String) -> Void

    func makeCoordinator() -> Helper { Helper() }

    func makeNSView(context: Context) -> NSTextView {
        let v = NSTextView(frame: .zero)
        v.isEditable = false
        v.isSelectable = true
        v.drawsBackground = false
        v.textContainerInset = .zero
        v.textContainer?.lineFragmentPadding = 0
        v.textContainer?.widthTracksTextView = true
        v.isVerticallyResizable = false
        v.isHorizontallyResizable = false
        v.delegate = context.coordinator
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    func updateNSView(_ v: NSTextView, context: Context) {
        context.coordinator.ask = ask
        guard context.coordinator.key != key else { return }
        context.coordinator.key = key
        v.textStorage?.setAttributedString(words)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView v: NSTextView, context: Context) -> CGSize? {
        var width = proposal.width ?? 100_000
        if !width.isFinite { width = 100_000 }
        guard width > 1 else { return CGSize(width: 0, height: 20) }
        let s = words.boundingRect(with: CGSize(width: width, height: 1_000_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
        // A little over, so a line that just fits doesn't wrap.
        return CGSize(width: min(ceil(s.width) + 2, width), height: ceil(s.height))
    }

    final class Helper: NSObject, NSTextViewDelegate {
        var ask: (@MainActor (String) -> Void)?
        var key = ""
        private var picked = ""

        func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            let r = view.selectedRange()
            guard r.length > 0 else { return menu }
            picked = (view.string as NSString).substring(with: r)
            let item = NSMenuItem(title: "Ask Jonas", action: #selector(go), keyEquivalent: "")
            item.target = self
            menu.insertItem(item, at: 0)
            menu.insertItem(.separator(), at: 1)
            return menu
        }

        @MainActor @objc private func go() { ask?(picked) }
    }
}
#endif

/// The selected words, over the field, until the question is asked.
struct QuoteCard: View {
    let quote: AskQuote
    let drop: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Capsule().fill(Theme.line).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text("\u{201C}\(quote.text)\u{201D}").font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(4)
                if let f = quote.from { Text(f).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
            }
            Spacer(minLength: 0)
            Button(action: drop) { Image(systemName: "xmark").font(Theme.caption.weight(.bold)).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Don't ask about these words")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
        .accessibilityElement(children: .contain)
    }
}

/// The words and three ways to ask about them, above the field.
struct QuoteBar: View {
    let quote: AskQuote
    let send: (String) -> Void
    let drop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            QuoteCard(quote: quote, drop: drop)
            FlowButtons {
                ForEach(AskQuote.ideas, id: \.self) { q in Button(q) { send(q) }.buttonStyle(SmallButtonStyle(primary: false)) }
            }
        }
        .padding(.horizontal, 16).padding(.top, 10)
        .frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
    }
}
