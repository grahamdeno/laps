import SwiftUI

/// Choosing a person (0.78): a page that scrolls and searches, in place of a menu of everyone that ran off the screen. Likely people first, with why.
struct WhoSheet: View {
    struct Likely: Identifiable { var name: String; var why: String; var id: String { KnowHow.plain(name) } }
    let title: String
    var likely: [Likely] = []
    /// The one it's with now.
    var now: String?
    var without: Set<String> = []
    var me: (() -> Void)?
    var nobody: (words: String, act: () -> Void)?
    let pick: (String) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var find = ""

    var body: some View {
        let q = find.trimmingCharacters(in: .whitespacesAndNewlines), first = Set(likely.map(\.id))
        let all = store.peopleBook().list(q).filter { e in !without.contains(KnowHow.plain(e.name)) && !store.isMe(e.name) && (!q.isEmpty || !first.contains(KnowHow.plain(e.name))) }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    PersonField("Find by name, role or team", text: $find).padding(.bottom, 14)
                    if q.isEmpty {
                        if !likely.isEmpty {
                            PicLabel("I\u{2019}D SAY").padding(.bottom, 4)
                            ForEach(Array(likely.enumerated()), id: \.element.id) { i, p in row(p.name, p.why, first: i == 0) { pick(p.name) } }
                            PicLabel("EVERYONE").padding(.top, 20).padding(.bottom, 4)
                        }
                        if let me { row(AppSettings.userName.isEmpty ? "Me" : AppSettings.userName, "You", first: true, act: me) }
                    }
                    ForEach(Array(all.enumerated()), id: \.element.id) { i, e in
                        row(e.name, [e.detail.isEmpty ? nil : e.detail, e.teamWords].compactMap { $0 }.joined(separator: ". "), first: i == 0 && (me == nil || !q.isEmpty)) { pick(e.name) }
                    }
                    if all.isEmpty, !q.isEmpty {
                        Text("Nobody by that name yet.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.vertical, 8)
                        Button("Add \(q) and choose them") { let n = store.addPeople([.init(name: PersonName.clean(q))]).first ?? q; done { pick(n) } }.buttonStyle(SmallButtonStyle(primary: true))
                    }
                    if q.isEmpty, now != nil, let nobody { Button(nobody.words) { done(nobody.act) }.font(Theme.Pic.button).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 52) }
                }
                .padding(20).frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .screenBackground().navigationTitle(title).inlineTitle()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    /// What comes next may be a page of its own, so this one goes first.
    private func done(_ act: @escaping () -> Void) {
        dismiss()
        Task { @MainActor in try? await Task.sleep(nanoseconds: 450_000_000); act() }
    }

    private func row(_ name: String, _ under: String, first: Bool, act: @escaping () -> Void) -> some View {
        let on = now.map { KnowHow.plain($0) == KnowHow.plain(name) } ?? false
        return Button { done(act) } label: {
            PicRow(title: GoesBy.shown(name), detail: under, first: first, mark: { PicFace(name: name).accessibilityHidden(true) }, end: {
                if on { Image(systemName: "checkmark").font(Theme.callout.weight(.bold)).foregroundStyle(Theme.link) }
            })
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A button that opens it.
struct WhoButton<Face: View>: View {
    let title: String
    var likely: [WhoSheet.Likely] = []
    var now: String?
    var without: Set<String> = []
    var me: (() -> Void)?
    var nobody: (words: String, act: () -> Void)?
    let pick: (String) -> Void
    @ViewBuilder let face: Face
    @EnvironmentObject private var store: MeetingStore
    @State private var open = false

    var body: some View {
        Button { open = true } label: { face }
            .sheet(isPresented: $open) { WhoSheet(title: title, likely: likely, now: now, without: without, me: me, nobody: nobody, pick: pick).environmentObject(store).sheetStyle() }
    }
}

extension MeetingStore {
    /// Who covers a risk's team, with why, best first.
    func likelyOwners(_ r: ProjectStatus.Item, in project: String) -> [WhoSheet.Likely] {
        guard let a = knowHow.area(for: r.text, tagged: r.area) else { return [] }
        return knowHow.whoToAsk(a, projects: [project]).map { .init(name: $0.name, why: $0.why) }
    }
}
