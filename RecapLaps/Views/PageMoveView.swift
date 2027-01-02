import SwiftUI

/// The top of a page (0.84): where it stands, the one line that was said, the next move. In the same order on every kind of page.
struct PageMoveView: View {
    let move: PageMove
    /// Opens everything the page knows, to read and to change.
    var details: (() -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                if let s = move.standing { standing(s) }
                if !move.head.isEmpty { Text(store.named(move.head)).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader) }
                if !move.stand.isEmpty { Text(store.named(move.stand)).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            }
            if let s = move.said { said(s) }
            ForEach(move.shown) { part($0) }
            if !move.draft.isEmpty { DraftWords(words: move.draft) }
            if let m = move.main { WideButton(m.title, m.go) }
            if !move.ask.isEmpty { Text(store.named(move.ask)).font(Theme.Pic.say).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).padding(.top, 4) }
            if !move.answers.isEmpty { FlowButtons { ForEach(move.answers) { a in Button(a.title, action: a.go).buttonStyle(SmallButtonStyle(primary: false)) } } }
            if !move.small.isEmpty { FlowButtons { ForEach(move.small) { a in Button(a.title, action: a.go).buttonStyle(SmallButtonStyle(primary: false)) } } }
            ForEach(move.shownAfter) { part($0) }
            if let details { ShowDetails(go: details) }
        }
        .frame(maxWidth: 720, alignment: .leading)
    }

    private func standing(_ s: PageMove.Standing) -> some View {
        HStack(spacing: 7) {
            Image(systemName: s.level == .warn ? "triangle.fill" : s.level == .fine ? "circle.fill" : "questionmark").font(Theme.caption).accessibilityHidden(true)
            Text(s.words).font(Theme.Pic.subStrong)
        }
        .foregroundStyle(s.level == .warn ? Theme.warning : Theme.ink)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func said(_ s: PageMove.Said) -> some View {
        let words = HStack(spacing: 12) {
            Rectangle().fill(Theme.link).frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text("\u{201C}\(s.words)\u{201D}").font(Theme.Pic.plain).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                if !s.by.isEmpty { Text(s.by).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if s.open != nil { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true) }
        }
        .fixedSize(horizontal: false, vertical: true).contentShape(Rectangle())
        if let go = s.open { Button(action: go) { words }.buttonStyle(.plain).accessibilityHint("Opens what was said") } else { words }
    }

    private func part(_ p: PageMove.Part) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(p.title).font(Theme.Pic.text).foregroundStyle(Theme.ink).padding(.bottom, 7).accessibilityAddTraits(.isHeader)
            ForEach(p.lines) { l in
                Rectangle().fill(Theme.hairline).frame(height: 1)
                line(l)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder private func line(_ l: PageMove.Line) -> some View {
        let words = VStack(alignment: .leading, spacing: 2) {
            (Text(l.title) + (l.was.isEmpty ? Text("") : Text(" ") + Text(l.was).strikethrough().foregroundColor(Theme.inkSecondary)) + (l.now.isEmpty ? Text("") : Text(" ") + Text(l.now).bold()))
                .font(Theme.Pic.plain).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
            if !l.detail.isEmpty { Text(store.named(l.detail)).font(Theme.Pic.sub).foregroundStyle(l.warn ? Theme.warning : Theme.inkSecondary).multilineTextAlignment(.leading) }
        }
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: 10) {
            if let go = l.open {
                Button(action: go) {
                    HStack(spacing: 10) { words; if l.act == nil { Image(systemName: "chevron.right").font(Theme.icon).foregroundStyle(Theme.link).accessibilityHidden(true) } }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else { words }
            if let a = l.act { Button(a.title, action: a.go).buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("\(a.title): \(l.title)") }
        }
        .frame(minHeight: 48).padding(.vertical, 4)
    }
}

/// The last line on every page (drawing 121).
struct ShowDetails: View {
    let go: () -> Void
    var body: some View {
        Button(action: go) {
            VStack(spacing: 0) {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                HStack { Text("Show details").font(Theme.Pic.button); Spacer(); Image(systemName: "chevron.right").font(Theme.icon).accessibilityHidden(true) }.frame(minHeight: 50)
            }
            .foregroundStyle(Theme.link).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.top, 10).accessibilityHint("Everything about this, to read and to change")
    }
}
