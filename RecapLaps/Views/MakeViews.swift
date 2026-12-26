import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

// Making something from a project (0.21): slides, one page to paste, how it got here, and practice for the hard questions.

enum MakeKind: String, CaseIterable, Hashable {
    case slides, page, story, practice
    var title: String {
        switch self { case .slides: return "Make slides"; case .page: return "One page to paste"; case .story: return "How it got here"; case .practice: return "Practice the hard questions" }
    }
    var detail: String {
        switch self {
        case .slides: return "For leaders, your team or the customer, as PowerPoint"
        case .page: return "A picture for Teams or an email"
        case .story: return "The turns that brought it to today"
        case .practice: return "Jonas asks as a skeptical leader; you answer out loud"
        }
    }
    var symbol: String {
        switch self { case .slides: return "rectangle.on.rectangle"; case .page: return "doc.richtext"; case .story: return "point.topleft.down.to.point.bottomright.curvepath"; case .practice: return "person.wave.2" }
    }
}

/// On a project's page.
struct MakeRows: View {
    let project: String
    let push: (DeskRoute) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MAKE SOMETHING FROM IT").sectionLabel()
            ForEach(MakeKind.allCases, id: \.self) { k in
                Button { push(.make(k, project)) } label: { PlaceRow(title: k.title, detail: k.detail, symbol: k.symbol) }.buttonStyle(.plain)
            }
        }
    }
}

struct MakePage: View {
    let kind: MakeKind
    let project: String
    var wide = false
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        if let p = store.project(named: project) {
            switch kind {
            case .slides: SlidesPage(page: p, wide: wide)
            case .page: OnePagePage(page: p, wide: wide)
            case .story: StoryPage(page: p, wide: wide)
            case .practice: PracticePage(page: p, wide: wide)
            }
        } else {
            Text("There's no page for \(project) any more.").font(Theme.callout).foregroundStyle(Theme.inkSecondary).padding(20).screenBackground()
        }
    }
}

extension MeetingStore {
    /// The newest of each for a project, whatever name it had when it was made.
    func deck(_ p: ProjectStatus) -> Deck? { made.decks.filter { p.matches($0.project) }.max { $0.madeAt < $1.madeAt } }
    func story(_ p: ProjectStatus) -> Story? { made.stories.filter { p.matches($0.project) }.max { $0.madeAt < $1.madeAt } }
    func practice(_ p: ProjectStatus) -> Practice? { made.practices.filter { p.matches($0.project) }.max { $0.madeAt < $1.madeAt } }
    var spokenTerms: [String] { projects.map(\.name) + people.map(\.name) + glossary.map(\.term) }
}

private struct Working: View {
    let words: String
    var body: some View { HStack(spacing: 8) { ProgressView().tint(Theme.accentText); Text(words).font(Theme.callout).foregroundStyle(Theme.inkSecondary) } }
}

private struct Problem: View {
    let words: String?
    var body: some View { if let words { Text(words).font(Theme.callout).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) } }
}

/// Lines from the project's page, each opening what was said.
struct FromLines: View {
    let title: String
    let page: ProjectStatus
    let ids: [UUID]
    @EnvironmentObject private var store: MeetingStore
    @State private var said: ProjectStatus.Item?

    var body: some View {
        let lines = ids.compactMap { id in page.items.first { $0.id == id } }
        if !lines.isEmpty {
            DeskCard(title: title) {
                ForEach(lines) { l in
                    Button { said = l } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.text).font(Theme.callout).foregroundStyle(Theme.ink)
                                Text(([l.sources.last.map { "\($0.meetingTitle), \(ShelfView.day($0.date))" }, l.isFirm ? nil : l.firmWords].compactMap { $0 }).joined(separator: " · "))
                                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text("See").font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.accentText)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows what was said")
                }
            }
            .sheet(item: $said) { HeardContextSheet(item: $0, project: page.name).environmentObject(store).sheetStyle() }
        }
    }
}

// MARK: Dates

