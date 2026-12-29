import SwiftUI

/// One brief (0.31: the one style). It explains the topic itself, biggest and first, so someone new to it can add something now; then where it
/// stands, what to say or ask, and the words being used. Anything asked of the reader comes before all of it. Nothing is behind a More.
struct BriefView: View {
    let data: BriefData
    /// iPad and Mac.
    var wide = false
    /// Tapping a term opens it (live screen); nil shows terms as plain text.
    var onTerm: ((BriefData.Term) -> Void)? = nil
    /// "Answer" for a question the user asked (0.4).
    var leadLabel: String = "What this is"
    /// Great or off, at the end of the first label's line (while recording; the saved meeting has them under each brief).
    var thumbs: QuickThumbs? = nil

    var body: some View {
        let lead = data.lead
        VStack(alignment: .leading, spacing: wide ? 15 : 13) {
            if let asked = data.askedOfYou {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Asked of you").font(Theme.Pic.label).tracking(0.26).textCase(.uppercase).foregroundStyle(Theme.warning)
                    ReadingText(asked, wide ? .sayWide : .say)
                }
                .padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.warning, lineWidth: 1.5))
                .accessibilityElement(children: .combine)
            }
            section(leadLabel, thumbs: thumbs) {
                // One text from here down (0.51), so a selection runs across the sections.
                ReadingDoc(reading(lead))
            }
            // While recording each word is a button, so those stay on their own.
            if !data.terms.isEmpty, onTerm != nil {
                section("Words they\u{2019}re using") {
                    ForEach(Array(data.terms.enumerated()), id: \.offset) { _, t in term(t) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func reading(_ lead: (what: String, how: String)) -> [ReadingPart] {
        let gap: CGFloat = wide ? 15 : 13
        var p: [ReadingPart] = [.init(lead.what, wide ? .whatWide : .briefHeadline), .init(lead.how, wide ? .howWide : .callout, before: 5)]
        if !data.stands.isEmpty { p += [.label("Where it stands", before: gap), .init(data.stands, wide ? .standsWide : .heading, before: 5)] }
        let say = data.toSay
        if !say.isEmpty {
            p.append(.label("You could say or ask", before: gap))
            for (i, s) in say.enumerated() { p.append(.init(s, wide ? .sayWide : .say, before: i == 0 ? 5 : 8, bar: true)) }
        }
        if onTerm == nil, !data.terms.isEmpty {
            p.append(.label("Words they\u{2019}re using", before: gap))
            for t in data.terms { p.append(.init(t.term + ": ", wide ? .heading : .subheadlineStrong, tail: t.meaning, before: 5)) }
        }
        return p
    }

    @ViewBuilder private func term(_ t: BriefData.Term) -> some View {
        let line = (Text(t.term + ": ").font(wide ? Theme.Pic.text : Theme.Pic.subStrong).foregroundColor(Theme.ink)
                    + Text(t.meaning).font(wide ? Theme.Pic.plain : Theme.Pic.sub).foregroundColor(Theme.inkSecondary)).multilineTextAlignment(.leading)
        if let onTerm {
            Button { onTerm(t) } label: { line.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle().inset(by: -6)) }
                .buttonStyle(.plain).accessibilityHint("Opens it, to check or save what it means")
        } else { line }
    }

    private func section<C: View>(_ title: String, thumbs: QuickThumbs? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 0) {
                Text(title).sectionLabel().tracking(0.26)
                if let thumbs {
                    Spacer(minLength: 8)
                    // 44 pt to tap, without making the line any taller.
                    thumbs.padding(.vertical, -14).padding(.trailing, -8)
                }
            }
            .zIndex(1)
            content()
        }
        .accessibilityElement(children: .contain)
    }
}

extension BriefData {
    /// What it is, in its first sentence, and how it works, in the rest.
    var lead: (what: String, how: String) {
        let t = what.trimmingCharacters(in: .whitespacesAndNewlines)
        var from = t.startIndex
        while let r = t.range(of: ". ", range: from..<t.endIndex) {
            // Not after "e.g." or an initial: the next word starts a sentence, and what came before is long enough to be one.
            if t[r.upperBound...].first?.isUppercase == true, t.distance(from: t.startIndex, to: r.lowerBound) >= 12 {
                return (String(t[..<r.lowerBound]) + ".", String(t[r.upperBound...]))
            }
            from = r.upperBound
        }
        return (t, "")
    }

    /// How to add something now; without any, the questions the brief suggests.
    var toSay: [String] { value.isEmpty ? Array((questions ?? [worthAsking].compactMap { $0 }).prefix(2)) : value }
}

extension BriefData.Term: Identifiable {
    var id: String { term.lowercased() }
}

/// One term from a brief: what it means and whether the glossary has it right. Nothing to decide.
struct TermSheet: View {
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    let term: BriefData.Term

    private var saved: GlossaryTerm? { store.glossary.first { $0.id == term.term.lowercased() } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(term.term).font(Theme.title()).foregroundStyle(Theme.ink)
                    Text(saved?.meaning ?? term.meaning).font(Theme.body).foregroundStyle(Theme.ink)
                    if let s = saved, s.meaning.lowercased() != term.meaning.lowercased() {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("In this brief").sectionLabel()
                            Text(term.meaning).font(Theme.callout).foregroundStyle(Theme.ink)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                    }
                    Text(saved == nil ? "Not in your glossary yet." : "Saved to your glossary, so later briefs use this meaning.")
                        .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    if let s = saved {
                        NavigationLink { TermEditView(original: s).environmentObject(store) } label: {
                            Text("Wrong meaning? Fix it").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    } else {
                        Button {
                            store.addTerms([GlossaryTerm(term: term.term, meaning: term.meaning, checked: true)])
                        } label: {
                            Text("Save to my glossary").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                    }
                }
                .padding(20)
            }
            .screenBackground()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Lays chips out in rows that wrap.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, width: CGFloat = 0
        for v in subviews {
            let size = v.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: min(width, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let size = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
