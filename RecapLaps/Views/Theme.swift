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
    static var live: Color { c("Live") }
    /// Risks (0.9.2): Not ROAMed or likely and high impact (red), Owned (yellow), Mitigated (green), Accepted or not
    /// scored (grey). Fills and dots only; words beside them carry the meaning, so colour is never the only signal.
    static var riskRed: Color { c("RiskRed") }
    static var riskYellow: Color { c("RiskYellow") }
    static var riskGreen: Color { c("RiskGreen") }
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
    static var switchOn: Color { Color.green }
    static var warning: Color { c("Warning") }

    /// The icon's wave, only in `JonasWave` (0.9.7). Decoration: never text, never the only signal.
    static var waveEdge: Color { c("WaveEdge") }
    static var waveRose: Color { c("WaveRose") }
    static var waveMauve: Color { c("WaveMauve") }
    static var wavePoint: Color { c("WavePoint") }

    /// Three corner sizes only (0.5 design system). Never write a number for a corner.
    enum Radius {
        /// Chips, small buttons, thumbnails.
        static let small: CGFloat = 10
        /// Rows, boxes, fields, banners.
        static let control: CGFloat = 14
        /// Cards, the button bar, main buttons, sheets.
        static let card: CGFloat = 18
    }
    static let cardRadius: CGFloat = Radius.card
    static let squareRadius: CGFloat = Radius.control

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

/// The screen background: flat ground color, no glow.
struct ScreenBackground: View {
    var body: some View {
        Theme.ground.ignoresSafeArea()
    }
}

extension View {
    /// The one section-label style: small capitals in Geist SemiBold (0.6.1: three styles became one).
    func sectionLabel() -> some View {
        font(Theme.label()).foregroundStyle(Theme.accentText).textCase(.uppercase)
    }

    /// The one sheet style: the app's ground and card corners, never the system's own (0.6.1).
    func sheetStyle() -> some View {
        presentationBackground(Theme.ground).presentationCornerRadius(Theme.Radius.card)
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

    /// A frosted card with a thin lilac edge.
    func glassCard(highlight: Color? = nil) -> some View {
        padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.surface.opacity(0.92))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(highlight ?? Theme.hairline, lineWidth: highlight == nil ? 0.5 : 1)
            )
    }
}

/// Rounded-square icon button, 44 points.
struct SquareButtonStyle: ButtonStyle {
    var filled = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.heading())
            .foregroundStyle(filled ? Theme.ground : Theme.ink)
            .frame(width: 44, height: 44)
            .background(
                RoundedRectangle(cornerRadius: Theme.squareRadius, style: .continuous)
                    .fill(filled ? Theme.ink : Theme.surfaceRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.squareRadius, style: .continuous)
                    .strokeBorder(filled ? Color.clear : Theme.hairline, lineWidth: 0.5)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// The one main action on a screen.
/// A text button beside a primary one: raised fill, ink text, a hairline edge (0.8.4).
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.heading())
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.heading())
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 22)
            .frame(minHeight: 52)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
            .platinumRail(cornerRadius: Theme.Radius.card)
            .opacity(configuration.isPressed ? 0.8 : 1)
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
