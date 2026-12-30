import SwiftUI

// The decision log of a series or a project (0.55, drawing 47, approved 2026-12-29). Kinds, then the decisions with who and why; one opened shows what was said and what it replaced. Every change is one Undo.

struct DecisionLogPage: View {
    let kind: MeetingLibrary.Kind
    let name: String
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var sorter = DecisionSorter.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shown: Pick = .all
    @State private var picked: DecisionNote.Ref?
    @State private var opened: LoggedDecision?
    @State private var copied = false
    @State private var width: CGFloat = 0

    enum Pick: Hashable { case all, kind(DecisionKind), replaced, waiting }

    private var meetings: [Meeting] { store.shelfMeetings(kind, name) }
    private var all: [LoggedDecision] { store.once("log\(kind.rawValue)|\(name)") { DecisionLog.entries(meetings).filter { $0.kind != .not } } }
    private var roomy: Bool { wide && width >= 760 && !typeSize.isAccessibilitySize }

    private func list(_ p: Pick, _ all: [LoggedDecision]) -> [LoggedDecision] {
        switch p {
        case .all: return all.filter { $0.kind != .small && $0.kind != nil }
        case .kind(let k): return all.filter { $0.kind == k }
        case .replaced: return all.filter { !$0.stands }
        case .waiting: return all.filter { $0.kind == nil }
        }
    }
    private func title(_ p: Pick) -> String { switch p { case .all: return "All that stand"; case .kind(let k): return k.title; case .replaced: return "Replaced"; case .waiting: return "Not sorted yet" } }
    private func count(_ p: Pick, _ all: [LoggedDecision]) -> Int { let l = list(p, all); return p == .replaced ? l.count : l.filter(\.stands).count }
    private func picks(_ all: [LoggedDecision]) -> [Pick] {
        [.all] + DecisionKind.shown.map(Pick.kind).filter { !list($0, all).isEmpty } + [.replaced, .kind(.small), .waiting].filter { !list($0, all).isEmpty }
    }

