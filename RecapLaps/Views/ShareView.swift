import SwiftUI

/// "Who is it for?" (0.31, from the approved picture): one page for everything a project can tell someone. Words, one page and the choice of reader are here;
/// slides and the story open their own page with the same reader.
struct ShareView: View {
    let project: String
    var wide = false
    let push: (DeskRoute) -> Void
    @EnvironmentObject private var store: MeetingStore
    @AppStorage("shareFor") private var readerRaw = ShareWords.Reader.boss.rawValue
    @State private var form: Form4 = .words
    @State private var editing = false
    @State private var words = ""
    @State private var copied = false
    @State private var report = false
    @State private var snapshot = false

    enum Form4: String, CaseIterable { case words = "Words", page = "One page", slides = "Slides", story = "Story" }

    private var reader: ShareWords.Reader { ShareWords.Reader(rawValue: readerRaw) ?? .boss }

    var body: some View {
        if let page = store.project(named: project) {
            let parts = ShareWords.parts(page, for: reader, actions: store.rankedActions(for: page.name).map { (item: $0.item, meeting: $0.meeting) }, signals: store.statusSignals(page))
            let text = editing ? words : ShareWords.plain(parts)
            ScrollView {
                VStack(alignment: .leading, spacing: wide ? 16 : 14) {
                    BigTitle("Who is it for?", wide: wide)
                    PicSegments(choices: ShareWords.Reader.allCases.map(\.rawValue), picked: $readerRaw, wide: wide)
                    if wide {
                        HStack(alignment: .top, spacing: 18) {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) { ForEach(Form4.allCases, id: \.self) { tile($0) } }.frame(maxWidth: .infinity)
                            VStack(spacing: 14) { made(page, parts) }.frame(maxWidth: .infinity)
                        }
                    } else {
                        HStack(spacing: 10) { ForEach(Form4.allCases, id: \.self) { tile($0) } }
                        made(page, parts)
                    }
                }
                .padding(.horizontal, wide ? 28 : 18).padding(.top, wide ? 16 : 12).padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) { if form == .words { sendBar(text) } }
            .screenBackground().deskPageTitle("Share")
            .onChange(of: readerRaw) { _, _ in editing = false }
            .sheet(isPresented: $report) { StatusReportView(name: page.name).environmentObject(store).sheetStyle() }
            .sheet(isPresented: $snapshot) { SnapshotView(name: page.name).environmentObject(store).sheetStyle() }
        } else {
            Text("There's no page for \(project) any more.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).padding(20).screenBackground()
        }
    }

    // MARK: The four forms