/// Dates in a row: filled for what has been, open for what's ahead.
struct DateDots: View {
    let dates: [MakeDate]
    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(Array(dates.enumerated()), id: \.offset) { n, d in
                VStack(spacing: 5) {
                    ZStack {
                        HStack(spacing: 0) {
                            Rectangle().fill(n == 0 ? Color.clear : Theme.inkFaint).frame(height: 1)
                            Rectangle().fill(n == dates.count - 1 ? Color.clear : Theme.inkFaint).frame(height: 1)
                        }
                        .padding(.horizontal, -2)
                        Circle().fill(d.past ? Theme.line : Theme.surface).overlay(Circle().strokeBorder(Theme.line, lineWidth: 2)).frame(width: 12, height: 12)
                    }
                    Text(d.day).font(Theme.caption.weight(.bold)).foregroundStyle(Theme.ink)
                    Text(d.title).font(Theme.caption2).foregroundStyle(Theme.inkSecondary).multilineTextAlignment(.center).lineLimit(3)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: Slides

/// One slide, drawn at one size and scaled, so it looks the same everywhere.
struct SlideView: View {
    let slide: Slide
    let dates: [MakeDate]
    let footer: String
    private static let size = CGSize(width: 640, height: 360)

    var body: some View {
        GeometryReader { g in
            face.frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
                .scaleEffect(g.size.width / Self.size.width, anchor: .topLeading)
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .environment(\.dynamicTypeSize, .large)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([slide.title] + slide.points.map(words) + (slide.kind == .dates ? dates.map { "\($0.day), \($0.title)" } : [])).joined(separator: ". "))
    }

    private func words(_ p: Slide.Point) -> String { [p.lead, p.text].compactMap { $0 }.joined(separator: " ") }

    private var face: some View {
        let cover = slide.kind == .cover
        return VStack(alignment: .leading, spacing: 14) {
            if cover { Spacer(minLength: 0) }
            Text(slide.title).font(cover ? Theme.code(34) : Theme.title()).foregroundStyle(cover ? Theme.onAccent : Theme.ink).fixedSize(horizontal: false, vertical: true)
            ForEach(Array(slide.points.enumerated()), id: \.offset) { _, p in
                (Text(p.lead.map { $0 + " " } ?? "").font(Theme.body.weight(.bold)) + Text(p.text).font(Theme.body))
                    .foregroundStyle(cover ? Theme.onAccent : Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            if slide.kind == .dates { Spacer(minLength: 0); DateDots(dates: dates).padding(.bottom, 20) }
            Spacer(minLength: 0)
            if !cover { Text(footer).font(Theme.caption2).foregroundStyle(Theme.inkSecondary) }
        }
        .padding(38)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cover ? Theme.accent : Theme.surface)
        .environment(\.colorScheme, .light)
    }
}

struct SlidesPage: View {
    let page: ProjectStatus
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.openURL) private var openURL
    @State private var audience: Deck.Audience = .leaders
    @State private var count = 4
    @State private var picked: UUID?
    @State private var opened: Opened?
    @State private var working = false
    @State private var problem: String?
    @State private var changing = false
    @State private var change = ""
    @State private var file: URL?
    @State private var presenting = false
    @StateObject private var voice = VoiceTalk()
    private struct Opened: Identifiable { let id: UUID }

    var body: some View {
        let deck = store.deck(page), dates = MakeDate.list(page)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                deskTitle("Make slides", page.name)
                if wide, let deck { DeskColumns(rightWidth: 320) { slides(deck, dates) } right: { choices(deck); if let id = picked ?? deck.slides.first?.id { SlidePanel(page: page, deck: deck.id, slide: id).id(id) } } }
                else { choices(deck); if let deck { slides(deck, dates) } }
            }
            .padding(wide ? 24 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground()
        .deskPageTitle("Make slides")
        .onAppear { if let deck { audience = deck.audience; count = deck.slides.count <= 1 ? 1 : deck.slides.count <= 5 ? 4 : 8 } }
        .onDisappear { voice.cancel() }
        .task(id: deck?.changedAt) { file = deck.flatMap { write($0, dates) } }
        .sheet(item: $opened) { o in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let deck, let s = deck.slides.first(where: { $0.id == o.id }) { SlideView(slide: s, dates: dates, footer: footer(deck)); SlidePanel(page: page, deck: deck.id, slide: o.id) }
                    }
                    .padding(16)
                }
                .screenBackground().navigationTitle("This slide").inlineTitle()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { opened = nil } } }
            }
            .environmentObject(store).sheetStyle()
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $presenting) { if let deck { Presenter(slides: deck.slides, dates: dates, footer: footer(deck)) } }
        #else
        .sheet(isPresented: $presenting) { if let deck { Presenter(slides: deck.slides, dates: dates, footer: footer(deck)).frame(minWidth: 960, minHeight: 620) } }
        #endif
    }

    private func footer(_ d: Deck) -> String { "\(page.name), \(ShelfView.day(d.changedAt))" }

    private func write(_ d: Deck, _ dates: [MakeDate]) -> URL? {
        guard let data = SlideFile.data(d, dates: dates, footer: footer(d)) else { return nil }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Slides", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(SlideFile.name(d))
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }

    @ViewBuilder private func choices(_ deck: Deck?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("WHO IS IT FOR?").sectionLabel()
            FlowButtons { ForEach(Deck.Audience.allCases, id: \.self) { a in Button(a.rawValue) { audience = a }.buttonStyle(SmallButtonStyle(primary: audience == a)).accessibilityAddTraits(audience == a ? .isSelected : []) } }
            Text("HOW LONG?").sectionLabel()
            FlowButtons { ForEach([1, 4, 8], id: \.self) { n in Button(n == 1 ? "One slide" : "\(n) slides") { count = n }.buttonStyle(SmallButtonStyle(primary: count == n)).accessibilityAddTraits(count == n ? .isSelected : []) } }
            if working { Working(words: "Writing the slides…") } else {
                Button(deck == nil ? "Write the slides" : "Write new ones") { make() }.buttonStyle(SmallButtonStyle(primary: deck == nil))
            }
            Problem(words: problem)
            if deck == nil { Text("The project's page goes to the AI once to write them. Every claim comes from that page.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
        }
    }

    @ViewBuilder private func slides(_ deck: Deck, _ dates: [MakeDate]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: wide ? 260 : 300), spacing: 12)], spacing: 12) {
            ForEach(deck.slides) { s in
                Button { if wide { picked = s.id } else { opened = Opened(id: s.id) } } label: {
                    SlideView(slide: s, dates: dates, footer: footer(deck))
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).strokeBorder(wide && s.id == (picked ?? deck.slides.first?.id) ? Theme.line : Color.clear, lineWidth: 3))
                }
                .buttonStyle(.plain)
                .accessibilityHint("Shows where it comes from, and lets you change its words")
            }
        }
        Text("Tap a slide to change its words or see what was said.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        FlowButtons {
            if let file {
                #if os(macOS)
                Button("Open in PowerPoint") { openURL(file) }.buttonStyle(SmallButtonStyle(primary: true)).help("Opens in the app your Mac uses for PowerPoint files; save it from there")
                ShareLink(item: file) { Text("Share") }.buttonStyle(SmallButtonStyle(primary: false))
                #else
                ShareLink(item: file) { Text("Save as PowerPoint") }.buttonStyle(SmallButtonStyle(primary: true))
                #endif
            }
            Button("Present") { presenting = true }.buttonStyle(SmallButtonStyle(primary: false))
            Button(changing ? "Close" : "Change it") { withAnimation(.easeOut(duration: 0.2)) { changing.toggle() } }.buttonStyle(SmallButtonStyle(primary: false))
        }
        ThumbBar(kind: "slides", target: deck.id.uuidString, text: deck.slides.map(\.title).joined(separator: "\n"), project: page.name)
        if changing {
            VoiceStatus(voice: voice)
            HStack(spacing: 8) {
                TextField("Say what to change", text: $change, axis: .vertical).lineLimit(1...4).font(Theme.callout).padding(12)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                TalkButton(voice: voice, terms: { store.spokenTerms }) { change = $0; make($0) }
                Button("Change") { make(change) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(change.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || working)
            }
        }
    }

    private func make(_ how: String? = nil) {
        guard !working else { return }
        working = true
        problem = nil
        Task {
            problem = await store.makeDeck(page.name, audience: audience, count: count, change: how)
            working = false
            if problem == nil { picked = nil; if how != nil { change = ""; changing = false } }
        }
    }
}

