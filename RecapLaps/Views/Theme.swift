import SwiftUI

/// The app's look: Smoke and platinum, light and dark (Onyx and champagne removed).
enum Palette {
    static let prefix = "Smoke"
}

/// Jonas design: smoke and platinum. Quiet, flat, no glow.
enum Theme {
    private static func c(_ name: String) -> Color { Color(Palette.prefix + name) }
    static var ground: Color { c("Ground") }
    static var surface: Color { c("Surface") }
    static var surfaceRaised: Color { c("SurfaceRaised") }
    static var hairline: Color { c("Hairline") }
    static var ink: Color { c("Ink") }
    static var inkSecondary: Color { c("InkSecondary") }
    static var inkFaint: Color { c("InkFaint") }
    static var accent: Color { c("Accent") }
    static var accentText: Color { c("AccentText") }
    /// Good news, done and listening: blue, not green, so red-green colour blindness never hides which is which from `warning` (0.15).
    static var live: Color { c("Live") }
    /// Risks (0.9.2): Not ROAMed or likely and high impact (red), Owned (yellow), Mitigated (blue), Accepted or not
    /// scored (grey). Fills and dots only; words beside them carry the meaning, so colour is never the only signal.
    static var riskRed: Color { c("RiskRed") }
    static var riskYellow: Color { c("RiskYellow") }
    static var riskBlue: Color { c("RiskBlue") }
    static var riskGrey: Color { c("RiskGrey") }
    static var onAccent: Color { c("OnAccent") }
    /// Thin lines, progress, badges and switches: plum in light, platinum in dark (plum is near-invisible on the
    /// dark ground, 1.2:1). From 0.5.
    static var line: Color { c("Line") }
    /// The platinum edge around plum buttons in dark mode (clear in light). From 0.5.
    static var rail: Color { c("Rail") }
    /// Dims the screen behind a list that rises over it (never blurs).
    static var scrim: Color { Color.black.opacity(0.45) }
    /// Switches: the system green, which reads as "on" in light and dark (platinum looked off in dark, 0.6.1).
    static var switchOn: Color { link }
    static var warning: Color { c("Warning") }
    /// The Undo notice, and only that: yellow, so it's seen from anywhere on the screen, with dark words in light and dark (0.12.2).
    static var notice: Color { c("Notice") }
    static var onNotice: Color { c("OnNotice") }

    // The approved picture (0.31, "Jonas, the whole app"): filled buttons are plum in light and white in dark, the others an outline.
    static var button: Color { c("Button") }
    static var onButton: Color { c("OnButton") }
    /// The four voices, as lines (0.31). Deep on light, since 0.57: they were made for dark and washed out.
    static var voices: [Color] { [waveRose, waveEdge, c("VoiceLow"), c("VoiceHigh")] }
    /// White in light and dark, on the yellow notice.
    static var onButtonAlways: Color { Color.white }
    static var outline: Color { c("Outline") }
    /// Words and marks that lead somewhere: plum in light, pink in dark.
    static var link: Color { c("Link") }
    /// People's names inside a sentence, bold as well (0.62).
    static var name: Color { c("Name") }
    /// Behind a row of choices, and the place you're in on iPad.
    static var track: Color { c("Track") }
    static var selected: Color { c("Selected") }
    /// Behind the one thing to push, on Projects, and nothing else (0.56).
    static var push: Color { c("Push") }
    /// The bar beside a question to ask or words somebody said.
    static var pink: Color { c("Pink") }

    /// The icon's wave, only in `JonasWave` (0.9.7). Decoration: never text, never the only signal.
    static var waveEdge: Color { c("WaveEdge") }
    static var waveRose: Color { c("WaveRose") }
    static var wavePoint: Color { c("WavePoint") }

    /// Three corner sizes only (0.5 design system). Never write a number for a corner.
    enum Radius {
        /// Chips, small buttons, thumbnails.
        static let small: CGFloat = 10
        /// A box to tick, and the Undo notice.
        static let box: CGFloat = 7
        static let notice: CGFloat = 18
        /// Rows, boxes, fields, banners.
        static let control: CGFloat = 14
        /// Cards, the button bar, main buttons, sheets.
        static let card: CGFloat = 20
        /// The bar to ask in, round at one line.
        static let bar: CGFloat = 27
    }
    /// The picture's sizes, by what they're for (0.31). Every one follows Dynamic Type.
    enum Pic {
        static let big = sf(.title, .bold)
        static let bigWide = sf(.largeTitle, .bold)
        static let bigLive = sf(.largeTitle, .bold)
        /// A card's question, or a name that stands alone.
        static let question = sf(.title2, .bold)
        static let text = sf(.headline, .semibold)
        static let plain = sf(.body, .regular)
        static let sub = sf(.subheadline, .regular)
        /// Today's open item, a meeting's name on the day's line, and its time.
        static let item = sf(.title3, .bold)
        static let meet = sf(.headline, .bold)
        static let time = sf(.callout, .bold)
        static let soft = sf(.callout, .regular)
        static let subStrong = sf(.subheadline, .semibold)
        static let button = sf(.callout, .semibold)
        static let buttonWide = sf(.headline, .semibold)
        /// The one sentence under a project's line, and an answer.
        static let say = sf(.title3, .semibold)
        static let answer = sf(.body, .regular)
        /// Words to send to someone.
        static let mail = sf(.body, .regular)
        static let ask = sf(.title2, .semibold)
        static let label = sf(.footnote, .bold)
        static let tab = sf(.caption, .semibold)
        static let face = sf(.footnote, .semibold)
        /// Dates and words on a line, drawn at a fixed size so they keep their places.
        static let lineDate = Font.system(size: 15, weight: .semibold)
        static let lineWord = Font.system(size: 13, weight: .regular)
        /// A drawing of who does what (0.32): fixed, so a name stays in its box.
        static let boxName = Font.system(size: 15.5, weight: .bold)
        static let boxWords = Font.system(size: 13, weight: .regular)
        static let boxLabel = Font.system(size: 13, weight: .bold)
        static let boxProject = Font.system(size: 19, weight: .bold)
    }
    static let cardRadius: CGFloat = Radius.card

