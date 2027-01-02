import SwiftUI

// What's at the top of a page (0.83, drawings 106 and 107, approved by the product owner 2027-01-01): a round picture with the name under it, and one small line once that has gone up.

/// The icon for a kind of thing.
struct KindMark: View {
    let kind: ThingKind
    var size: CGFloat = 22
    var color: Color = Theme.link
    var body: some View {
        PicShape(words: kind.lines)
            .stroke(color, style: StrokeStyle(lineWidth: 1.9 * size / 24, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// A round picture, its foot fading into the name under it.
struct PicturedName<Picture: View>: View {
    let name: String
    let words: String
    @ViewBuilder let picture: Picture

    var body: some View {
        VStack(spacing: -10) {
            picture.frame(width: 64, height: 64).clipShape(Circle())
                .mask(LinearGradient(stops: [.init(color: .black, location: 0.6), .init(color: .black.opacity(0.1), location: 0.9)], startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
            VStack(spacing: 1) {
                Text(name).font(Theme.Pic.plain.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(3).multilineTextAlignment(.center)
                if !words.isEmpty { Text(words).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .padding(.horizontal, 18).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1))
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(words.isEmpty ? name : "\(name), \(words)").accessibilityAddTraits(.isHeader)
    }
}

/// The top of a thing's own page. A person shows their photo, or initials.
struct PageTopBig: View {
    let top: PageTop
    var body: some View {
        PicturedName(name: top.name, words: top.words) {
            if let p = top.person { PicFace(name: p, large: true) } else {
                ZStack {
                    Circle().fill(Theme.button)
                    if let s = top.symbol { Image(systemName: s).font(Theme.iconLarge).foregroundStyle(Theme.onButton).offset(y: -6) } else { KindMark(kind: top.kind, size: 30, color: Theme.onButton).offset(y: -6) }
                }
                .environment(\.colorScheme, .light)
            }
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 18).padding(.top, 4)
    }
}

/// Beside the back button, once the page has gone up.
struct PageTopSmall: View {
    let top: PageTop
    var body: some View {
        HStack(spacing: 9) {
            if let s = top.symbol { Image(systemName: s).font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true) } else { KindMark(kind: top.kind, size: 22) }
            VStack(alignment: .leading, spacing: 0) {
                Text(top.name).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).lineLimit(1)
                if !top.words.isEmpty { Text(top.words).font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(1) }
            }
        }
        .padding(.trailing, 8)   // the bar's own edge is tight on this side
        .accessibilityElement(children: .ignore).accessibilityLabel(top.words.isEmpty ? top.name : "\(top.name), \(top.words)")
    }
}

/// As wide as its words, up to a limit, whatever it's offered. A navigation bar squeezes a name to nothing otherwise.
struct AsWideAsItNeeds: Layout {
    var most: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let wide = min(v.sizeThatFits(.unspecified).width, most)
        return CGSize(width: wide, height: v.sizeThatFits(ProposedViewSize(width: wide, height: nil)).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// Today's picture: the app's own wave, moving while Jonas listens, thinks or talks. The same in light and dark, as on the icon.
struct TodayPicture: View {
    var mood: JonasWave.Mood = .resting
    var loudness: @MainActor () -> Double = { 0 }
    var body: some View {
        ZStack {
            // Plum in dark too, as on the icon.
            Circle().fill(Theme.button).environment(\.colorScheme, .light)
            JonasWave(mood: mood, loudness: loudness).environment(\.colorScheme, .dark).frame(width: 64, height: 44).offset(y: -4)
        }
    }
}

/// What a question could be about: one, to say yes to, or a few to pick from (drawing 105).
struct MaybeCards: View {
    let list: [ThingRef]
    let pick: (ThingRef) -> Void
    let none: () -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(list, id: \.self) { r in
                if list.count == 1 { card(r) } else { Button { pick(r) } label: { card(r) }.buttonStyle(.plain).accessibilityHint("It\u{2019}s about this one") }
            }
            if list.count == 1, let r = list.first {
                FlowButtons {
                    Button("Yes") { pick(r) }.buttonStyle(SmallButtonStyle(primary: true))
                    Button("No, something else", action: none).buttonStyle(SmallButtonStyle(primary: false))
                }
            } else { WordButton("Something else", none) }
        }
    }

    private func card(_ r: ThingRef) -> some View {
        HStack(alignment: .top, spacing: 12) {
            KindMark(kind: store.top(r)?.kind ?? .action, size: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(store.thingName(r)?.title ?? "").font(Theme.Pic.text).foregroundStyle(Theme.ink)
                Text(store.thingLine(r)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .glassCard().contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}