/// One slide's words to change, and the lines it rests on.
private struct SlidePanel: View {
    let page: ProjectStatus
    let deck: UUID
    let slide: UUID
    @EnvironmentObject private var store: MeetingStore
    @State private var title = ""
    @State private var points: [String] = []

    private var now: Slide? { store.made.decks.first { $0.id == deck }?.slides.first { $0.id == slide } }
    private static func words(_ p: Slide.Point) -> String { [p.lead, p.text].compactMap { $0 }.joined(separator: " ") }

    var body: some View {
        if let s = now {
            VStack(alignment: .leading, spacing: 16) {
                DeskCard(title: "ITS WORDS") {
                    field("Title", $title)
                    ForEach(points.indices, id: \.self) { i in field("Line \(i + 1), empty to remove it", Binding(get: { points.indices.contains(i) ? points[i] : "" }, set: { if points.indices.contains(i) { points[i] = $0 } })) }
                    FlowButtons {
                        Button("Save") { save(s) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(edited(s) == s || title.trimmingCharacters(in: .whitespaces).isEmpty)
                        if points.count < 5 { Button("Add a line") { points.append("") }.buttonStyle(SmallButtonStyle(primary: false)) }
                    }
                }
                FromLines(title: "THIS SLIDE SAYS", page: page, ids: s.from)
            }
            .onChange(of: s, initial: true) { _, v in title = v.title; points = v.points.map(Self.words) }
        }
    }

    private func field(_ name: String, _ text: Binding<String>) -> some View {
        TextField(name, text: text, axis: .vertical).lineLimit(1...4).font(Theme.callout).padding(12)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
            .accessibilityLabel(name)
    }

    /// A bold start stays bold while the line still begins with it.
    private func edited(_ s: Slide) -> Slide {
        var out = s
        out.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        out.points = points.enumerated().compactMap { i, t in
            let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return nil }
            if s.points.indices.contains(i), let lead = s.points[i].lead, t.hasPrefix(lead + " ") { return .init(lead: lead, text: String(t.dropFirst(lead.count + 1))) }
            return .init(lead: nil, text: t)
        }
        return out
    }
    private func save(_ s: Slide) { store.editSlide(deck, edited(s)) }
}

