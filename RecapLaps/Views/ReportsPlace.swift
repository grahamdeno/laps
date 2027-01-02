import SwiftUI

// Reports (0.77, drawings 95 and 96, approved 2026-12-31): the recipes for what comes to the user and when, the advice, and the filing cabinet, where every meeting and old report is. A recipe is made by talking; a
// finished one shows up on Today. Nothing is sent by the app.

/// Recipes ready to set up. None runs until the user keeps it.
enum ReportStarters {
    static let all: [KeptReport] = {
        func r(_ title: String, _ when: ReportTimes, _ covers: String, _ length: String, _ ask: String, advice: Bool = false) -> KeptReport {
            var k = KeptReport(title: title, ask: ask, everyWeeks: nil)
            k.when = when; k.covers = covers; k.length = length; k.advice = advice
            return k
        }
        return [
            r("Morning brief", .init(days: [2, 3, 4, 5, 6], minute: 450), "What changed since yesterday, and today\u{2019}s meetings", "A few lines",
              "What changed on my projects since yesterday: what got done, what slipped, and what I owe today. Look back 1 day."),
            r("Weekly for my boss", .init(days: [6], minute: 900), "All projects, only what changed", "Half a page",
              "The last 7 days on all my projects: what moved, what\u{2019}s stuck, and what I need from my boss. Mention a project only if something changed."),
            r("Sprint report", .init(minute: 900, event: "sprint"), "Each project\u{2019}s sprint", "One page", "The last 14 days on all my projects, for the end of a sprint: what was finished, what wasn\u{2019}t and why, and what comes next."),
            r("PI report", .init(minute: 900), "What was planned, and where it stands", "One page", "The last 90 days on all my projects, for the end of a PI: what was planned, what\u{2019}s done, what\u{2019}s late, the risks, and the next dates."),
            r("Who has too much", .init(days: [2], minute: 480), "Everyone with open work", "A few lines", "Who has too much work right now, who has room, and what one thing should move to someone else?", advice: true),
            r("What should move up or down", .init(minute: 480, event: "change"), "All projects, in my order", "A few lines", "Which project or piece of work should move up, and which should wait, given the dates, the risks and what waits on what?", advice: true),
        ]
    }()

    /// Where a ready-made one the user deleted is remembered: a mark in the same file as the reports (0.80).
    static func key(_ s: KeptReport) -> String { "nostarter:" + s.title }
    static func isGone(_ s: KeptReport, _ b: WorkBook) -> Bool { b.isOn(key(s), usually: false) }
    /// The ready-made one a kept report came from.
    static func from(_ r: KeptReport) -> KeptReport? { all.first { $0.title.lowercased() == r.title.lowercased() || $0.ask == r.ask } }

    /// The ones not set up yet, by name, without the ones the user deleted.
    static func left(_ kept: [KeptReport], _ b: WorkBook = WorkBook()) -> [KeptReport] { all.filter { s in !isGone(s, b) && !kept.contains { $0.title.lowercased() == s.title.lowercased() || $0.isAdvice && s.isAdvice && $0.ask == s.ask } } }
}

/// One report: what it is, when it comes, and whether it's on.
struct ReportTile: View {
    let title: String
    let under: String
    let state: String
    let open: () -> Void
    var drop: (() -> Void)?

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                if !under.isEmpty { Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                Spacer(minLength: 8)
                Text(state).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 30, alignment: .bottomLeading)
            }
            .multilineTextAlignment(.leading).tile()
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
        .overlay(alignment: .bottomTrailing) {
            if let drop {
                Menu {
                    Button(action: open) { Label(state == "On" ? "Open" : state, systemImage: "doc.text") }
                    Button(role: .destructive) { withAnimation(.easeOut(duration: 0.2)) { drop() } } label: { Label("Delete", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 48, height: 48).contentShape(Rectangle()) }
                    .menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("More for \(title)")
            }
        }
    }
}

