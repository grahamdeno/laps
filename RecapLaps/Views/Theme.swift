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
    /// The four voices, as lines (0.31): on the dark screens, and only there.
    static let voices: [Color] = [Color(red: 1, green: 0.435, blue: 0.769), Color(red: 1, green: 0.863, blue: 0.945), Color(red: 0.835, green: 0.353, blue: 0.639), Color(red: 1, green: 0.608, blue: 0.835)]
    /// White in light and dark, on the yellow notice.
    static var onButtonAlways: Color { Color.white }
    static var outline: Color { c("Outline") }
    /// Words and marks that lead somewhere: plum in light, pink in dark.
    static var link: Color { c("Link") }
    /// Behind a row of choices, and the place you're in on iPad.
    static var track: Color { c("Track") }
    static var selected: Color { c("Selected") }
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
        static let big = Font.custom("Geist-Bold", size: 31, relativeTo: .title)
        static let bigWide = Font.custom("Geist-Bold", size: 36, relativeTo: .title)
        static let bigLive = Font.custom("Geist-Bold", size: 42, relativeTo: .title)
        /// A card's question, or a name that stands alone.
        static let question = Font.custom("Geist-Bold", size: 24, relativeTo: .title2)
        static let text = Font.custom("Geist-SemiBold", size: 17, relativeTo: .body)
        static let plain = Font.custom("Geist-Regular", size: 17, relativeTo: .body)
        static let sub = Font.custom("Geist-Regular", size: 15, relativeTo: .subheadline)
        /// Today's open item, a meeting's name on the day's line, and its time.
        static let item = Font.custom("Geist-Bold", size: 20, relativeTo: .title3)
        static let meet = Font.custom("Geist-Bold", size: 18, relativeTo: .body)
        static let time = Font.custom("Geist-Bold", size: 16, relativeTo: .callout)
        static let soft = Font.custom("Geist-Regular", size: 16, relativeTo: .callout)
        static let subStrong = Font.custom("Geist-SemiBold", size: 15, relativeTo: .subheadline)
        static let button = Font.custom("Geist-SemiBold", size: 16, relativeTo: .callout)
        static let buttonWide = Font.custom("Geist-SemiBold", size: 18, relativeTo: .body)
        /// The one sentence under a project's line, and an answer.
        static let say = Font.custom("Geist-SemiBold", size: 19, relativeTo: .body)
        static let answer = Font.custom("Geist-Regular", size: 19, relativeTo: .body)
        /// Words to send to someone.
        static let mail = Font.custom("Geist-Regular", size: 18, relativeTo: .body)
        static let ask = Font.custom("Geist-SemiBold", size: 23, relativeTo: .title3)
        static let label = Font.custom("Geist-Bold", size: 13, relativeTo: .footnote)
        static let tab = Font.custom("Geist-SemiBold", size: 13, relativeTo: .caption)
        static let face = Font.custom("Geist-SemiBold", size: 14, relativeTo: .caption)
        /// Dates and words on a line, drawn at a fixed size so they keep their places.
        static let lineDate = Font.custom("Geist-SemiBold", fixedSize: 15)
        static let lineWord = Font.custom("Geist-Regular", fixedSize: 13)
        /// A drawing of who does what (0.32): fixed, so a name stays in its box.
        static let boxName = Font.custom("Geist-Bold", fixedSize: 15.5)
        static let boxWords = Font.custom("Geist-Regular", fixedSize: 13)
        static let boxLabel = Font.custom("Geist-Bold", fixedSize: 13)
        static let boxProject = Font.custom("Geist-Bold", fixedSize: 19)
    }
    static let cardRadius: CGFloat = Radius.card

    // Geist and Geist Mono (SIL Open Font License, bundled). Every size follows Dynamic Type.
    static func title() -> Font { .custom("Geist-Bold", size: 26, relativeTo: .title2) }
    static func heading() -> Font { .custom("Geist-SemiBold", size: 17, relativeTo: .headline) }
    /// Section labels ("SUMMARY", "TOPICS IN THIS MEETING"). Geist, like everything else (0.5: was Geist Mono).
    static func label() -> Font { .custom("Geist-SemiBold", size: 12, relativeTo: .caption) }
    /// Large numbers, like the 4-digit pairing code. Geist with even-width digits.
    static func code(_ size: CGFloat) -> Font { .custom("Geist-Bold", size: size, relativeTo: .largeTitle).monospacedDigit() }
    /// SF Symbols: two sizes, so icons line up across screens.
    static let icon = Font.system(.body)
    static let iconLarge = Font.system(.title3)
    static let body = Font.custom("Geist-Regular", size: 17, relativeTo: .body)
    static let callout = Font.custom("Geist-Regular", size: 16, relativeTo: .callout)
    static let subheadline = Font.custom("Geist-Regular", size: 15, relativeTo: .subheadline)
    static let caption = Font.custom("Geist-Medium", size: 12, relativeTo: .caption)
    static let caption2 = Font.custom("Geist-Medium", size: 11, relativeTo: .caption2)
    static let lapButton = Font.custom("Geist-Bold", size: 20, relativeTo: .title3)
    /// The first line of an Understand brief.
    static let briefLead = Font.custom("Geist-SemiBold", size: 20, relativeTo: .title3)
    /// The headline of a Catch up brief.
    static let briefHeadline = Font.custom("Geist-Bold", size: 24, relativeTo: .title2)
}