/// Slides one at a time, on the whole screen.
private struct Presenter: View {
    let slides: [Slide]
    let dates: [MakeDate]
    let footer: String
    @Environment(\.dismiss) private var dismiss
    @State private var at = 0

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("\(at + 1) of \(slides.count)").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                Spacer()
                Button("Done") { dismiss() }.font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minWidth: 44, minHeight: 44).keyboardShortcut(.cancelAction)
            }
            Spacer(minLength: 0)
            if slides.indices.contains(at) {
                SlideView(slide: slides[at], dates: dates, footer: footer)
                    .contentShape(Rectangle())
                    .onTapGesture { go(1) }
                    .gesture(DragGesture(minimumDistance: 30).onEnded { go($0.translation.width < 0 ? 1 : -1) })
            }
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Button("Back") { go(-1) }.buttonStyle(SmallButtonStyle(primary: false)).disabled(at == 0).keyboardShortcut(.leftArrow, modifiers: [])
                Button("Next") { go(1) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(at >= slides.count - 1).keyboardShortcut(.rightArrow, modifiers: [])
            }
        }
        .padding(20)
        .screenBackground()
    }
    private func go(_ n: Int) { at = min(max(at + n, 0), slides.count - 1) }
}

// MARK: One page

/// A project as one picture, worked out on the device: no AI.
struct OnePageCard: View {
    enum Reader: String, CaseIterable { case leaders = "For leaders", team = "For the team" }
    struct Block: Equatable { var title: String; var lines: [String] }
    let page: ProjectStatus
    let why: String
    let dates: [MakeDate]
    let blocks: [Block]

