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
        #if os(macOS)
        // Esc leaves every sheet (0.74).
        .background { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
        #endif
    }
}

/// One paragraph of a text to read, with its own look (0.51).
struct ReadingPart: Equatable {
    var words: AttributedString
    var style: Theme.Reading = .callout
    var color: Color = Theme.ink
    /// Goes on after the words, quieter: a word's meaning, a note.
    var tail = ""
    /// Room above it.
    var before: CGFloat = 0
    /// A bullet or a number, hanging in front.
    var mark: String?
    var indent: CGFloat = 0
    /// Someone's words: a pink bar beside them. Neighbors share one.
    var bar = false

    init(_ words: AttributedString, _ style: Theme.Reading = .callout, color: Color = Theme.ink, tail: String = "", before: CGFloat = 0, mark: String? = nil, indent: CGFloat = 0, bar: Bool = false) {
        self.words = words; self.style = style; self.color = color; self.tail = tail; self.before = before; self.mark = mark; self.indent = indent; self.bar = bar
    }
    init(_ words: String, _ style: Theme.Reading = .callout, color: Color = Theme.ink, tail: String = "", before: CGFloat = 0, mark: String? = nil, indent: CGFloat = 0, bar: Bool = false) {
        self.init(AttributedString(words), style, color: color, tail: tail, before: before, mark: mark, indent: indent, bar: bar)
    }
    /// A section's name.
    static func label(_ t: String, before: CGFloat = 0) -> ReadingPart { .init(t.uppercased(), .label, color: Theme.inkSecondary, before: before) }

    var plain: String { (mark.map { "\($0) " } ?? "") + String(words.characters) + tail }
}

/// Several paragraphs as one text, so a selection runs across them (0.51, asked for 2026-12-29): each one alone stopped it at its edge.
struct ReadingDoc: View {
    let parts: [ReadingPart]
    @Environment(\.askSelected) private var ask
    @Environment(\.dynamicTypeSize) private var size

    init(_ parts: [ReadingPart]) { self.parts = parts.filter { !$0.words.characters.isEmpty || !$0.tail.isEmpty } }

    var body: some View {
        if !parts.isEmpty {
            let made = Self.made(parts)
            TextBox(words: made.text, bars: made.bars, key: "\(parts.map { "\($0.plain)|\($0.style)|\($0.color)|\($0.bar)" }.joined(separator: "\n").hashValue) \(size)", tint: nil, ask: ask)
                // Read aloud paragraph by paragraph, with the section names as headings.
                .accessibilityRepresentation {
                    VStack(alignment: .leading) {
                        ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                            Text(p.plain).accessibilityAddTraits(p.style == .label || p.style == .heading ? .isHeader : [])
                                .modifier(AskAction(words: p.plain, ask: ask))
                        }
                    }
                }
        }
    }

    private struct AskAction: ViewModifier {
        let words: String
        let ask: (@MainActor (String) -> Void)?
        func body(content: Content) -> some View {
            if let ask { content.accessibilityAction(named: "Ask Jonas about this") { ask(words) } } else { content }
        }
    }

    /// The whole text, and where the bars go.
    static func made(_ parts: [ReadingPart]) -> (text: NSAttributedString, bars: [NSRange]) {
        let out = NSMutableAttributedString()
        var bars: [NSRange] = []
        for (i, p) in parts.enumerated() {
            let from = out.length
            let look = NSMutableParagraphStyle()
            var left = p.indent + (p.bar ? 18 : 0)
            look.firstLineHeadIndent = left
            if let m = p.mark {
                let mark = NSMutableAttributedString(attributedString: ReadingText.styled(AttributedString(m), p.style, Theme.inkSecondary))
                left += max(14, ceil(mark.size().width)) + 8
                look.tabStops = [NSTextTab(textAlignment: .left, location: left)]
                mark.append(NSAttributedString(string: "\t", attributes: mark.attributes(at: 0, effectiveRange: nil)))
                out.append(mark)
            }
            look.headIndent = left
            // Room is kept after a paragraph, not before it: a bar beside the next one starts at its first line.
            if i + 1 < parts.count { look.paragraphSpacing = parts[i + 1].before }
            out.append(ReadingText.styled(p.words, p.style, p.color))
            if !p.tail.isEmpty { out.append(ReadingText.styled(AttributedString(p.tail), p.style == .subheadlineStrong ? .subheadline : p.style == .heading ? .body : p.style, Theme.inkSecondary)) }
            let end = out.length
            if i + 1 < parts.count, end > 0 { out.append(NSAttributedString(string: "\n", attributes: out.attributes(at: end - 1, effectiveRange: nil))) }
            out.addAttribute(.paragraphStyle, value: look, range: NSRange(location: from, length: out.length - from))
            guard p.bar, end > from else { continue }
            if i > 0, parts[i - 1].bar, let last = bars.last { bars[bars.count - 1] = NSRange(location: last.location, length: end - last.location) } else { bars.append(NSRange(location: from, length: end - from)) }
        }
        return (out, bars)
    }
}

