import SwiftUI

/// Which brief mode the user reads. Stored with @AppStorage("briefMode").
enum BriefMode: String {
    case understand
    case catchUp = "catchup"
}

/// One brief, in Understand or Catch up mode. Sections without content are left out.
struct BriefView: View {
    let data: BriefData
    let mode: BriefMode
    /// Tapping a term opens it (live screen); nil shows terms as plain text.
    var onTerm: ((BriefData.Term) -> Void)? = nil
    /// "Answer" for a question the user asked (0.4).
    var leadLabel: String = "What this is"
    /// Save a "How you can add value" line for later (0.9.2): it joins the project's Still open list.
    var onSave: ((String) -> Void)? = nil
    var saved: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if mode == .understand { understand } else { catchUp }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private var understand: some View {
        section(leadLabel) {
            Text(data.what).font(Theme.briefLead).foregroundStyle(Theme.ink)
        }
        if !data.stands.isEmpty {
            section("Where it stands") { Text(data.stands).font(Theme.body).foregroundStyle(Theme.ink) }
        }
        if let asked = data.askedOfYou { highlight("Asked of you") { Text(asked).font(Theme.body) } }
        if !data.value.isEmpty {
            highlight("How you can add value") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(data.value.enumerated()), id: \.offset) { i, v in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(i + 1).").font(Theme.body.weight(.semibold)).foregroundStyle(Theme.accentText)
                            Text(v).font(Theme.body)
                            if let onSave {
                                Spacer(minLength: 4)
                                let isSaved = saved.contains(v)
                                Button { onSave(v) } label: {
                                    Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                                        .font(Theme.callout).foregroundStyle(Theme.accentText)
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(isSaved ? "Saved for later" : "Save for later")
                                .accessibilityHint("Keeps it on the project's Still open list")
                            }
                        }
                    }
                }
            }
        }
        if !data.terms.isEmpty, let onTerm {
            // Live screen: terms as chips; a tap shows the meaning, so the explanation gets the room (0.4).
            FlowLayout(spacing: 6) {
                Text("Terms").sectionLabel()
                    .frame(minHeight: 32)
                ForEach(Array(data.terms.enumerated()), id: \.offset) { _, t in
                    Button { onTerm(t) } label: {
                        Text(t.term)
                            .font(Theme.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 32)
                            .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(t.term): \(t.meaning)")
                    .accessibilityHint("Opens the term.")
                }
            }
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
        } else if !data.terms.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(data.terms.enumerated()), id: \.offset) { _, t in
                    let line = (Text(t.term).font(Theme.subheadline.weight(.semibold)).foregroundColor(Theme.ink)
                                + Text(": \(t.meaning)").font(Theme.subheadline).foregroundColor(Theme.inkSecondary))
                    if let onTerm {
                        Button { onTerm(t) } label: {
                            (line + Text("  More").font(Theme.subheadline.weight(.semibold)).foregroundColor(Theme.accentText))
                                .multilineTextAlignment(.leading)
                                .frame(minHeight: 32, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the term.")
                    } else {
                        line
                    }
                }
            }
            .padding(.top, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
        }
    }

    @ViewBuilder
    private var catchUp: some View {
        Text(data.headline).font(Theme.briefHeadline).foregroundStyle(Theme.ink)
        if !data.facts.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(Array(data.facts.enumerated()), id: \.offset) { _, f in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(f.label).font(Theme.caption2).foregroundStyle(Theme.inkSecondary)
                        Text(f.value).font(Theme.subheadline).foregroundStyle(Theme.ink)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.small).fill(Theme.surfaceRaised))
                    .accessibilityElement(children: .combine)
                }
            }
        }
        if !data.why.isEmpty {
            section("Why it matters") { Text(data.why).font(Theme.body).foregroundStyle(Theme.ink) }
        }
        if let asked = data.askedOfYou { highlight("Asked of you") { Text(asked).font(Theme.body) } }
        if let q = data.worthAsking {
            section("Worth asking") { Text(q).font(Theme.body).foregroundStyle(Theme.ink) }
        }
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).sectionLabel()
            content()
        }
        .accessibilityElement(children: .combine)
    }

    private func highlight<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).sectionLabel()
            content().foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.line.opacity(0.10)))
        .accessibilityElement(children: .combine)
    }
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