    static func blocks(_ p: ProjectStatus, actions: [(item: ActionItem, meeting: Meeting)], for r: Reader, now: Date = Date()) -> [Block] {
        let s = ProjectSnapshot.build(p, actions: actions, now: now)
        // The date is said once, not again at the end of the line's own words.
        func words(_ l: ProjectSnapshot.Line) -> String { l.lead == "No date" ? l.text : (l.lead.map { $0 + ": " } ?? "") + ProjectLine.title(l.text) }
        let risks = Block(title: "In the way", lines: s.risks.map(\.text)), next = Block(title: "Next", lines: s.next.map(words))
        let known = p.open(.ask).filter { $0.outOfPlan != true }.prefix(3)
        let all: [Block]
        switch r {
        case .leaders: all = [risks, Block(title: "We need", lines: known.map(\.text)), Block(title: "Decided", lines: s.decided.map(\.text)), next]
        case .team:
            let who = actions.prefix(4).map { a in "\(a.item.owner.map { MeetingBrief.first($0) } ?? "Nobody yet"): \(a.item.text)" }
            all = [Block(title: "Who has what", lines: who), next, risks, Block(title: "Not known yet", lines: s.unknown.map(\.text))]
        }
        return all.filter { !$0.lines.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(page.name).font(Theme.title()).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                StatusPill(level: page.level).fixedSize()
            }
            if !why.isEmpty { Text(why).font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            if dates.count > 1 { DateDots(dates: dates) }
            // Plain rows of two: a lazy grid can come out empty in a picture.
            ForEach(Array(stride(from: 0, to: blocks.count, by: 2)), id: \.self) { i in
                HStack(alignment: .top, spacing: 14) {
                    ForEach(blocks[i..<min(i + 2, blocks.count)], id: \.title) { b in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(b.title).font(Theme.caption.weight(.semibold)).foregroundStyle(Theme.inkSecondary)
                            ForEach(b.lines, id: \.self) { Text($0).font(Theme.subheadline).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
            Text(Date().formatted(.dateTime.month(.wide).day().year())).font(Theme.caption2).foregroundStyle(Theme.inkSecondary)
        }
        .padding(20)
        .background(Theme.surface)
    }

    @MainActor static func png(_ card: OnePageCard, dark: Bool) -> Data? {
        let r = ImageRenderer(content: card.frame(width: 480).environment(\.colorScheme, dark ? .dark : .light).environment(\.dynamicTypeSize, .large))
        r.scale = 3
        #if os(iOS)
        return r.uiImage?.pngData()
        #else
        return r.nsImage?.tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
        #endif
    }
}

/// The card, who it's for, and Copy or Share.
struct OnePageMaker: View {
    let page: ProjectStatus
    @EnvironmentObject private var store: MeetingStore
    @State private var reader: OnePageCard.Reader = .leaders
    @State private var dark = false
    @State private var copied = false
    @State private var problem: String?

    var body: some View {
        let rows = store.rankedActions(for: page.name).map { (item: $0.item, meeting: $0.meeting) }
        let card = OnePageCard(page: page, why: StatusReport.reason(page, signals: store.statusSignals(page)) ?? StatusReport.firstSentence(page.note),
                               dates: MakeDate.list(page, most: 4), blocks: OnePageCard.blocks(page, actions: rows, for: reader))
        VStack(alignment: .leading, spacing: 12) {
            card.clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                .environment(\.colorScheme, dark ? .dark : .light)
                .frame(maxWidth: 520)
            FlowButtons {
                ForEach(OnePageCard.Reader.allCases, id: \.self) { r in Button(r.rawValue) { reader = r; copied = false }.buttonStyle(SmallButtonStyle(primary: reader == r)).accessibilityAddTraits(reader == r ? .isSelected : []) }
                Button(dark ? "Light" : "Dark") { dark.toggle(); copied = false }.buttonStyle(SmallButtonStyle(primary: false))
            }
            FlowButtons {
                Button(copied ? "Copied" : "Copy picture") {
                    guard let d = OnePageCard.png(card, dark: dark) else { problem = "The picture couldn't be made. Try again."; return }
                    Platform.copyPicture(d)
                    problem = nil
                    copied = true
                    store.used(Feature.make.rawValue)
                    Platform.announce("Picture copied")
                }
                .buttonStyle(SmallButtonStyle(primary: true))
                ShareLink(item: OnePageShare(card: card, dark: dark), preview: SharePreview("\(page.name) on one page")) { Text("Share") }.buttonStyle(SmallButtonStyle(primary: false))
            }
            Problem(words: problem)
            Text("Paste it into Teams or an email. Made on this \(Platform.deviceWord); nothing is sent.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
    }
}

/// Drawn only when it's shared.
struct OnePageShare: Transferable {
    let card: OnePageCard
    let dark: Bool
    struct Failed: Error {}
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { s in
            guard let d = await OnePageCard.png(s.card, dark: s.dark) else { throw Failed() }
            return d
        }
        .suggestedFileName("One page.png")
    }
}

struct OnePagePage: View {
    let page: ProjectStatus
    var wide = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { deskTitle("One page", page.name); OnePageMaker(page: page) }
                .padding(wide ? 24 : 16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle("One page")
    }
}

// MARK: How it got here

struct StoryPage: View {
    let page: ProjectStatus
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @StateObject private var voice = VoiceTalk()
    @State private var working = false
    @State private var problem: String?
    @State private var said: ProjectStatus.Item?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                deskTitle("How \(page.name) got here")
                if wide { DeskColumns(rightWidth: 400) { story } right: { Text("THE SAME, ON ONE PAGE").sectionLabel(); OnePageMaker(page: page) } } else { story }
            }
            .padding(wide ? 24 : 16).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().deskPageTitle("How it got here")
        .onDisappear { voice.cancel() }
        .sheet(item: $said) { HeardContextSheet(item: $0, project: page.name).environmentObject(store).sheetStyle() }
    }

    @ViewBuilder private var story: some View {
        let s = store.story(page)
        if let s {
            if voice.phase != .idle { JonasWave(mood: voice.phase == .speaking ? .speaking : .thinking, loudness: { voice.loudness }).frame(height: 150) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(s.beats.enumerated()), id: \.element.id) { n, b in beat(b, last: n == s.beats.count - 1) }
            }
            .glassCard()
            Text("Tap a point to see what was said. Written \(ShelfView.day(s.madeAt)).").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
            FlowButtons {
                Button(voice.phase == .idle ? "Read it to me" : "Stop") { if voice.phase == .idle { voice.say(s.text) } else { voice.stopSpeaking() } }.buttonStyle(SmallButtonStyle(primary: true))
                ShareLink(item: s.text) { Text("Share") }.buttonStyle(SmallButtonStyle(primary: false))
                Button("Write it again") { make() }.buttonStyle(SmallButtonStyle(primary: false)).disabled(working)
            }
            Problem(words: voice.problem)
            ThumbBar(kind: "story", target: s.id.uuidString, text: s.text, project: page.name)
        } else if !working {
            Text("The turns that brought it to today, in order: dates that moved, decisions, risks. Only what's on the page, nothing guessed.").font(Theme.callout).foregroundStyle(Theme.ink)
            Button("Write it") { make() }.buttonStyle(SmallButtonStyle(primary: true))
            Text("The project's page and its history go to the AI once.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        if working { Working(words: "Going back through it…") }
        Problem(words: problem)
    }

    private func beat(_ b: Story.Beat, last: Bool) -> some View {
        let from = b.from.flatMap { id in page.items.first { $0.id == id } }
        return Button { said = from } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 4) {
                    Circle().fill(Theme.line).frame(width: 12, height: 12).padding(.top, 4)
                    Rectangle().fill(last ? Color.clear : Theme.hairline).frame(width: 2).frame(maxHeight: .infinity)
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.day).font(Theme.caption).foregroundStyle(Theme.inkSecondary)
                    Text(b.title).font(Theme.heading()).foregroundStyle(Theme.ink)
                    if !b.text.isEmpty { Text(b.text).font(Theme.callout).foregroundStyle(Theme.ink) }
                }
                .multilineTextAlignment(.leading)
                .padding(.bottom, last ? 0 : 16)
                Spacer(minLength: 0)
                if from != nil { Image(systemName: "chevron.right").font(Theme.caption).foregroundStyle(Theme.inkSecondary).padding(.top, 6).accessibilityHidden(true) }
            }
            .contentShape(Rectangle())
            .fixedSize(horizontal: false, vertical: true)   // its line is as tall as its words, not the page
        }
        .buttonStyle(.plain)
        .disabled(from == nil)
        .accessibilityHint(from == nil ? "" : "Shows what was said")
    }

