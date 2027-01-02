import SwiftUI

// A page and its conversation (0.82, drawing 102, approved by the product owner 2027-01-01). On iPhone the page comes first and what's said about it goes on under it, by the page's own name;
// there's no sheet. iPad and Mac keep the conversation beside the page. It's one conversation underneath (0.75): each page shows its own part, and nothing new is saved.

/// The page over its conversation.
struct PageAbove {
    var name: String
    /// A place's first page: it has no back button, so its name is drawn here.
    var root: Bool
    /// True once something was said here, so the page can make itself shorter.
    var content: (Bool) -> AnyView
    /// What it is, with its picture (0.83).
    var top: PageTop? = nil
}

/// Where a page is scrolled to, in the few steps anything needs: kept small, so scrolling doesn't draw the page again.
struct TalkSpot: Equatable {
    /// Its own title has gone up.
    var named = false
    /// Two thumb swipes or more from the top, and from the end.
    var farDown = false
    var farUp = false

    /// A thumb swipe moves about three fifths of the screen.
    static let swipes: CGFloat = 1.2
    static func at(offset: CGFloat, content: CGFloat, height: CGFloat) -> TalkSpot {
        guard height > 0 else { return TalkSpot() }
        return TalkSpot(named: offset > 56, farDown: offset >= height * swipes, farUp: content - height - offset >= height * swipes)
    }
}

struct TalkSpotWatch: ViewModifier {
    @Binding var spot: TalkSpot
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: TalkSpot.self) { g in
            TalkSpot.at(offset: g.contentOffset.y + g.contentInsets.top, content: g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom, height: g.containerSize.height)
        } action: { _, now in withAnimation(.easeOut(duration: 0.15)) { spot = now } }
    }
}

private struct TalkAboutKey: EnvironmentKey { static let defaultValue: AskAbout? = nil }
extension EnvironmentValues {
    /// iPhone: what this page's conversation is about.
    var talkAbout: AskAbout? { get { self[TalkAboutKey.self] } set { self[TalkAboutKey.self] = newValue } }
}

private struct PageTopKey: EnvironmentKey { static let defaultValue: PageTop? = nil }
extension EnvironmentValues {
    /// What the top of the page says it is, on every device.
    var pageTop: PageTop? { get { self[PageTopKey.self] } set { self[PageTopKey.self] = newValue } }
}

/// In place of a page's own ScrollView. Where the page has no conversation of its own, it's just that.
struct TalkScroll<Page: View>: View {
    @ViewBuilder let page: (Bool) -> Page
    @Environment(\.talkAbout) private var about
    @Environment(\.pageTop) private var pageTop
    @EnvironmentObject private var store: MeetingStore
    @State private var spot = TalkSpot()

    var body: some View {
        if let about, let s = about.subject {
            let id = TodayThread.id()
            DiscussionView(under: PageAbove(name: s.title, root: about.place != nil && about.place != "People", content: { AnyView(page($0)) }, top: about.top), about: about, discussion: store.discussions.first { $0.id == id } ?? Discussion(id: id)).id(s.key)
        } else {
            ScrollViewReader { proxy in ScrollView { VStack(spacing: 0) { if let top = pageTop, top.big { PageTopBig(top: top).padding(.top, 8) }; page(false) } }.modifier(ShowsWhatChanged(proxy: proxy)) }
                // iPad: its name is in the bar only once the picture has gone up (0.84); before, both showed.
                .modifier(TalkSpotWatch(spot: $spot))
                #if os(iOS)
                .toolbar { if let top = pageTop, top.big, spot.named { ToolbarItem(placement: .principal) { AsWideAsItNeeds(most: 260) { PageTopSmall(top: top) } } } }
                #endif
        }
    }
}