extension Theme {
    /// The styles text to read comes in, for SwiftUI and for the system's text view (0.28, `ReadingText`).
    enum Reading: String {
        case title, heading, briefLead, briefHeadline, body, callout, subheadline, subheadlineStrong, caption
        /// The live brief (0.31): what to say, and the larger sizes on iPad and Mac.
        case say, whatWide, howWide, standsWide, sayWide
        /// Someone's own words in an answer.
        case quote

        var font: Font {
            switch self {
            case .title: return Theme.title()
            case .heading: return Theme.heading()
            case .briefLead: return Theme.briefLead
            case .briefHeadline: return Theme.briefHeadline
            case .body: return Theme.body
            case .callout: return Theme.callout
            case .subheadline: return Theme.subheadline
            case .subheadlineStrong: return Theme.subheadline.weight(.semibold)
            case .caption: return Theme.caption
            case .say: return .custom("Geist-SemiBold", size: 18, relativeTo: .body)
            case .whatWide: return .custom("Geist-Bold", size: 31, relativeTo: .title2)
            case .howWide: return .custom("Geist-Regular", size: 19, relativeTo: .body)
            case .quote: return Theme.Pic.mail
            case .standsWide: return .custom("Geist-SemiBold", size: 19, relativeTo: .body)
            case .sayWide: return .custom("Geist-SemiBold", size: 21, relativeTo: .body)
            }
        }

        private var name: String {
            switch self {
            case .title, .briefHeadline, .whatWide: return "Geist-Bold"
            case .heading, .briefLead, .subheadlineStrong, .say, .standsWide, .sayWide: return "Geist-SemiBold"
            case .caption: return "Geist-Medium"
            default: return "Geist-Regular"
            }
        }

        private var points: CGFloat {
            switch self {
            case .title: return 26
            case .briefHeadline: return 24
            case .briefLead: return 20
            case .heading, .body: return 17
            case .callout: return 16
            case .subheadline, .subheadlineStrong: return 15
            case .caption: return 12
            case .say, .quote: return 18
            case .whatWide: return 31
            case .howWide, .standsWide: return 19
            case .sayWide: return 21
            }
        }

        #if os(iOS)
        func face(strong: Bool = false) -> UIFont {
            let base = UIFont(name: strong && name == "Geist-Regular" ? "Geist-SemiBold" : name, size: points) ?? .systemFont(ofSize: points)
            let like: UIFont.TextStyle
            switch self {
            case .title, .briefHeadline, .whatWide: like = .title2
            case .briefLead: like = .title3
            case .heading: like = .headline
            case .body, .say, .quote, .howWide, .standsWide, .sayWide: like = .body
            case .callout: like = .callout
            case .subheadline, .subheadlineStrong: like = .subheadline
            case .caption: like = .caption1
            }
            return UIFontMetrics(forTextStyle: like).scaledFont(for: base)
        }
        #else
        func face(strong: Bool = false) -> NSFont {
            NSFont(name: strong && name == "Geist-Regular" ? "Geist-SemiBold" : name, size: points) ?? .systemFont(ofSize: points)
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
    /// The one section-label style: small capitals in Geist SemiBold (0.6.1: three styles became one).
    func sectionLabel() -> some View {
        font(Theme.Pic.label).foregroundStyle(Theme.inkSecondary).textCase(.uppercase)
    }

    /// The one sheet style: the app's ground and card corners, never the system's own (0.6.1).
    func sheetStyle() -> some View {
        environment(\.openPerson, nil).environment(\.closeDetail, nil).environment(\.opensBeside, false).modifier(AskFromSheet()).modifier(SheetUndo()).presentationBackground(Theme.ground).presentationCornerRadius(Theme.Radius.card)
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

/// The one main action on a screen.
/// A text button beside a primary one: raised fill, ink text, a hairline edge (0.8.4).
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.heading())
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    /// A button that can't be used yet looks it (0.15: "Move them" looked ready before an area was chosen).
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.heading())
            .foregroundStyle(Theme.onButton)
            .padding(.horizontal, 22)
            .frame(minHeight: 56)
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
