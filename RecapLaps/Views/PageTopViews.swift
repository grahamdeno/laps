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

/// The picture, its foot fading into the name.
struct PageTopBig: View {
    let top: PageTop
    private let side: CGFloat = 64

    var body: some View {
        VStack(spacing: -10) {
            picture.mask(LinearGradient(stops: [.init(color: .black, location: 0.6), .init(color: .black.opacity(0.1), location: 0.9)], startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
            VStack(spacing: 1) {
                Text(top.name).font(Theme.Pic.plain.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.center)
                Text(top.words).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            }
            .padding(.horizontal, 18).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1))
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 18).padding(.top, 4)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(top.name), \(top.words)").accessibilityAddTraits(.isHeader)
    }

    private var picture: some View {
        ZStack {
            Circle().fill(Theme.button)
            KindMark(kind: top.kind, size: 30, color: Theme.onButton).offset(y: -6)
        }
        .frame(width: side, height: side)
    }
}

/// Beside the back button, once the page has gone up.
struct PageTopSmall: View {
    let top: PageTop
    var body: some View {
        HStack(spacing: 9) {
            KindMark(kind: top.kind, size: 22)
            VStack(alignment: .leading, spacing: 0) {
                Text(top.name).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).lineLimit(1)
                Text(top.words).font(Theme.caption).foregroundStyle(Theme.inkSecondary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(top.name), \(top.words)")
    }
}