    /// Apple's own typeface at Apple's own text styles, so there's one set of sizes and every one follows Dynamic Type (0.34; Geist before). On the Mac the
    /// styles are smaller than this layout was drawn for, so the iPhone and iPad sizes are used there.
    static func sf(_ style: Font.TextStyle, _ weight: Font.Weight) -> Font {
        #if os(macOS)
        return .system(size: points(style), weight: weight)
        #else
        return .system(style, weight: weight)
        #endif
    }
    static func points(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        default: return 17
        }
    }

    static func title() -> Font { sf(.title, .bold) }
    static func heading() -> Font { sf(.headline, .semibold) }
    /// Section labels ("SUMMARY", "TOPICS IN THIS MEETING").
    static func label() -> Font { sf(.footnote, .semibold) }
    /// Large numbers, like the 4-digit pairing code, with even-width digits.
    static func code(_ size: CGFloat) -> Font { .system(size: size, weight: .bold).monospacedDigit() }
    /// SF Symbols: two sizes, so icons line up across screens.
    static let icon = Font.system(.body)
    static let iconLarge = Font.system(.title3)
    static let body = sf(.body, .regular)
    static let callout = sf(.callout, .regular)
    static let subheadline = sf(.subheadline, .regular)
    static let caption = sf(.footnote, .medium)
    static let caption2 = sf(.caption, .medium)
    static let lapButton = sf(.title3, .bold)
    /// The first line of an Understand brief.
    static let briefLead = sf(.title3, .semibold)
    /// The headline of a Catch up brief.
    static let briefHeadline = sf(.title2, .bold)
}

extension Theme {
    /// The styles text to read comes in, for SwiftUI and for the system's text view (0.28, `ReadingText`).
    enum Reading: String {
        case title, heading, briefLead, briefHeadline, body, callout, subheadline, subheadlineStrong, caption
        /// The live brief (0.31): what to say, and the larger sizes on iPad and Mac.
        case say, whatWide, howWide, standsWide, sayWide
        /// Someone's own words in an answer.
        case quote
        /// A section's name, inside text that's selected across sections (0.51).
        case label

        /// Each one is a text style and a weight, the same for SwiftUI and the system's text view.
        private var style: Font.TextStyle {
            switch self {
            case .title, .whatWide: return .title
            case .briefHeadline: return .title2
            case .briefLead, .say, .standsWide, .howWide, .sayWide: return .title3
            case .heading: return .headline
            case .body, .quote: return .body
            case .callout: return .callout
            case .subheadline, .subheadlineStrong: return .subheadline
            case .caption, .label: return .footnote
            }
        }

        private var weight: Font.Weight {
            switch self {
            case .title, .briefHeadline, .whatWide, .label: return .bold
            case .heading, .briefLead, .subheadlineStrong, .say, .standsWide, .sayWide: return .semibold
            case .caption: return .medium
            default: return .regular
            }
        }

        var font: Font { Theme.sf(style, weight) }

        #if os(iOS)
        func face(strong: Bool = false) -> UIFont {
            let w: UIFont.Weight = weight == .bold ? .bold : weight == .semibold || strong ? .semibold : weight == .medium ? .medium : .regular
            let like: UIFont.TextStyle
            switch style {
            case .title: like = .title1
            case .title2: like = .title2
            case .title3: like = .title3
            case .headline: like = .headline
            case .callout: like = .callout
            case .subheadline: like = .subheadline
            case .footnote: like = .footnote
            default: like = .body
            }
            return UIFontMetrics(forTextStyle: like).scaledFont(for: .systemFont(ofSize: Theme.points(style), weight: w))
        }
        #else
        func face(strong: Bool = false) -> NSFont {
            .systemFont(ofSize: Theme.points(style), weight: weight == .bold ? .bold : weight == .semibold || strong ? .semibold : weight == .medium ? .medium : .regular)
        }
        #endif

        var ascent: CGFloat { face().ascender }
    }
}