    var body: some View {
        let all = all
        Group {
            if roomy {
                HStack(alignment: .top, spacing: 26) {
                    if picked == nil { kinds(all).frame(width: 260) }
                    ScrollView { page(all).padding(.vertical, 16) }.frame(maxWidth: .infinity)
                    if let r = picked, let d = all.first(where: { $0.ref == r }) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack { Spacer(); Button("Close") { withAnimation(.easeOut(duration: 0.2)) { picked = nil } }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }
                                DecisionDetail(d: d, meetings: meetings, push: push)
                            }
                            .padding(.vertical, 16)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 28)
            } else { ScrollView { page(all).padding(.horizontal, wide ? 28 : 18).padding(.vertical, 12) } }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .screenBackground().navigationTitle("").inlineTitle()
        .task { await sorter.sort(meetings.map(\.id), store: store) }
        .sheet(item: $opened) { d in
            ScrollView { DecisionDetail(d: self.all.first { $0.ref == d.ref } ?? d, meetings: meetings) { r in opened = nil; push(r) }.padding(18) }
                .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).environmentObject(store).sheetStyle()
        }
    }

    private func kinds(_ all: [LoggedDecision]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(picks(all), id: \.self) { p in
                    Button { shown = p } label: {
                        HStack { Text(title(p)).font(Theme.Pic.text).foregroundStyle(Theme.ink).multilineTextAlignment(.leading); Spacer(minLength: 6); Text("\(count(p, all))").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                            .padding(.horizontal, 12).frame(minHeight: 46)
                            .background { if shown == p { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.selected) } }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(shown == p ? .isSelected : [])
                }
            }
            .padding(.top, 72)
        }
    }

    @ViewBuilder private func page(_ all: [LoggedDecision]) -> some View {
        let of = list(shown, all)
        LazyVStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                BigTitle(wide ? "\(name) decision log" : "Decision log", wide: wide)
                Button(copied ? "Copied" : "Copy") {
                    if case .kind(let k) = shown { Platform.pasteboardString = DecisionLog.text(all, name: name, kind: k) } else { Platform.pasteboardString = DecisionLog.text(all, name: name) }
                    copied = true
                    Platform.announce("Copied")
                }
                .buttonStyle(SmallButtonStyle(primary: false, compact: true)).disabled(shown == .replaced || shown == .waiting).accessibilityHint("Copies the ones shown that stand, by kind")
            }
            if !wide { Text(name).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            if !roomy { chips(all) }
            sorting(all)
            if let old = all.first(where: { $0.ask != nil && $0.stands }), let new = all.first(where: { $0.ref == old.ask }), new.stands { both(old, new).padding(.vertical, 12) }
            if of.isEmpty, !sorter.working { Text(all.isEmpty ? "Nothing decided yet." : "None.").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary).padding(.vertical, 14) }
            if shown == .all {
                ForEach(DecisionKind.shown) { k in
                    let l = of.filter { $0.kind == k }
                    if !l.isEmpty { head(k.title); ForEach(l) { row($0) } }
                }
                let small = list(.kind(.small), all).count
                if small > 0, !roomy {
                    hair
                    Button { shown = .kind(.small) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) { Text("\(small) small \(small == 1 ? "call" : "calls")").font(Theme.Pic.text).foregroundStyle(Theme.ink); Text("One-time things").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.frame(maxWidth: .infinity, alignment: .leading)
                            Image(systemName: "chevron.right").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary).accessibilityHidden(true)
                        }
                        .padding(.vertical, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else if !of.isEmpty { head(title(shown)); ForEach(of) { row($0) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: shown) { copied = false }
    }

    private var hair: some View { Rectangle().fill(Theme.hairline).frame(height: 1) }
    private func head(_ t: String) -> some View { PicLabel(t.uppercased()).padding(.top, 18).padding(.bottom, 7).accessibilityAddTraits(.isHeader) }

    private func chips(_ all: [LoggedDecision]) -> some View {
        FlowLayout(spacing: 8) {
            let list = picks(all), most = 4
            ForEach(list.prefix(most), id: \.self) { chip($0, all) }
            if list.count > most {
                if !list.prefix(most).contains(shown) { chip(shown, all) }
                Menu { ForEach(list.dropFirst(most), id: \.self) { p in Button("\(title(p)), \(count(p, all))") { shown = p } } } label: { pill("More", false) }.menuOrder(.fixed).buttonStyle(.plain)
            }
        }
        .padding(.top, 12)
    }
    private func chip(_ p: Pick, _ all: [LoggedDecision]) -> some View {
        let t: String = { if case .kind(let k) = p { return k.short } else { return p == .all ? "All" : title(p) } }()
        return Button { shown = p } label: { pill(p == .all ? t : "\(t) \(count(p, all))", shown == p) }.buttonStyle(.plain).accessibilityLabel("\(title(p)), \(count(p, all))").accessibilityAddTraits(shown == p ? .isSelected : [])
    }
    private func pill(_ t: String, _ on: Bool) -> some View {
        Text(t).font(Theme.Pic.subStrong).foregroundStyle(on ? Theme.onButton : Theme.ink).padding(.horizontal, 14).frame(minHeight: 40)
            .background(Capsule().fill(on ? Theme.button : Theme.surface)).overlay(Capsule().strokeBorder(Theme.outline, lineWidth: on ? 0 : 1)).contentShape(Rectangle().inset(by: -2))
    }

    @ViewBuilder private func sorting(_ all: [LoggedDecision]) -> some View {
        let open = all.filter { $0.kind == nil }.count
        if sorter.working {
            HStack(spacing: 9) { ProgressView().tint(Theme.accentText); Text("Sorting \(sorter.total) decisions, \(sorter.left) to go").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.padding(.top, 12).accessibilityElement(children: .combine)
        } else if let p = sorter.problem, open > 0 {
            HStack(spacing: 10) { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning); Button("Try again") { Task { await sorter.sort(meetings.map(\.id), store: store) } }.buttonStyle(SmallButtonStyle(primary: false, compact: true)) }.padding(.top, 12)
        }
    }

    private func row(_ d: LoggedDecision) -> some View {
        let on = picked == d.ref
        return VStack(alignment: .leading, spacing: 0) {
            hair
            Button { if roomy { withAnimation(.easeOut(duration: 0.2)) { picked = d.ref } } else { opened = d } } label: {
                DecisionRow(d: d).padding(.vertical, 11).padding(.horizontal, on ? 10 : 0)
                    .background { if on { RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.selected) } }.padding(.horizontal, on ? -10 : 0).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityHint("Shows what was said, and what you can change")
        }
    }

    /// Jonas isn't sure: asked once.
    private func both(_ old: LoggedDecision, _ new: LoggedDecision) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PicLabel("DO BOTH STAND?")
            ForEach([old, new]) { d in
                VStack(alignment: .leading, spacing: 2) { Text(d.text).font(Theme.Pic.item).foregroundStyle(Theme.ink); Text(DecisionLog.line(d)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.fixedSize(horizontal: false, vertical: true)
            }
            FlowButtons {
                Button("The new one stands") { store.settleBoth(old, new, .new) }.buttonStyle(SmallButtonStyle(primary: true))
                Button("Both stand") { store.settleBoth(old, new, .both) }.buttonStyle(SmallButtonStyle(primary: false))
                Button("The old one stands") { store.settleBoth(old, new, .old) }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).glassCard()
    }
}

struct DecisionRow: View {
    let d: LoggedDecision
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(d.text).font(Theme.Pic.text).strikethrough(!d.stands).foregroundStyle(d.stands ? Theme.ink : Theme.inkSecondary)
            Text(DecisionLog.line(d)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            if let r = d.replacedBy { Text("Replaced \(DecisionLog.day(r.date))").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
            else if d.isOver { Text("No longer true").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
            else if !d.changed.isEmpty { Text("Changed \(d.changed)").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One decision: what was said, what it replaced, and how to fix it.
struct DecisionDetail: View {
    let d: LoggedDecision
    let meetings: [Meeting]
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var rewording = false
    @State private var typed = ""

    var body: some View {
        let m = store.meeting(d.ref.meeting), heard = m.map { HeardContext.window($0, heard: d.original, before: 1, after: 1) }
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                if let k = d.kind { PicLabel(k.title.uppercased()) }
                Text(d.text).font(Theme.Pic.question).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader)
                Text([d.who, DecisionLog.day(d.date), d.meeting].filter { !$0.isEmpty }.joined(separator: ", ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                if !d.why.isEmpty { Text(MeetingBrief.ended(d.why)).font(Theme.Pic.plain).foregroundStyle(Theme.ink) }
                if !d.changed.isEmpty { Text("Changed \(d.changed)").font(Theme.Pic.subStrong).foregroundStyle(Theme.warning) }
            }
            if let heard, heard.found {
                part("WHAT WAS SAID") {
                    ForEach(heard.lines) { l in
                        VStack(alignment: .leading, spacing: 1) {
                            if !l.speakers.isEmpty { Text(l.speakers.joined(separator: ", ")).font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
                            ReadingText(l.text, .body, color: l.isHeard ? Theme.ink : Theme.inkSecondary)
                        }
                    }
                }
            }
            if let r = d.replacedBy { part("REPLACED BY") { other(r) } }
            if !d.replaced.isEmpty { part(d.replaced.count == 1 ? "IT REPLACED" : "THESE WERE REPLACED") { ForEach(Array(d.replaced.enumerated()), id: \.offset) { other($0.element) } } }
            FlowButtons {
                Button("Change the words") { typed = d.original; rewording = true }.buttonStyle(SmallButtonStyle(primary: false))
                Menu("Another kind") { ForEach(DecisionKind.shown + [.small]) { k in Button { store.setKind(d, k) } label: { if d.kind == k { Label(k.title, systemImage: "checkmark") } else { Text(k.title) } } } }
                    .menuOrder(.fixed).menuStyle(.button).buttonStyle(SmallButtonStyle(primary: false))
                if d.stands { Button("No longer true") { store.noLongerTrue(d.original, in: meetings) }.buttonStyle(SmallButtonStyle(primary: false)) }
                else { Button("It still stands") { store.standsAgain(d, in: meetings) }.buttonStyle(SmallButtonStyle(primary: false)) }
                Button("Open the meeting") { LookedFor.words[d.ref.meeting] = d.original; push(.meeting(d.ref.meeting)) }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Not a decision") { store.setKind(d, .not) }.buttonStyle(SmallButtonStyle(primary: false))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .alert("Change the words", isPresented: $rewording) {
            TextField("What was decided", text: $typed, axis: .vertical)
            Button("Save") { store.reword(decision: d.original, to: typed, in: meetings) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func part<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View { VStack(alignment: .leading, spacing: 6) { PicLabel(t); c() } }
    private func other(_ o: LoggedDecision.Other) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(o.text).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Text([o.who, DecisionLog.day(o.date)].filter { !$0.isEmpty }.joined(separator: ", ")).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
    }
}

extension MeetingStore {
    /// The meetings of a series or a project, newest first.
    func shelfMeetings(_ kind: MeetingLibrary.Kind, _ name: String) -> [Meeting] {
        let ids = once("shelf\(kind.rawValue)|\(name)") { MeetingLibrary.shelves(keptMeetings, kind: kind).first { MeetingLibrary.key($0.name) == MeetingLibrary.key(name) }?.meetingIDs ?? [] }
        return ids.compactMap { meeting($0) }
    }
}
