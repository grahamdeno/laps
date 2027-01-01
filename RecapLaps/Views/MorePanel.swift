import SwiftUI

// The ••• in a meeting (0.67, drawing 80, approved 2026-12-30): a page instead of a menu, sorted by what the user is trying to do. A menu was drawn again whenever a new
// place in the talk was marked, and jumped back to its top under the finger. On iPhone it rises over the meeting; on iPad and Mac it takes the place of the briefs so
// far, so the brief and the notes stay in sight.

enum MorePage: String {
    case add, talking, project, back, earlier, topics, words, open, questions, later, cue, wrap
    var title: String {
        switch self {
        case .add: return "Add a photo or file"
        case .talking: return "Who\u{2019}s talking"
        case .project: return "What this is about"
        case .back: return "Go back further"
        case .earlier: return "Earlier briefs"
        case .topics: return "Topics"
        case .words: return "Every word"
        case .open: return "Still open"
        case .questions: return "My questions"
        case .later: return "Save for later"
        case .cue: return "When to tap me"
        case .wrap: return "Wrap-up"
        }
    }
}

struct MoreTile: Identifiable { let title: String; let symbol: String; var count = 0; var flagged = false; let go: () -> Void; var id: String { title } }
struct MoreRow: Identifiable { let title: String; let value: String; var flagged = false; let go: () -> Void; var id: String { title } }
struct MoreCell: Identifiable { let title: String; var count: Int?; let go: () -> Void; var id: String { title } }
struct MoreGroup: Identifiable { let title: String; let cells: [MoreCell]; var id: String { title } }

struct MorePanel<Page: View>: View {
    let title: String
    let under: String
    let tiles: [MoreTile]
    let about: [MoreRow]
    let groups: [MoreGroup]
    @Binding var page: MorePage?
    let close: () -> Void
    @ViewBuilder let content: (MorePage) -> Page
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let page {
                HStack {
                    Button { self.page = nil } label: { HStack(spacing: 5) { Image(systemName: "chevron.left").font(Theme.icon.weight(.semibold)); Text("Back") } }.buttonStyle(SmallButtonStyle(primary: false, compact: true))
                    Spacer()
                    done
                }
                .padding(.bottom, 10)
                Text(page.title).font(Theme.Pic.big).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader).padding(.bottom, 8)
                content(page).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(Theme.Pic.big).foregroundStyle(Theme.ink).lineLimit(2).accessibilityAddTraits(.isHeader)
                        Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    done
                }
                .padding(.bottom, 12)
                ScrollView { all }.scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var done: some View { Button("Done", action: close).buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize() }

    private var all: some View {
        VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9, alignment: .top), count: type.isAccessibilitySize ? 2 : 4), spacing: 9) { ForEach(tiles) { tile($0) } }
            label("ABOUT THIS MEETING")
            ForEach(about) { row($0) }
            ForEach(groups.filter { !$0.cells.isEmpty }) { g in
                label(g.title)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 9, alignment: .top), count: type.isAccessibilitySize ? 1 : 2), spacing: 9) { ForEach(g.cells) { cell($0) } }
            }
        }
        .padding(.bottom, 12)
    }

    private func label(_ t: String) -> some View { PicLabel(t).padding(.top, 16).padding(.bottom, 6).accessibilityAddTraits(.isHeader) }

    private func tile(_ t: MoreTile) -> some View {
        Button(action: t.go) {
            VStack(spacing: 6) {
                Image(systemName: t.symbol).font(Theme.iconLarge).foregroundStyle(Theme.link).frame(height: 26)
                Text(t.title).font(Theme.Pic.tab).foregroundStyle(Theme.ink).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 80).background(shape.fill(Theme.surface)).overlay(shape.strokeBorder(Theme.outline, lineWidth: 1))
            .overlay(alignment: .topTrailing) { if t.flagged { mark } else if t.count > 0 { Text("\(t.count)").font(Theme.Pic.tab).foregroundStyle(Theme.link).padding(8) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(t.title + (t.count > 0 ? ", \(t.count) waiting for the next brief" : "") + (t.flagged ? ", has a question for you" : ""))
    }

    private func row(_ r: MoreRow) -> some View {
        Button(action: r.go) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text(r.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                    if r.flagged { mark.padding(0) }
                    Text(r.value).font(Theme.Pic.plain).foregroundStyle(r.flagged ? Theme.link : Theme.inkSecondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .trailing)
                    Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true)
                }
                .frame(minHeight: 47)
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }

    private func cell(_ c: MoreCell) -> some View {
        Button(action: c.go) {
            HStack(spacing: 6) {
                Text(c.title).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                if let n = c.count { Text("\(n)").font(Theme.Pic.subStrong).foregroundStyle(Theme.link) } else { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true) }
            }
            .padding(.horizontal, 13).padding(.vertical, 8).frame(maxWidth: .infinity, minHeight: 50).background(shape.fill(Theme.surface)).overlay(shape.strokeBorder(Theme.outline, lineWidth: 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous) }
    private var mark: some View { Circle().fill(Theme.pink).frame(width: 11, height: 11).padding(7).accessibilityHidden(true) }
}

/// A plain list of things to tap, in the panel.
struct MoreList: View {
    struct Line: Identifiable { let id: String; let title: String; var detail = ""; var on = false; let go: () -> Void }
    var intro = ""
    let lines: [Line]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !intro.isEmpty { Text(intro).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.bottom, 6) }
                ForEach(lines) { l in
                    Button(action: l.go) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                                if !l.detail.isEmpty { Text(l.detail).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                            }
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            if l.on { Image(systemName: "checkmark").font(Theme.icon.weight(.semibold)).foregroundStyle(Theme.link).accessibilityHidden(true) }
                        }
                        .padding(.vertical, 9).frame(minHeight: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(l.on ? .isSelected : [])
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// What's been said: since the last brief, or all of it.
struct EveryWord<All: View>: View {
    let since: String
    var draft = ""
    var engine = ""
    @ViewBuilder let all: () -> All
    @State private var whole = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PicSegments(choices: ["Since your brief", "Whole meeting"], picked: Binding(get: { whole ? "Whole meeting" : "Since your brief" }, set: { whole = $0 == "Whole meeting" }))
            if whole { all() } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ReadingText(since.isEmpty ? "Nothing heard since the last brief." : since, .body, color: since.isEmpty ? Theme.inkSecondary : Theme.ink)
                        if !draft.isEmpty { Text(draft).font(Theme.body).foregroundStyle(Theme.inkSecondary) }
                        if !engine.isEmpty { Text(engine).font(Theme.caption2).foregroundStyle(Theme.inkSecondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