    private func make() {
        voice.stopSpeaking()
        working = true
        problem = nil
        Task { problem = await store.makeStory(page.name); working = false }
    }
}

// MARK: Practice

struct PracticePage: View {
    let page: ProjectStatus
    var wide = false
    @EnvironmentObject private var store: MeetingStore
    @StateObject private var voice = VoiceTalk()
    @State private var at = 0
    @State private var working = false
    @State private var problem: String?
    /// What was just said, while it's being looked at.
    @State private var answer = ""
    @State private var again = false
    @State private var typing = false
    @State private var typed = ""

    var body: some View {
        let p = store.practice(page)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let p, p.rounds.indices.contains(at) {
                        if wide { DeskColumns(rightWidth: 320) { round(p, p.rounds[at]) } right: { helps(p) } } else { round(p, p.rounds[at]) }
                    } else { start(p) }
                }
                .padding(wide ? 24 : 16).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let p, p.rounds.indices.contains(at), !working { bar(p, p.rounds[at]) }
        }
        .screenBackground().deskPageTitle("Practice")
        .onAppear { if let p { at = p.rounds.firstIndex { $0.answer == nil } ?? p.rounds.count } }
        .onDisappear { voice.cancel() }
    }

    @ViewBuilder private func start(_ p: Practice?) -> some View {
        deskTitle(p == nil ? "Practice the hard questions" : "That's all \(p?.rounds.count ?? 5)", page.name)
        JonasWave(mood: working ? .thinking : .resting).frame(height: 170)
        if p == nil { Text("Jonas plays a skeptical leader and asks out loud. Answer out loud, and hear how it landed.").font(Theme.callout).foregroundStyle(Theme.ink) }
        else { Text("Everything you said, and how it landed, is kept here on your devices.").font(Theme.callout).foregroundStyle(Theme.ink) }
        if working { Working(words: "Thinking of the hard ones…") } else {
            FlowButtons {
                Button(p == nil ? "Start" : "New questions") { make() }.buttonStyle(SmallButtonStyle(primary: true))
                if p != nil { Button("Go through these again") { again = true; go(0) }.buttonStyle(SmallButtonStyle(primary: false)) }
            }
        }
        Problem(words: problem)
        if let p {
            ForEach(p.rounds) { r in
                VStack(alignment: .leading, spacing: 6) {
                    Text(r.question).font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    if let l = r.landed { Text(l).font(Theme.callout).foregroundStyle(Theme.ink) }
                    if let t = r.tryThis { Text("Try: \u{201C}\(t)\u{201D}").font(Theme.callout).foregroundStyle(Theme.accentText) }
                }
                .glassCard()
            }
        } else { Text("The project's page goes to the AI to write the questions, and your answers go to it as text. The sound isn't kept.").font(Theme.caption).foregroundStyle(Theme.inkSecondary) }
    }

    private var mood: JonasWave.Mood {
        switch voice.phase {
        case .listening: return .listening
        case .speaking: return .speaking
        case .thinking, .starting, .finishing: return .thinking
        case .idle: return working ? .thinking : .resting
        }
    }

    @ViewBuilder private func round(_ p: Practice, _ r: Practice.Round) -> some View {
        let done = !again && r.landed != nil && !working
        Text("\(page.name.uppercased()) · PRACTICE, \(at + 1) OF \(p.rounds.count)").sectionLabel()
        Text("Jonas is playing a skeptical leader.").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
        Text(r.question).font(Theme.title()).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
        JonasWave(mood: mood, loudness: { voice.loudness }).frame(height: 170)
        let mine = voice.isHearing ? voice.words : done ? (r.answer ?? "") : answer
        if !mine.isEmpty {
            Text(mine).font(Theme.callout).foregroundStyle(Theme.onAccent).padding(14)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel("You said: \(mine)")
        }
        if working { Text("Thinking about how that landed…").font(Theme.callout).foregroundStyle(Theme.inkSecondary) }
        if done {
            DeskCard(title: "HOW THAT LANDED") {
                Text(r.landed ?? "").font(Theme.callout).foregroundStyle(Theme.ink)
                if let t = r.tryThis { Text("Try: \u{201C}\(t)\u{201D}").font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.ink) }
                FlowButtons {
                    Button("Say it again") { voice.stopSpeaking(); answer = ""; again = true }.buttonStyle(SmallButtonStyle(primary: false))
                    Button(at + 1 < p.rounds.count ? "Next question" : "Finish") { go(at + 1) }.buttonStyle(SmallButtonStyle(primary: true))
                }
            }
        }
        Problem(words: problem ?? voice.problem)
        if problem != nil, !answer.isEmpty, !working { Button("Try again") { send(answer) }.buttonStyle(SmallButtonStyle(primary: false)) }
        if !wide, !done { FromLines(title: "WHAT YOU COULD USE", page: page, ids: r.from) }
    }

    @ViewBuilder private func helps(_ p: Practice) -> some View {
        FromLines(title: "WHAT YOU COULD USE", page: page, ids: p.rounds[at].from)
        let left = p.rounds.dropFirst(at + 1)
        if !left.isEmpty { DeskCard(title: "STILL TO COME") { ForEach(left) { Text($0.question).font(Theme.callout).foregroundStyle(Theme.inkSecondary) } } }
    }

    /// Hold to answer, or type; not while the last answer is being shown.
    @ViewBuilder private func bar(_ p: Practice, _ r: Practice.Round) -> some View {
        if again || r.landed == nil {
            VStack(spacing: 8) {
                if typing {
                    HStack(spacing: 8) {
                        TextField("Your answer", text: $typed, axis: .vertical).lineLimit(1...5).font(Theme.callout).padding(12)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
                        Button("Answer") { let t = typed; typed = ""; send(t) }.buttonStyle(SmallButtonStyle(primary: true)).disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } else {
                    TalkButton(voice: voice, words: ("Hold to answer", "Let go to send"), terms: { store.spokenTerms }, send: send)
                }
                HStack(spacing: 16) {
                    if voice.phase == .idle { Button("Hear the question") { voice.say(r.question) } } else { Button("Stop") { voice.isHearing ? voice.cancel() : voice.stopSpeaking() } }
                    Button(typing ? "Say it instead" : "Type it instead") { typing.toggle() }
                    Button("Skip") { go(at + 1) }
                }
                .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.accentText).frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16).padding(.top, 10)
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
            .background(Theme.surface)
        }
    }

    private func go(_ n: Int) {
        voice.cancel()
        answer = ""
        problem = nil
        at = n
        guard let p = store.practice(page), p.rounds.indices.contains(n) else { again = false; return }
        if p.rounds[n].landed == nil { again = false }
        voice.say(p.rounds[n].question)
    }

    private func make() {
        working = true
        problem = nil
        again = false
        Task {
            problem = await store.makePractice(page.name)
            working = false
            if problem == nil { go(0) }
        }
    }

    private func send(_ said: String) {
        guard !working, let p = store.practice(page), p.rounds.indices.contains(at) else { return }
        let n = at, r = p.rounds[n]
        voice.stopSpeaking()
        answer = said
        problem = nil
        working = true
        Task {
            problem = await store.coach(p.id, r.id, answer: said)
            working = false
            guard problem == nil, at == n, let now = store.made.practices.first(where: { $0.id == p.id })?.rounds.first(where: { $0.id == r.id }) else { return }
            again = false
            voice.say([now.landed, now.tryThis.map { "Try: \($0)" }].compactMap { $0 }.joined(separator: " "))
        }
    }
}