    private func tile(_ f: Form4) -> some View {
        Button {
            switch f {
            case .words, .page: form = f
            case .slides: push(.make(.slides, project))
            case .story: push(.make(.story, project))
            }
        } label: {
            VStack(spacing: 7) {
                FormPicture(form: f).frame(width: 50, height: 44)
                Text(f.rawValue).font(wide ? Theme.Pic.text : Theme.Pic.face).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.vertical, wide ? 22 : 10).padding(.horizontal, 3).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(form == f ? Theme.link : Theme.outline, lineWidth: form == f ? 2.5 : 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(form == f ? .isSelected : [])
        .accessibilityHint(f == .slides || f == .story ? "Opens its page" : "")
    }

    @ViewBuilder private func made(_ page: ProjectStatus, _ parts: [ShareWords.Part]) -> some View {
        if form == .page { OnePageMaker(page: page) } else {
            VStack(alignment: .leading, spacing: 14) {
                if editing {
                    TextField("What to say", text: $words, axis: .vertical).textFieldStyle(.plain).font(Theme.Pic.mail).foregroundStyle(Theme.ink)
                } else {
                    VStack(alignment: .leading, spacing: 25) { ForEach(parts) { part($0, page) } }
                }
            }
            .padding(wide ? 26 : 16).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            .contentShape(Rectangle())
            .onTapGesture { change(parts) }
            .accessibilityAction(named: "Change the words") { change(parts) }
            if !wide { VStack(spacing: 0) {
                word(editing ? "Start over" : "Change the words") { if editing { editing = false } else { change(parts) } }
                word("The whole status report") { report = true }
                word("On one screen") { snapshot = true }
            }
            .frame(maxWidth: .infinity) }
        }
    }

    private func change(_ parts: [ShareWords.Part]) {
        guard !editing else { return }
        words = ShareWords.plain(parts)
        editing = true
    }

    @ViewBuilder private func part(_ p: ShareWords.Part, _ page: ProjectStatus) -> some View {
        if let id = p.unsure {
            Menu {
                Button("It's right") { store.editProject(page.name, label: "Confirmed") { s in if let i = s.items.firstIndex(where: { $0.id == id }) { s.items[i].confirmed = true } } }
                Button("Leave it out") { words = ShareWords.plain(ShareWords.parts(page, for: reader, actions: store.rankedActions(for: page.name).map { (item: $0.item, meeting: $0.meeting) }, signals: store.statusSignals(page)).filter { $0.unsure != id }); editing = true }
            } label: {
                Text(p.lead).underline(true, pattern: .dash).font(Theme.Pic.buttonWide).foregroundStyle(Theme.warning).multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain).fixedSize(horizontal: false, vertical: true)
            .accessibilityHint("Say if it's right, or leave it out")
        } else {
            (Text(p.lead + (p.lead.isEmpty ? "" : " ")).font(Theme.Pic.mail.weight(.bold)) + Text(p.text).font(Theme.Pic.mail)).foregroundStyle(Theme.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func word(_ t: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Text(t).font(Theme.Pic.button).foregroundStyle(Theme.link).frame(minHeight: 44).padding(.horizontal, 20).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    // MARK: Send

    private func sendBar(_ text: String) -> some View {
        HStack(spacing: 9) {
            if wide {
                ShareLink(item: text) { Text("Send") }.buttonStyle(SmallButtonStyle(primary: true))
                copyButton(text)
                Menu("More") {
                    Button(editing ? "Start over" : "Change the words") { if editing { editing = false } else { words = text; editing = true } }
                    Button("The whole status report") { report = true }
                    Button("On one screen") { snapshot = true }
                }
                .menuStyle(.button).buttonStyle(SmallButtonStyle(primary: false)).fixedSize()
                Spacer(minLength: 0)
            } else {
                ShareLink(item: text) { Text("Send").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity) }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(.horizontal, wide ? 28 : 18).padding(.top, 8).padding(.bottom, wide ? 24 : 10)
        .background(Theme.ground)
    }

    private func copyButton(_ text: String) -> some View {
        Button(copied ? "Copied" : "Copy") { Platform.pasteboardString = text; copied = true; Platform.announce("Copied") }
            .buttonStyle(SmallButtonStyle(primary: false)).keyboardShortcut("c", modifiers: [.command, .shift])
            .onChange(of: text) { _, _ in copied = false }
    }
}

/// The small drawing on each form.
private struct FormPicture: View {
    let form: ShareView.Form4
    var body: some View {
        Canvas { c, size in
            let mid = size.width / 2
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color) { c.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(color)) }
            switch form {
            case .words: for i in 0..<5 { box(mid - 20, CGFloat(i) * 9, 40, 3, 0, Theme.inkSecondary) }
            case .page: box(mid - 17, 0, 34, 14, 3, Theme.accent); box(mid - 17, 20, 34, 24, 3, Theme.outline)
            case .slides: box(mid - 25, 7, 50, 30, 5, Theme.accent)
            case .story:
                box(mid - 1.5, 6, 3, 32, 0, Theme.accent)
                for y in [6.0, 22.0, 38.0] { c.fill(Path(ellipseIn: CGRect(x: mid - 5.5, y: CGFloat(y) - 5.5, width: 11, height: 11)), with: .color(Theme.accent)) }
            }
        }
        .accessibilityHidden(true)
    }
}
