import SwiftUI

// Details beside the page (0.33): on iPad a date, a risk or an action opens in the panel at the side, so the page it's on stays in sight. On iPhone and Mac, and from
// anything that's already a sheet, it's a sheet as before.

/// What's in the panel.
@MainActor
final class BesidePage: ObservableObject {
    static let shared = BesidePage()
    struct Page: Identifiable { let id: UUID; let view: AnyView; let closed: () -> Void }
    @Published private(set) var page: Page?

    func show(_ id: UUID, _ view: AnyView, closed: @escaping () -> Void) {
        // One at a time: whatever was there lets go of its row.
        if let p = page, p.id != id { p.closed() }
        page = Page(id: id, view: view, closed: closed)
    }
    func close() { let p = page; page = nil; p?.closed() }
    func close(_ id: UUID) { if page?.id == id { page = nil } }
}

private struct CloseDetailKey: EnvironmentKey { static let defaultValue: (@MainActor () -> Void)? = nil }
private struct OpensBesideKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Closes what's in the panel. Nil anywhere else: `dismiss` does it.
    var closeDetail: (@MainActor () -> Void)? { get { self[CloseDetailKey.self] } set { self[CloseDetailKey.self] = newValue } }
    /// Whether there's a panel beside this page.
    var opensBeside: Bool { get { self[OpensBesideKey.self] } set { self[OpensBesideKey.self] = newValue } }
}

private struct DetailPage_: ViewModifier {
    @Binding var open: Bool
    /// Changes when something else is opened in its place.
    let key: String
    let detail: () -> AnyView
    @Environment(\.opensBeside) private var beside
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { open && !beside }, set: { if !$0 { open = false } })) { detail().sheetStyle() }
            .onChange(of: open ? key : "", initial: true) { _, now in
                guard beside else { return }
                if now.isEmpty { BesidePage.shared.close(id) } else { BesidePage.shared.show(id, detail()) { open = false } }
            }
            .onDisappear { if beside { BesidePage.shared.close(id) } }
    }
}

extension View {
    func detail<T: Identifiable, V: View>(item: Binding<T?>, @ViewBuilder _ view: @escaping (T) -> V) -> some View {
        modifier(DetailPage_(open: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }), key: item.wrappedValue.map { "\($0.id)" } ?? "") {
            if let t = item.wrappedValue { return AnyView(view(t)) } else { return AnyView(EmptyView()) }
        })
    }
    func detail<V: View>(isPresented: Binding<Bool>, @ViewBuilder _ view: @escaping () -> V) -> some View {
        modifier(DetailPage_(open: isPresented, key: "open") { AnyView(view()) })
    }
}

/// The panel itself, in place of a conversation.
struct BesidePanel: View {
    let page: BesidePage.Page
    var body: some View {
        page.view
            .environment(\.closeDetail, { @MainActor in BesidePage.shared.close() } as (@MainActor () -> Void)?)
            .environment(\.opensBeside, false)
            .id(page.id)
    }
}