/// How big one text is at each width it's asked about. SwiftUI asks many times for one layout, and measuring every text on the page again each time a
/// word was added kept the Mac too busy to scroll while Jonas wrote (2026-12-31).
final class TextSizes {
    private var key = ""
    private var known: [CGFloat: CGSize] = [:]
    func of(_ text: String, _ width: CGFloat, _ measure: () -> CGSize) -> CGSize {
        if text != key || known.count > 24 { key = text; known = [:] }
        if let s = known[width] { return s }
        let s = measure()
        known[width] = s
        return s
    }
}

extension NSLayoutManager {
    /// From the top of the first line's letters to the bottom of the last one's.
    func span(_ r: NSRange, in text: NSTextStorage) -> (top: CGFloat, bottom: CGFloat)? {
        guard r.length > 0, r.upperBound <= text.length else { return nil }
        func line(_ at: Int) -> (base: CGFloat, up: CGFloat, down: CGFloat) {
            let g = glyphIndexForCharacter(at: at)
            let frame = lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
            #if os(iOS)
            let face = text.attribute(.font, at: at, effectiveRange: nil) as? UIFont
            #else
            let face = text.attribute(.font, at: at, effectiveRange: nil) as? NSFont
            #endif
            return (frame.minY + location(forGlyphAt: g).y, face?.ascender ?? 14, abs(face?.descender ?? 4))
        }
        let a = line(r.location), b = line(r.upperBound - 1)
        return (a.base - a.up, b.base + b.down)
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
        if !plain.isEmpty {
            let box = TextBox(words: Self.styled(words, style, color), bars: [], key: "\(plain.hashValue) \(style) \(color) \(size)", tint: color == Theme.onAccent ? color : nil, ask: ask)
                .alignmentGuide(.firstTextBaseline) { _ in style.ascent }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(plain)
                .accessibilityAddTraits(.isStaticText)
            // Selected a part at a time everywhere, also where there's nothing to ask (0.51).
            if let ask { box.accessibilityAction(named: "Ask Jonas about this") { ask(plain) } } else { box }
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
            if style == .label { look[.kern] = 0.26 }
            if how.contains(.strikethrough) { look[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            out.append(NSAttributedString(string: String(s[run.range].characters), attributes: look))
        }
        return out
    }
}

#if os(iOS)
/// The system's text view, with a pink bar beside someone's words.
private final class BarTextView: UITextView {
    var bars: [NSRange] = [] { didSet { setNeedsLayout() } }
    private var drawn: [UIView] = []

    override func layoutSubviews() {
        super.layoutSubviews()
        while drawn.count > bars.count { drawn.removeLast().removeFromSuperview() }
        for (i, r) in bars.enumerated() {
            guard let s = layoutManager.span(r, in: textStorage) else { continue }
            if i == drawn.count {
                let v = UIView()
                v.isUserInteractionEnabled = false
                v.backgroundColor = UIColor(Theme.pink)
                addSubview(v)
                drawn.append(v)
            }
            let f = CGRect(x: 0, y: s.top, width: 4, height: s.bottom - s.top)
            if drawn[i].frame != f { drawn[i].frame = f }
        }
    }
}

private struct TextBox: UIViewRepresentable {
    let words: NSAttributedString
    let bars: [NSRange]
    /// Changes when the text or its size does; setting the text again would drop the selection.
    let key: String
    /// The selection's color, where the usual one can't be seen.
    let tint: Color?
    let ask: (@MainActor (String) -> Void)?

    func makeCoordinator() -> Helper { Helper() }

    func makeUIView(context: Context) -> BarTextView {
        // Its text system is made by hand: Apple's shortcut for it skips the setup of a subclass's own values, and reading them then crashes.
        let layout = NSLayoutManager(), box = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        context.coordinator.storage.addLayoutManager(layout)
        layout.addTextContainer(box)
        box.widthTracksTextView = true
        let v = BarTextView(frame: .zero, textContainer: box)
        v.isEditable = false
        v.isSelectable = true
        v.isScrollEnabled = false
        v.backgroundColor = .clear
        v.textContainerInset = .zero
        v.textContainer.lineFragmentPadding = 0
        v.tintColor = UIColor(tint ?? Theme.accentText)
        v.delegate = context.coordinator
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return v
    }

    func updateUIView(_ v: BarTextView, context: Context) {
        context.coordinator.ask = ask
        guard context.coordinator.key != key else { return }
        context.coordinator.key = key
        v.attributedText = words
        v.bars = bars
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: BarTextView, context: Context) -> CGSize? {
        let most = CGFloat.greatestFiniteMagnitude
        var width = proposal.width ?? most
        if !width.isFinite { width = most }
        guard width > 1 else { return CGSize(width: 0, height: 20) }
        return context.coordinator.sizes.of(key, width) {
            let s = v.sizeThatFits(CGSize(width: width, height: most))
            return CGSize(width: min(ceil(s.width), width), height: ceil(s.height))
        }
    }

    final class Helper: NSObject, UITextViewDelegate {
        var ask: (@MainActor (String) -> Void)?
        var key = ""
        let sizes = TextSizes()
        /// Kept here: the view alone doesn't hold on to it.
        let storage = NSTextStorage()

        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.length > 0, let ask, let r = Range(range, in: textView.text) else { return UIMenu(children: suggestedActions) }
            let picked = String(textView.text[r])
            let go = UIAction(title: "Ask Jonas", image: UIImage(systemName: "sparkles")) { _ in ask(picked) }
            return UIMenu(children: [go] + suggestedActions)
        }
    }
}
#else
/// The system's text view, with a pink bar beside someone's words.
private final class BarTextView: NSTextView {
    var bars: [NSRange] = [] { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        if !bars.isEmpty, let l = layoutManager, let t = textStorage {
            NSColor(Theme.pink).setFill()
            for r in bars { if let s = l.span(r, in: t) { NSRect(x: 0, y: s.top, width: 4, height: s.bottom - s.top).fill() } }
        }
        super.draw(dirtyRect)
    }
}

private struct TextBox: NSViewRepresentable {
    let words: NSAttributedString
    let bars: [NSRange]
    let key: String
    /// The selection's color, where the usual one can't be seen.
    let tint: Color?
    let ask: (@MainActor (String) -> Void)?

