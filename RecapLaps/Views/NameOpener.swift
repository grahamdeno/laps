import SwiftUI

// Tap a name anywhere (0.76, drawing 85). iPhone: the next page. iPad and Mac: beside what's open. From a sheet: over it.

extension View {
    /// Where a tapped name goes from here on down.
    func opensNames(_ open: @escaping @MainActor (NameLinks.To) -> Void) -> some View {
        environment(\.openURL, OpenURLAction { url in
            guard let to = NameLinks.to(url) else { return .systemAction }
            MainActor.assumeIsolated { open(to) }
            return .handled
        })
    }
}

/// A team's name that opens the team, wherever one is shown by itself.
struct TeamLink: View {
    let name: String
    var font = Theme.Pic.subStrong
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button { if let u = NameLinks.url(.team(name)) { openURL(u) } } label: { Text(name).font(font).foregroundStyle(Theme.link).contentShape(Rectangle().inset(by: -12)) }
            .buttonStyle(.plain).accessibilityHint("Opens the team")
    }
}

/// The person or the team in a panel, with its own way back when one leads to another.
struct NamePanel: View {
    let first: NameLinks.To
    let close: () -> Void
    @State private var trail: [NameLinks.To] = []
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        let now = trail.last ?? first
        VStack(spacing: 0) {
            HStack {
                if !trail.isEmpty {
                    Button { trail.removeLast() } label: { Image(systemName: "chevron.left").font(Theme.icon).foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Back")
                }
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(Theme.icon).foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Close")
            }
            .padding(.horizontal, 8).padding(.top, 6)
            Group {
                switch now {
                case .person(let n): PersonView(name: n, beside: true)
                case .team(let n): AreaView(id: Subject.key(n), push: { AskAnywhere.shared.go = $0 }) { trail.append(.person($0)) }
                }
            }
            .id(now)
        }
        .background(Theme.surface.ignoresSafeArea())
        .opensNames { to in if to != now { trail.append(to) } }
        .environment(\.openPerson) { n in if NameLinks.To.person(n) != now { trail.append(.person(n)) } }
    }
}

/// In a sheet there's no page to go to: the person opens over it, and closing it comes back.
struct NamesOverSheet: ViewModifier {
    @State private var shown: NameLinks.To?
    @EnvironmentObject private var store: MeetingStore
    func body(content: Content) -> some View {
        content
            .opensNames { shown = $0 }
            .sheet(item: $shown) { to in
                NamePanel(first: to) { shown = nil }.environmentObject(store).presentationDetents([.large]).presentationBackground(Theme.ground).presentationCornerRadius(Theme.Radius.card)
                    #if os(macOS)
                    .frame(width: 440, height: 640)
                    #endif
            }
    }
}
