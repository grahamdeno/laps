import SwiftUI

/// A page opened from a page, by value (0.73). On the Mac a link that holds its page is pushed outside the path the sidebar clears, so the sidebar lit up and
/// the page stayed. Beside the sidebar it goes on the path; in a sheet or on iPhone it's an ordinary link.
struct ShownPage: Hashable {
    let id = UUID()
    let view: AnyView
    static func == (a: ShownPage, b: ShownPage) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

extension EnvironmentValues {
    /// This stack takes `ShownPage`. Off in every sheet (`sheetStyle`).
    @Entry var takesPages = false
}

struct PageLink<Page: View, Label: View>: View {
    @ViewBuilder var page: () -> Page
    @ViewBuilder var label: () -> Label
    @Environment(\.takesPages) private var takes
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        if takes { NavigationLink(value: ShownPage(view: AnyView(page().environmentObject(store))), label: label) } else { NavigationLink { page() } label: { label() } }
    }
}