/// The screen background: flat ground color, no glow.
struct ScreenBackground: View {
    var body: some View {
        Theme.ground.ignoresSafeArea()
    }
}

extension View {
    /// The one section-label style: small capitals (0.6.1: three styles became one).
    func sectionLabel() -> some View {
        font(Theme.Pic.label).foregroundStyle(Theme.inkSecondary).textCase(.uppercase)
    }

    /// The one sheet style: the app's ground and card corners, never the system's own (0.6.1).
    func sheetStyle() -> some View {
        environment(\.openPerson, nil).environment(\.closeDetail, nil).environment(\.opensBeside, false).environment(\.takesPages, false).modifier(AskFromSheet()).modifier(NamesOverSheet()).modifier(SheetUndo()).presentationBackground(Theme.ground).presentationCornerRadius(Theme.Radius.card)
    }

    /// A platinum rail around a plum button, so it stands out on the dark ground.
    func platinumRail(cornerRadius: CGFloat) -> some View {
        overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(Theme.rail, lineWidth: 1))
    }

    func platinumRailCircle() -> some View {
        overlay(Circle().strokeBorder(Theme.rail, lineWidth: 1))
    }

    /// Fills the whole screen behind the content. The frame matters: a ScrollView with short content can size
    /// itself to that content, leaving bands of the window showing at the sides (0.8.1, Action items).
    func screenBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity).background(ScreenBackground())
    }

    /// A flat card with a thin edge.
    func glassCard(highlight: Color? = nil) -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(highlight ?? Theme.hairline, lineWidth: 1)
            )
    }
}

/// Apple's glass, for what floats over the page: the bar to ask in, the sidebar, a button in a bar (0.34). Never a card or text to read: those stay solid, so words are
/// as easy to read as before. Before iOS 26 it's the solid look.
struct Floating<S: InsettableShape>: ViewModifier {
    let shape: S
    var touch = true
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.glassEffect(touch ? .regular.interactive() : .regular, in: shape)
        } else {
            content.background(shape.fill(Theme.surface)).overlay(shape.strokeBorder(Theme.outline, lineWidth: 1.5))
        }
    }
}

extension View {
    func floating<S: InsettableShape>(_ shape: S, touch: Bool = true) -> some View { modifier(Floating(shape: shape, touch: touch)) }
}

/// The one main action on a screen.
/// A text button beside a primary one: raised fill, ink text, a hairline edge (0.8.4).
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.heading())
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .acrossOnTouch().frame(minHeight: PrimaryButtonStyle.height)
            .contentShape(Rectangle())
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

extension View {
    /// A big button's words: across the page under a thumb; on the Mac as wide as they are, since across a whole window it looked like a banner (0.85, his ask).
    @ViewBuilder func acrossOnTouch() -> some View {
        #if os(macOS)
        frame(minWidth: 130)
        #else
        frame(maxWidth: .infinity)
        #endif
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    /// How tall: less on the Mac, for a pointer.
    #if os(macOS)
    static let height: CGFloat = 42
    #else
    static let height: CGFloat = 56
    #endif
    /// A button that can't be used yet looks it (0.15: "Move them" looked ready before an area was chosen).
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.heading())
            .foregroundStyle(Theme.onButton)
            .padding(.horizontal, 22)
            .frame(minHeight: Self.height)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.button))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.8 : 1)
    }
}

/// "LAP 03 · 13:42" between laps in a thread.
struct LapDivider: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
            Text(text)
                .font(Theme.label())
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize()
            Rectangle().fill(Theme.hairline).frame(height: 0.5)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A phrase heard in the room (left), or one of the user's own notes (right).
struct Bubble: View {
    let text: String
    var draft: String = ""
    var speaker: String?
    var mine = false
    var live = false

    var body: some View {
        HStack {
            if mine { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: 2) {
                if let speaker {
                    Text(speaker).font(Theme.caption2.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                }
                (Text(text)
                 + Text(text.isEmpty || draft.isEmpty ? "" : " ")
                 + Text(draft).foregroundStyle(Theme.inkFaint))
                    .font(Theme.callout)
                    .foregroundStyle(mine ? Theme.onAccent : Theme.ink)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                UnevenRoundedRectangle(topLeadingRadius: 16,
                                       bottomLeadingRadius: mine ? 16 : 5,
                                       bottomTrailingRadius: mine ? 5 : 16,
                                       topTrailingRadius: 16,
                                       style: .continuous)
                    .fill(mine ? Theme.accent : Theme.surfaceRaised)
            )
            .overlay(
                UnevenRoundedRectangle(topLeadingRadius: 16,
                                       bottomLeadingRadius: mine ? 16 : 5,
                                       bottomTrailingRadius: mine ? 5 : 16,
                                       topTrailingRadius: 16,
                                       style: .continuous)
                    .stroke(live ? Theme.live : (mine ? Color.clear : Theme.hairline), lineWidth: live ? 1 : 0.5)
            )
            if !mine { Spacer(minLength: 40) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(mine ? "Your note: \(text)" : "\(speaker.map { "\($0): " } ?? "")\(text) \(draft)")
    }
}