/// Something to make or to show more of: an outline, not a thing that's there.
struct PlainTile: View {
    let title: String
    let under: String
    let go: () -> Void
    var body: some View {
        Button(action: go) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.Pic.text).foregroundStyle(Theme.link)
                Text(under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading).tile(dashed: true)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}

extension View {
    func tile(dashed: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        return frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading).padding(14)
            .background(shape.fill(dashed ? Color.clear : Theme.surface))
            .overlay(shape.strokeBorder(dashed ? Theme.outline : Theme.hairline, style: StrokeStyle(lineWidth: dashed ? 1.5 : 1, dash: dashed ? [5, 4] : [])))
            .contentShape(shape)
    }
}

struct ReportsPlace: View {
    var wide = false
    let push: (DeskRoute) -> Void
    var follow: () -> Void = {}
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var runner = ReportRunner.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0
    @State private var starting = false
    /// Folded while there's a conversation under it, so that isn't far down (0.82).
    @State private var allShown = false

    private var two: Bool { wide && width >= 760 && !typeSize.isAccessibilitySize }

    var body: some View {
        TalkScroll { talked in
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        BigTitle("Reports", wide: wide)
                        Text("They show up on Today when they\u{2019}re ready.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if two { HStack(alignment: .top, spacing: 28) { VStack(alignment: .leading, spacing: 24) { comes(talked); once }.frame(maxWidth: .infinity, alignment: .leading); cabinet.frame(maxWidth: .infinity, alignment: .leading) } }
                else { comes(talked); if !talked || allShown { cabinet; once } else { WordButton("Filing cabinet, and just this once \u{203A}", quiet: true) { withAnimation(.easeOut(duration: 0.2)) { allShown = true } } } }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 24).frame(maxWidth: 1100, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .screenBackground().navigationTitle("").inlineTitle()
    }

    /// What's ready to read is a line; what comes, what could, and a new one are tiles (0.82, drawing 102).
    @ViewBuilder private func comes(_ talked: Bool) -> some View {
        let new = store.unreadReports, all = store.work.reports
        if !new.isEmpty { part("READY", new.map { f in Line(title: f.title, under: ReportDay.words(f.at), step: "Read") { push(.filed(f.id)) } }) }
        let left = ReportStarters.left(all, store.work), gone = ReportStarters.all.contains { ReportStarters.isGone($0, store.work) }
        let set = all.map { recipe($0) }, ready = left.map { s in Line(title: s.title, under: s.when?.isEmpty == false ? s.when?.words ?? "" : "You say when", step: "Set up", drop: { store.dropStarter(s) }) { RecipeDraft.start = s; push(.recipe(nil)) } }
        let every = set + (all.isEmpty || starting || two ? ready : []), fold = talked && !allShown && every.count > 4, tiles = fold ? Array(every.prefix(3)) : every
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 150), spacing: 10, alignment: .top)], spacing: 10) {
            ForEach(Array(tiles.enumerated()), id: \.offset) { _, l in ReportTile(title: l.title, under: l.under, state: l.step ?? "On", open: l.go, drop: l.drop) }
            if fold { PlainTile(title: "\(every.count - 3) more", under: "And New report") { withAnimation(.easeOut(duration: 0.2)) { allShown = true } } }
            else { PlainTile(title: "New report", under: "Or just ask for one") { push(.recipe(nil)) } }
        }
        if !fold, !(all.isEmpty || starting || two), !left.isEmpty { WordButton("\(left.count) more ready to set up \u{203A}") { withAnimation(.easeOut(duration: 0.2)) { starting = true } }.padding(.top, -14) }
        if gone, !fold, all.isEmpty || starting || two || left.isEmpty { WordButton("Bring back the ready-made ones I deleted \u{203A}", quiet: true) { withAnimation(.easeOut(duration: 0.2)) { starting = true }; store.bringBackStarters() }.padding(.top, -14) }
    }

    private func recipe(_ r: KeptReport) -> Line {
        var under = r.detail
        if runner.writing == r.id { under = "Writing it now" } else if let w = store.whyNotYet(r) { under = w } else if let p = runner.problem[r.id] { under = "\(p) I\u{2019}ll try again" }
        else if let n = store.nextTime(r), let w = r.when, w.days.isEmpty { under += ". Next: \(n.formatted(.dateTime.month(.wide).day()))" }
        return Line(title: r.title, under: under, drop: { store.dropReport(r.id); ReportRunner.plan(store) }) { push(.recipe(r.id)) }
    }

    private var cabinet: some View {
        let old = store.work.filed.count, given = store.keptMeetings.filter { $0.given != nil }.count, n = store.activeMeetings.filter { $0.given == nil }.count
        return VStack(alignment: .leading, spacing: 24) {
            cabinetTiles("FILING CABINET", [
                Line(title: "Meetings", under: n == 0 ? "None yet" : "\(n), by day or by project") { push(.meetings) },
                Line(title: "Old reports", under: old == 0 ? "None yet" : "\(old)") { push(.oldReports) },
                Line(title: "Emails, files and notes", under: given == 0 ? "What you give me goes here" : "\(given) you gave me") { push(.given) },
                Line(title: "Archived", under: "") { push(.archived) },
                Line(title: "Recently deleted", under: "Kept for 30 days") { push(.deleted) },
            ])
            let n = store.meetingsWaiting
            if n > 0 { WordButton("\(n) \(n == 1 ? "meeting waits" : "meetings wait") for your yes \u{203A}") { push(.settle) }.padding(.top, -14) }
            WordButton("Follow a meeting on another device \u{203A}", quiet: true, follow).padding(.top, -14)
        }
    }

    private var once: some View {
        part("JUST THIS ONCE", [
            Line(title: "Ask for any report", under: "In your own words, or morning, evening, weekly, for leaders") { push(.update("")) },
            Line(title: "Where each project stands", under: "One line for each, for a leader") { push(.tellAll) },
            Line(title: "The end of a sprint", under: "One for each project, in the order you choose") { push(.sprintReports) },
        ])
    }

    private func cabinetTiles(_ t: String, _ lines: [Line]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PicLabel(t).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 150), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(lines, id: \.title) { l in
                    Button(action: l.go) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(l.title).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                            if !l.under.isEmpty { Text(l.under).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                        }
                        .multilineTextAlignment(.leading).tile()
                    }
                    .buttonStyle(.plain).accessibilityElement(children: .combine)
                }
            }
        }
    }

    struct Line { var title: String; var under: String; var step: String? = nil; var drop: (() -> Void)? = nil; var go: () -> Void }

    private func part(_ t: String, _ lines: [Line]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PicLabel(t).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { n, l in
                    if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    if let drop = l.drop {
                        HStack(alignment: .top, spacing: 4) {
                            FrontRow(title: l.title, under: l.under, step: l.step, plain: true, open: l.go, act: l.step == nil ? nil : l.go)
                            Menu {
                                Button(action: l.go) { Label(l.step ?? "Open", systemImage: "doc.text") }
                                Button(role: .destructive) { withAnimation(.easeOut(duration: 0.2)) { drop() } } label: { Label("Delete", systemImage: "trash") }
                            } label: { Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.inkSecondary).frame(width: 44, height: 44).contentShape(Rectangle()) }
                                .menuOrder(.fixed).buttonStyle(.plain).fixedSize().padding(.trailing, -12).accessibilityLabel("More for \(l.title)")
                        }
                    } else { FrontRow(title: l.title, under: l.under, step: l.step, plain: true, open: l.go, act: l.step == nil ? nil : l.go) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        }
    }
}

