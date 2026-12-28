import SwiftUI

/// A menu that stays put while the meeting goes on (0.35). Words arrive every second and draw the page again; an open menu drawn again jumps back to its top, under the
/// finger. This one is drawn again only when `key`, what its items depend on, changes.
struct CalmMenu<Items: View, Face: View>: View, Equatable {
    let key: [String]
    @ViewBuilder let items: () -> Items
    @ViewBuilder let face: () -> Face

    nonisolated static func == (a: Self, b: Self) -> Bool { a.key == b.key }

    var body: some View {
        Menu(content: items, label: face).menuOrder(.fixed)
    }
}
