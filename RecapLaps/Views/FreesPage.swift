import SwiftUI

/// What one thing sets free (0.77, drawing 97): the steps after the user's own, the last one what it's all for.
struct FreesPage: View {
    let id: String
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let m = store.matter(id) {
                    VStack(alignment: .leading, spacing: 4) {
                        BigTitle("What it sets free", wide: wide)
                        Text(store.named(m.title)).font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    FreesChain(first: m.title, under: "You" + (m.minutes.map { ", \($0) \($0 == 1 ? "minute" : "minutes")" } ?? ""), steps: m.frees ?? [])
                    WordButton("Everything about it \u{203A}") { push(.matter(m.id)) }
                } else { Text("This isn\u{2019}t on Today any more.").font(Theme.Pic.answer).foregroundStyle(Theme.inkSecondary) }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 24).frame(maxWidth: 700, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().navigationTitle("").inlineTitle()
    }
}

/// The user's step filled, the others open, the end marked with a star: told apart by shape, not only by colour.
struct FreesChain: View {
    let first: String
    let under: String
    let steps: [Matter.Free]
    @EnvironmentObject private var store: MeetingStore
    @ScaledMetric(relativeTo: .headline) private var side: CGFloat = 26

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row(first, under, 0)
            ForEach(Array(steps.enumerated()), id: \.offset) { n, s in row(s.what, s.under, n + 1) }
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ title: String, _ detail: String, _ n: Int) -> some View {
        let end = n == steps.count && n > 0
        return HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(n == 0 ? Theme.name : end ? Theme.live : Theme.ground).overlay(Circle().strokeBorder(n == 0 ? Theme.name : end ? Theme.live : Theme.inkSecondary, lineWidth: 2))
                if end { Image(systemName: "star.fill").font(Theme.caption2).foregroundStyle(Theme.ground) } else if n == 0 { Circle().fill(Theme.ground).frame(width: side * 0.3, height: side * 0.3) }
            }
            .frame(width: side, height: side)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.named(title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if !detail.isEmpty { Text(detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.bottom, n == steps.count ? 0 : 20)
        .background(alignment: .topLeading) { if n < steps.count { Rectangle().fill(Theme.hairline).frame(width: 3).padding(.leading, side / 2 - 1.5).padding(.top, side / 2) } }
    }
}
