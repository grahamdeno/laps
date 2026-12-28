import SwiftUI

/// Who to tell, one line each (0.31, drawing approved 2026-12-27). A tap opens the words: over the list on iPhone, beside it on iPad and Mac. The user presses Send.
struct TellList: View {
    let people: [TellAfter.Person]
    /// The ones whose words were opened in Teams or Mail.
    @Binding var opened: Set<String>
    /// Leaves someone off; nothing is kept about it.
    var skip: ((String) -> Void)? = nil
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.colorScheme) private var scheme
    @State private var over: TellAfter.Person?
    @State private var picked: String?

    private var beside: TellAfter.Person? { people.first { $0.id == picked } ?? people.first { !opened.contains($0.id) } }

    var body: some View {
        HStack(alignment: .top, spacing: 26) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(people.enumerated()), id: \.element.id) { n, p in row(p, first: n == 0) }
            }
            .glassCard()
            if wide, let p = beside {
                TellPanel(tell: tell(p), beside: true, inPage: true) { picked = nil }.id(p.id).frame(maxWidth: 440)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            }
        }
        .sheet(item: $over) { p in
            TellPanel(tell: tell(p)) { over = nil }.environmentObject(store).presentationDetents([.height(430), .large]).presentationDragIndicator(.visible).sheetStyle()
                // As dark as the page it opens over.
                .preferredColorScheme(scheme == .dark ? .dark : nil)
        }
    }

    private func tell(_ p: TellAfter.Person) -> Tell {
        var t = p.tell
        t.done = { opened.insert(p.id); picked = nil }
        return t
    }

    private func row(_ p: TellAfter.Person, first: Bool) -> some View {
        PicRow(title: Tell.first(p.who), detail: p.why, first: first) { PicFace(name: p.who) } end: {
            if opened.contains(p.id) {
                HStack(spacing: 6) { Pic(.check, 18, color: Theme.inkSecondary); Text("Opened").font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary) }.fixedSize()
            } else {
                Button(TellWay.byTeams(p.who) ? "Teams" : "Mail") { if wide { picked = p.id } else { over = p } }
                    .buttonStyle(SmallButtonStyle(primary: false, compact: true)).fixedSize().accessibilityLabel("Tell \(p.who): \(p.why)")
                if let skip {
                    Button("Skip") { withAnimation(.easeOut(duration: 0.2)) { skip(p.id) } }.buttonStyle(.plain).font(Theme.Pic.subStrong).foregroundStyle(Theme.inkSecondary).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        .accessibilityLabel("Don\u{2019}t tell \(p.who)")
                }
            }
        }
    }

    static func title(_ n: Int) -> String { n == 0 ? "Everyone\u{2019}s been told" : n == 1 ? "1 person to tell" : "\(n) people to tell" }
}

/// The ones put off to Today.
struct TellLaterPage: View {
    let wide: Bool
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var later = TellLater.shared
    @Environment(\.dismiss) private var dismiss
    @State private var opened: Set<String> = []
    @State private var list: [TellAfter.Person] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: wide ? 16 : 14) {
                BigTitle(TellList.title(list.filter { !opened.contains($0.id) }.count), wide: wide)
                if !list.isEmpty { TellList(people: list, opened: $opened, skip: { id in later.remove(id); list.removeAll { $0.id == id } }, wide: wide) }
                Button { later.clear(); dismiss() } label: { Text("Done").frame(maxWidth: wide ? 200 : .infinity) }.buttonStyle(PrimaryButtonStyle())
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .navigationTitle("").inlineTitle()
        .onAppear { if list.isEmpty { list = later.people } }
        .onChange(of: opened) { _, now in for id in now { later.remove(id) } }
    }
}