    func makeCoordinator() -> Helper { Helper() }

    func makeNSView(context: Context) -> BarTextView {
        let v = BarTextView(frame: .zero)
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

    func updateNSView(_ v: BarTextView, context: Context) {
        context.coordinator.ask = ask
        guard context.coordinator.key != key else { return }
        context.coordinator.key = key
        v.textStorage?.setAttributedString(words)
        v.bars = bars
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView v: BarTextView, context: Context) -> CGSize? {
        var width = proposal.width ?? 100_000
        if !width.isFinite { width = 100_000 }
        guard width > 1 else { return CGSize(width: 0, height: 20) }
        return context.coordinator.sizes.of(key, width) {
            let s = words.boundingRect(with: CGSize(width: width, height: 1_000_000), options: [.usesLineFragmentOrigin, .usesFontLeading])
            // A little over, so a line that just fits doesn't wrap.
            return CGSize(width: min(ceil(s.width) + 2, width), height: ceil(s.height))
        }
    }

    final class Helper: NSObject, NSTextViewDelegate {
        var ask: (@MainActor (String) -> Void)?
        var key = ""
        let sizes = TextSizes()
        private var picked = ""

        func textView(_ view: NSTextView, menu: NSMenu, for event: NSEvent, at charIndex: Int) -> NSMenu? {
            let r = view.selectedRange()
            guard r.length > 0, ask != nil else { return menu }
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
