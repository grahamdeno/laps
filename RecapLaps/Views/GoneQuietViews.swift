import SwiftUI

// "What can we close?", first part (0.59, drawing 55): what nobody has said for a while, by meeting. Set aside, never marked done.

/// The meetings with something quiet in them, each ticked until the user takes the tick off. Says so when nothing is.
struct GoneQuietPart: View {
    let quiet: GoneQuiet
    var wide = false
    @Binding var off: Set<GoneQuiet.Ref>
    @Binding var days: Int
    /// The meeting shown beside it (iPad and Mac).
    var beside: String?
    let open: (GoneQuiet.Group) -> Void
    let openKept: () -> Void
    let done: (Int) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var older = false

    var body: some View {
        let n = quiet.count, on = quiet.groups.flatMap(\.things).filter { !off.contains($0.ref) }
        BigTitle(n == 0 ? "Nothing has gone quiet" : n == 1 ? "1 thing has gone quiet" : "\(n) things have gone quiet", wide: wide)
        if n > 0 { Text("Nobody has said \(n == 1 ? "it" : "them") for a while. \(n == 1 ? "It" : "They") may not be needed any more.").font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
        HStack(spacing: 10) {
            Text("Not said in").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            Menu {
                Picker("Not said in", selection: $days) { ForEach(GoneQuiet.choices, id: \.self) { Text("\($0) days").tag($0) } }
            } label: {
                HStack(spacing: 5) { Text("\(days) days"); Image(systemName: "chevron.down").imageScale(.small) }
                    .font(Theme.Pic.subStrong).foregroundStyle(Theme.link).padding(.horizontal, 14).frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            }
            .accessibilityLabel("Not said in \(days) days")
        }
        if n > 0 {
            let shown = older || quiet.groups.count <= 4 ? quiet.groups : Array(quiet.groups.prefix(3)), rest = Array(quiet.groups.dropFirst(shown.count))
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, g in row(g, first: i == 0) }
                if !rest.isEmpty {
                    let all = GoneQuiet.Group(id: "older", title: "\(rest.count) older meetings", at: .distantPast, things: rest.flatMap(\.things))
                    line(all.title, all.counts, all.things, first: false) { withAnimation { older = true } }.accessibilityHint("Shows each meeting")
                }
                Button(on.count == n ? "Set aside all \(n)" : on.count == 1 ? "Set aside 1" : "Set aside \(on.count)") { store.setAside(on); done(on.count) }
                    .buttonStyle(SmallButtonStyle(primary: true)).disabled(on.isEmpty)
            }
            .glassCard()
        }
        if !quiet.kept.isEmpty {
            Button(action: openKept) {
                PicRow(title: quiet.kept.count == 1 ? "1 is quiet, but I kept it open" : "\(quiet.kept.count) are quiet, but I kept them open", detail: "A date ahead, something waits on it, or a serious risk") { EmptyView() } end: { chevron }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).glassCard()
        }
    }

    private var chevron: some View { Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary) }

    private func row(_ g: GoneQuiet.Group, first: Bool) -> some View {
        line(g.title + (g.at == .distantPast ? "" : ", " + g.at.formatted(.dateTime.month(.abbreviated).day())), g.counts, g.things, first: first) { open(g) }
            .background(beside == g.id ? RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.selected).padding(-6) : nil)
    }

    /// The box ticks the whole meeting; the rest of the row opens it.
    private func line(_ title: String, _ detail: String, _ things: [GoneQuiet.Thing], first: Bool, _ tap: @escaping () -> Void) -> some View {
        let refs = Set(things.map(\.ref)), left = refs.subtracting(off).count
        return VStack(spacing: 0) {
            if !first { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, 9) }
            HStack(spacing: 4) {
                Button { if left > 0 { off.formUnion(refs) } else { off.subtract(refs) } } label: { PicBox(done: left > 0).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(.plain).padding(.leading, -8)
                    .accessibilityLabel(title).accessibilityValue(left == 0 ? "Left open" : left == refs.count ? "Ticked" : "\(left) of \(refs.count) ticked").accessibilityHint(left > 0 ? "Leaves them all open" : "Ticks them all")
                Button(action: tap) {
                    PicRow(title: title, detail: left == refs.count || left == 0 ? detail : detail + ". \(left) ticked") { EmptyView() } end: { chevron }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// One meeting's quiet things, each with a tick.
struct QuietMeeting: View {
    let group: GoneQuiet.Group
    var wide = false
    @Binding var off: Set<GoneQuiet.Ref>
    let done: (Int) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        let on = group.things.filter { !off.contains($0.ref) }
        VStack(alignment: .leading, spacing: 14) {
            BigTitle(group.title + (group.at == .distantPast ? "" : ", " + group.at.formatted(.dateTime.month(.wide).day())), wide: false)
            Text("Untick anything you still need.").font(Theme.Pic.plain).foregroundStyle(Theme.ink)
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(group.things.enumerated()), id: \.element.id) { i, t in
                    let ticked = !off.contains(t.ref)
                    Button { if ticked { off.insert(t.ref) } else { off.remove(t.ref) } } label: {
                        PicRow(title: QuietWords.title(t), detail: QuietWords.detail(t), first: i == 0) { PicBox(done: ticked) } end: { EmptyView() }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(ticked ? .isSelected : []).accessibilityHint(ticked ? "Leaves it open" : "Sets it aside with the others")
                }
            }
            .glassCard()
            FlowButtons {
                Button(on.count == 1 ? "Set aside this one" : "Set aside these \(on.count)") { store.setAside(on); done(on.count) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(on.isEmpty)
                if let id = group.things.first?.meeting, store.meeting(id) != nil {
                    NavigationLink(value: HomeView.Route.meeting(id)) { Text("See the meeting") }.buttonStyle(SmallButtonStyle(primary: false))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum QuietWords {
    static func title(_ t: GoneQuiet.Thing) -> String { t.kind == .risk ? "Risk: \(t.text)" : t.text }
    static func detail(_ t: GoneQuiet.Thing) -> String {
        let last = "Last said \(t.last.formatted(.dateTime.month(.abbreviated).day()))"
        switch t.kind {
        case .action: return "Action" + (t.who.isEmpty ? "" : ", \(t.who)") + ". " + last
        case .question: return "Question" + (t.who.isEmpty ? "" : " on \(t.who)") + ". " + last
        case .date: return "Date on \(t.who). " + last
        case .risk: return "\(t.who). " + last
        }
    }
}

/// Quiet, and still open: why, and a way to set one aside anyway.
struct QuietKept: View {
    let things: [GoneQuiet.Thing]
    @EnvironmentObject private var store: MeetingStore
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            BigTitle(things.isEmpty ? "None left" : "Quiet, but still open")
            if !things.isEmpty {
                Text("Nobody has said these lately. I still wouldn\u{2019}t close them.").font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(things.enumerated()), id: \.element.id) { i, t in
                        PicRow(title: QuietWords.title(t), detail: t.keep ?? "", first: i == 0) { EmptyView() } end: {
                            Button("Set aside") { store.setAside([t]) }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44).accessibilityLabel("Set aside \(t.text)")
                        }
                    }
                }
                .glassCard()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Everything set aside, to bring any of it back.
struct SetAsideList: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var find = ""
    var body: some View {
        let all = store.thingsAside, shown = find.isEmpty ? all : all.filter { ($0.text + " " + $0.who).localizedCaseInsensitiveContains(find) }
        VStack(alignment: .leading, spacing: 14) {
            BigTitle(all.isEmpty ? "Nothing is set aside" : "Set aside, \(all.count)")
            Text("If a meeting brings one up again, it comes back by itself.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            if all.count > 12 {
                TextField("Find one", text: $find).textFieldStyle(.plain).font(Theme.Pic.plain).padding(.horizontal, 15).frame(minHeight: 50)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            }
            if !shown.isEmpty {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, t in
                        PicRow(title: QuietWords.title(t), detail: QuietWords.detail(t), first: i == 0) { EmptyView() } end: {
                            Button("Bring back") { store.bringBack([t.ref]) }.font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44).accessibilityLabel("Bring back \(t.text)")
                        }
                    }
                }
                .glassCard()
            } else if !find.isEmpty { Text("None match.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