enum ReportDay {
    static func words(_ d: Date, now: Date = Date()) -> String {
        let t = d.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDate(d, inSameDayAs: now) ? "Today at \(t)" : d.formatted(.dateTime.weekday(.wide).month(.wide).day()) + " at \(t)"
    }
}

/// A recipe someone else started: a ready-made one, or words from another page.
@MainActor enum RecipeDraft { static var start: KeptReport? }

/// Making a recipe, or changing one, by talking (drawing 95, 2). The recipe and a real first one change as the user talks.
struct RecipePage: View {
    let id: UUID?
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var runner = ReportRunner.shared
    @StateObject private var voice = VoiceTalk()
    @State private var recipe: KeptReport?
    @State private var was: KeptReport?
    @State private var said: [RecipeSaid] = []
    @State private var sample: FiledReport?
    @State private var text = ""
    @State private var thinking = false
    @State private var sampling = false
    @State private var problem: String?
    @State private var run = 0
    @State private var width: CGFloat = 0
    @State private var room: CGFloat = 0
    @State private var begun = false
    @FocusState private var typing: Bool

    private var two: Bool { wide && width >= 820 && !typeSize.isAccessibilitySize }
    private var changed: Bool { recipe != nil && recipe != was }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    if !two { talk }
                    if let r = recipe { card(r); first(r) }
                }
                .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 24).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: said.count) { _, _ in if !two { Task { try? await Task.sleep(nanoseconds: 60_000_000); withAnimation { proxy.scrollTo("newest", anchor: .top) } } } }
            }
            .safeAreaInset(edge: .bottom) { if !two { VStack(spacing: 0) { VoiceStatus(voice: voice); bar }.background(Theme.ground) } }
            if two {
                Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea(edges: .bottom)
                VStack(alignment: .leading, spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView { VStack(alignment: .leading, spacing: 16) { PicLabel("MAKING IT TOGETHER").accessibilityAddTraits(.isHeader); talk }.padding(22).frame(maxWidth: .infinity, alignment: .leading) }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
                            .onChange(of: said.count) { _, _ in Task { try? await Task.sleep(nanoseconds: 60_000_000); withAnimation { proxy.scrollTo("newest", anchor: .top) } } }
                    }
                    VoiceStatus(voice: voice)
                    bar
                }
                .frame(width: 400)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .screenBackground().navigationTitle("").inlineTitle()
        .onAppear(perform: begin)
        .onDisappear { voice.cancel() }
    }

    private func begin() {
        guard !begun else { return }
        begun = true
        if let id, let r = store.work.reports.first(where: { $0.id == id }) { recipe = r; was = r; sample = store.work.filed.filter { $0.recipe == id }.max { $0.at < $1.at } }
        else if let s = RecipeDraft.start {
            RecipeDraft.start = nil
            var r = s
            r.id = UUID()
            recipe = r
            said = [.init(me: false, text: "Here\u{2019}s how I\u{2019}d set it up. " + (r.when?.isEmpty == false ? "Who is it for, and is there anything it should never say?" : "Which days should it come?"))]
            look(r)
        }
        else if Demo.isOn { } else { typing = true }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            BigTitle(recipe?.title ?? "New report", wide: wide)
            if changed { Button("Keep it", action: keep).buttonStyle(SmallButtonStyle(primary: true, compact: true)).fixedSize() }
            else if let r = was {
                Menu {
                    Button { Task { if let f = await runner.write(r, store: store) { push(.filed(f)) } } } label: { Label("Write one now", systemImage: "doc.text") }.disabled(runner.writing != nil)
                    Button(role: .destructive) { store.dropReport(r.id); ReportRunner.plan(store); dismiss() } label: { Label("Delete this report", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis").font(Theme.icon).foregroundStyle(Theme.link).frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface)).overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1))
                }
                .menuOrder(.fixed).buttonStyle(.plain).accessibilityLabel("More for \(r.title)")
            }
        }
    }

    // MARK: Talking

    @ViewBuilder private var talk: some View {
        if said.isEmpty, recipe == nil {
            VStack(alignment: .leading, spacing: 6) {
                Text("Tell me what you need.").font(Theme.Pic.question).foregroundStyle(Theme.ink)
                Text("Who it\u{2019}s for, when it should come, what\u{2019}s in it, and what it should never say. \u{201C}Every Friday, half a page for my boss: what moved and what\u{2019}s stuck.\u{201D}").font(Theme.Pic.answer).foregroundStyle(Theme.inkSecondary)
                Text("What you say goes to the AI. So do the records a report covers, each time one is written.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(.top, 4)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        let list = two ? said : Array(said.suffix(3)), cut = list.lastIndex(where: \.me) ?? list.count
        saying(Array(list[..<cut]))
        // What was said last, and the answer to it, fill the screen from the top (0.78).
        VStack(alignment: .leading, spacing: 16) {
            saying(Array(list[cut...]))
            if thinking { WorkingLine(text: recipe == nil ? "Writing the recipe" : "Changing the recipe") }
            if let problem { Text(problem).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
        }
        .modifier(AskStage(on: two && cut < list.count, height: room)).id("newest")
    }

    private func saying(_ list: [RecipeSaid]) -> some View {
        ForEach(list) { s in
            if s.me {
                Text(s.text).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 15).padding(.vertical, 11)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).fill(Theme.surfaceRaised)).frame(maxWidth: .infinity, alignment: .trailing).accessibilityLabel("You said: \(s.text)")
            } else { Text(s.text).font(Theme.Pic.answer).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var bar: some View {
        HStack(spacing: 8) {
            TextField(recipe == nil ? "Describe a report you want" : "Change anything about it", text: $text, axis: .vertical).lineLimit(1...4).focused($typing).submitLabel(.send).returnSends($text) { send(text) }
                .textFieldStyle(.plain).font(Theme.Pic.plain).padding(.horizontal, 14).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surfaceRaised))
            TalkButton(voice: voice, terms: { store.spokenTerms }, send: { send($0) })
            Button { send(text) } label: { Image(systemName: "arrow.up").font(Theme.iconLarge).foregroundStyle(Theme.onAccent).frame(width: 48, height: 48).background(Circle().fill(Theme.accent)).platinumRailCircle() }
                .buttonStyle(.plain).disabled(thinking || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityLabel("Send")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func send(_ raw: String) {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !thinking else { return }
        guard let client = ClaudeClient.current() else { problem = ClaudeError.noKey.userMessage; return }
        text = ""; typing = false; problem = nil; thinking = true
        let before = said
        said.append(.init(me: true, text: t))
        let r = recipe ?? KeptReport(title: "New report", ask: "", everyWeeks: nil)
        Task {
            defer { thinking = false }
            do {
                let reply = try await client.send(RecipePrompt.talk(r, said: before, new: store.shortNames(t), now: Date()), job: .report)
                guard let got = RecipePrompt.read(reply, r) else { problem = "I didn\u{2019}t get that. Say it another way."; return }
                recipe = got.recipe
                said.append(.init(me: false, text: got.say))
                Platform.announce(got.say)
                // Only what changes the words is written again; a new time isn't.
                if sample == nil || got.recipe.request != r.request || got.recipe.isAdvice != r.isAdvice { look(got.recipe) }
            } catch { problem = ClaudeClient.message(for: error) }
        }
    }

    // MARK: The recipe

    private func card(_ r: KeptReport) -> some View {
        let rows: [(String, String)] = [("For", r.who ?? ""), ("When", r.when?.words ?? r.detail), ("Where", "Today, and ready to email"), ("Covers", r.covers ?? ""), ("Length", r.length ?? ""), ("Never says", (r.never ?? []).joined(separator: ". "))].filter { !$0.1.isEmpty }
        return VStack(alignment: .leading, spacing: 8) {
            PicLabel("THE RECIPE").accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { n, x in
                    if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    Group {
                        if typeSize.isAccessibilitySize { VStack(alignment: .leading, spacing: 2) { cell(x) } } else { HStack(alignment: .firstTextBaseline, spacing: 14) { cell(x) } }
                    }
                    .padding(.vertical, 10).accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface)).overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            Text("It\u{2019}s written when Jonas is open on one of your devices. If none is, you get a notice, and it\u{2019}s written when you open Jonas.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    @ViewBuilder private func cell(_ x: (String, String)) -> some View {
        Text(x.0).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(width: typeSize.isAccessibilitySize ? nil : 92, alignment: .leading)
        Text(x.1).font(Theme.Pic.plain).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func first(_ r: KeptReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PicLabel(was != nil && !changed ? "THE LAST ONE" : "WHAT IT WOULD SAY TODAY").accessibilityAddTraits(.isHeader)
            if sampling || runner.writing == r.id { HStack(spacing: 12) { ProgressView(); Text("Writing a first one from your records").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary) }.frame(maxWidth: .infinity, minHeight: 80, alignment: .leading).glassCard() }
            else if let s = sample {
                VStack(alignment: .leading, spacing: 12) {
                    FiledWords(report: s)
                    if was != nil, !changed { WordButton("Read it on its own page \u{203A}") { push(.filed(s.id)) } }
                }
                .frame(maxWidth: .infinity, alignment: .leading).glassCard()
            } else { Text(was == nil ? "Say what you need and a first one is written here." : "It hasn\u{2019}t come yet.").font(Theme.Pic.answer).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
            if let p = runner.problem[r.id] { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            if changed, !two { WideButton("Keep it", keep).padding(.top, 6) }
        }
    }

    /// A real first one. Only the newest recipe's counts.
    private func look(_ r: KeptReport) {
        guard !Demo.isOn else { return }
        run += 1
        let mine = run
        sampling = true
        Task {
            let got = await ReportRunner.make(r, store: store)
            guard mine == run else { return }
            sampling = false
            switch got { case .success(let f): sample = f; case .failure(let e): problem = e.words }
        }
    }

    private func keep() {
        guard let r = recipe else { return }
        let fresh = sample.flatMap { s in store.work.filed.contains { $0.id == s.id } ? nil : s }
        store.keepRecipe(r, first: sampling ? nil : fresh)
        run += 1; sampling = false
        recipe = store.work.reports.first { $0.id == r.id }
        was = recipe
        Platform.announce("Kept \(r.title)")
        if r.when != nil { Task { await ReportRunner.askForNotices() } }
    }
}

/// A finished report's words: headings as headings, advice as what to do and why.
struct FiledWords: View {
    let report: FiledReport
    var tell: ((Advice.Option) -> Void)? = nil
    @EnvironmentObject private var store: MeetingStore

    var body: some View {
        if let a = report.advice {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.named(a.headline)).font(Theme.Pic.question).foregroundStyle(Theme.ink)
                    if !a.line.isEmpty { Text(store.named(a.line)).font(Theme.Pic.answer).foregroundStyle(Theme.ink) }
                }
                ForEach(Array(a.options.enumerated()), id: \.offset) { n, o in
                    VStack(alignment: .leading, spacing: 8) {
                        if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        Text(store.named(o.title)).font(Theme.Pic.text).foregroundStyle(Theme.ink)
                        Text(store.named((o.best && a.options.count > 1 ? "I\u{2019}d pick this. " : "") + o.why)).font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary)
                        if let tell, !o.who.isEmpty, !o.words.isEmpty { Button("Write to \(Tell.first(o.who))") { tell(o) }.buttonStyle(SmallButtonStyle(primary: o.best)) }
                    }
                }
                if !a.rests.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        PicLabel("WHAT IT RESTS ON").accessibilityAddTraits(.isHeader)
                        ForEach(Array(a.rests.enumerated()), id: \.offset) { _, f in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(store.named(f.title)).font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    if f.warn { Image(systemName: "exclamationmark.triangle.fill").font(Theme.caption).foregroundStyle(Theme.warning).accessibilityLabel("The worst") }
                                    Text(store.named(f.detail)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                                }
                            }
                        }
                    }
                }
                if !a.unknown.isEmpty { VStack(alignment: .leading, spacing: 6) { PicLabel("WHAT I DON\u{2019}T KNOW").accessibilityAddTraits(.isHeader); Text(store.named(a.unknown)).font(Theme.Pic.plain).foregroundStyle(Theme.ink) } }
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        } else { ReadingDoc(Self.parts(report.text)) }
    }

    /// The text as it was written: the title is on the page already, a line with nothing before it is a heading.
    static func parts(_ t: String) -> [ReadingPart] {
        var out: [ReadingPart] = []
        let lines = t.components(separatedBy: "\n")
        for (n, raw) in lines.enumerated() {
            let l = raw.trimmingCharacters(in: .whitespaces)
            if l.isEmpty || n == 0 { continue }
            if l.hasPrefix("- ") || l.hasPrefix("\u{2022} ") { out.append(ReadingPart(String(l.dropFirst(2)), .body, before: 5, mark: "\u{2022}")) }
            else if lines[n - 1].trimmingCharacters(in: .whitespaces).isEmpty || n == 1 { out.append(ReadingPart(l, l.count < 60 && !l.hasSuffix(".") ? .heading : .body, before: out.isEmpty ? 0 : 14)) }
            else { out.append(ReadingPart(l, .body, before: 5)) }
        }
        return out.isEmpty ? [ReadingPart(t, .body)] : out
    }
}

/// One finished report: read it, email it, or write to someone about it.
struct FiledReportPage: View {
    let id: UUID
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var mail: OutgoingMail?
    @State private var notice: String?
    @State private var copied = false
    @State private var sentIt = false
    @Environment(\.pageTop) private var pageTop
    @Environment(\.showsDetails) private var details

    private func open(_ f: FiledReport, me: Bool) {
        let who = store.work.reports.first { $0.id == f.recipe }?.who ?? "", to = me ? AppSettings.workEmail : store.knowHow.address(for: who) ?? ""
        mail = OutgoingMail(to: to.isEmpty ? [] : [to], subject: f.title, body: f.text)
    }
    private func sent(_ f: FiledReport) {
        store.sent(f.text, to: store.work.reports.first { $0.id == f.recipe }?.who ?? "People who get this report", projects: store.followedPages.map(\.name).filter { Subject.names($0, in: f.text) })
        sentIt = true; Platform.announce("Kept")
    }

    var body: some View {
        TalkScroll { _ in
            VStack(alignment: .leading, spacing: 18) {
                if let f = store.work.filed.first(where: { $0.id == id }) {
                    VStack(alignment: .leading, spacing: 4) {
                        if pageTop?.big != true { BigTitle(f.title, wide: wide) }
                        Text(ReportDay.words(f.at)).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    }
                    if !details {
                        PageMoveView(move: store.move(report: f, mail: { open(f, me: $0) }, sent: { sent(f) }))
                        if f.advice == nil {
                            Text("What it says").font(Theme.Pic.text).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                            FiledWords(report: f) { o in UndoCenter.shared.telling = Tell(who: o.who, project: "", words: o.words, subject: o.title) }
                        }
                        if let notice { Text(notice).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                        ShowDetails { push(.details(.filed(id))) }
                    } else {
                    DetailsHead()
                    FiledWords(report: f) { o in UndoCenter.shared.telling = Tell(who: o.who, project: "", words: o.words, subject: o.title) }
                    WrapRow {
                        Button("Email it") { mail = OutgoingMail(to: AppSettings.workEmail.isEmpty ? [] : [AppSettings.workEmail], subject: f.title, body: f.text) }.buttonStyle(SmallButtonStyle(primary: f.advice == nil))
                        Button(copied ? "Copied" : "Copy") { Platform.pasteboardString = f.text; copied = true; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false))
                        if f.advice == nil, !sentIt { Button("I sent this") { store.sent(f.text, to: store.work.reports.first { $0.id == f.recipe }?.who ?? "People who get this report", projects: store.followedPages.map(\.name).filter { Subject.names($0, in: f.text) }); sentIt = true; Platform.announce("Kept") }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Jonas tells you when something in it stops being true") }
                    }
                    if let notice { Text(notice).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                    HStack(spacing: 6) {
                        if let r = f.recipe, store.work.reports.contains(where: { $0.id == r }) { WordButton("Change what it says \u{203A}", quiet: true) { push(.recipe(r)) } }
                        WordButton("Delete", quiet: true) { store.dropFiled(id); dismiss() }
                    }
                    }
                } else { Text("This report was deleted.").font(Theme.Pic.answer).foregroundStyle(Theme.inkSecondary) }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 24).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().navigationTitle("").inlineTitle()
        .toolbar { if let f = store.work.filed.first(where: { $0.id == id }) { ToolbarItem(placement: .primaryAction) { ShareLink(item: f.text, subject: Text(f.title)) { Text("Share").font(Theme.Pic.button) } } } }
        .onAppear { store.sawReport(id) }
        .mailing($mail, notice: { notice = $0 }, outcome: { notice = $0 })
    }
}

/// Every finished report, newest first, found by any word in it.
struct OldReportsPage: View {
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var query = ""

    private struct Group: Identifiable { var id: String; var list: [FiledReport] }

    private var groups: [Group] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        let all = store.work.filed.filter { f in let t = (f.title + " " + f.text).lowercased(); return words.allSatisfy { t.contains($0) } }.sorted { $0.at > $1.at }
        var out: [Group] = []
        for f in all { let k = f.at.formatted(.dateTime.month(.wide).year()); if out.last?.id == k { out[out.count - 1].list.append(f) } else { out.append(.init(id: k, list: [f])) } }
        return out
    }

    var body: some View {
        let g = groups
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                BigTitle("Old reports", wide: wide)
                if !store.work.filed.isEmpty {
                    TextField("Find a word in any report", text: $query).textFieldStyle(.plain).font(Theme.Pic.plain).padding(.horizontal, 14).frame(minHeight: 48)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                }
                if g.isEmpty { Text(query.isEmpty ? "Reports are kept here once they\u{2019}re written." : "No report has those words.").font(Theme.Pic.answer).foregroundStyle(Theme.inkSecondary) }
                ForEach(g) { x in
                    VStack(alignment: .leading, spacing: 0) {
                        PicLabel(x.id.uppercased()).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                        ForEach(Array(x.list.enumerated()), id: \.element.id) { n, f in
                            if n > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                            FrontRow(title: f.title, under: ReportDay.words(f.at) + (f.seenAt == nil ? ". Not read yet" : ""), plain: true, open: { push(.filed(f.id)) })
                        }
                    }
                }
            }
            .padding(.horizontal, wide ? 28 : 18).padding(.top, 12).padding(.bottom, 24).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().navigationTitle("").inlineTitle()
    }
}

/// On Today: what came, ready to read.
struct ReportsReady: View {
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var runner = ReportRunner.shared

    var body: some View {
        let new = store.unreadReports
        if !new.isEmpty || runner.writing != nil {
            VStack(alignment: .leading, spacing: 0) {
                PicLabel(new.isEmpty ? "BEING WRITTEN" : new.count == 1 ? "1 REPORT IS READY" : "\(new.count) REPORTS ARE READY").padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                ForEach(new.prefix(3)) { f in
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                    FrontRow(title: f.advice?.headline ?? f.title, under: f.advice == nil ? ReportDay.words(f.at) : f.title, step: "Read", plain: true, open: { push(.filed(f.id)) }, act: { push(.filed(f.id)) })
                }
                if new.count > 3 { WordButton("\(new.count - 3) more \u{203A}", quiet: true) { push(.oldReports) } }
                if let w = runner.writing, let r = store.work.reports.first(where: { $0.id == w }) { HStack(spacing: 10) { ProgressView(); Text("Writing \(r.title)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }.padding(.vertical, 10) }
            }
            .padding(.top, 26).frame(maxWidth: 760, alignment: .leading)
        }
    }
}
