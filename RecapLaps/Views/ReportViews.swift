import SwiftUI

/// Ask for any report, and the ones the user keeps (0.39, drawing approved 2026-12-28).
struct ReportDesk: View {
    var wide = false
    /// One of the user's own, written as the page opens.
    var start: UUID?
    @EnvironmentObject private var store: MeetingStore
    @ObservedObject private var writer = ReportWriter.shared
    @State private var words = ""
    /// The kept report on screen.
    @State private var from: UUID?
    @State private var begun = false
    @FocusState private var typing: Bool

    private var showing: Bool { writer.working || writer.out != nil }

    var body: some View {
        Group {
            if wide {
                HStack(alignment: .top, spacing: 18) {
                    VStack(alignment: .leading, spacing: 14) { ask; yours }.frame(maxWidth: showing ? 350 : 620)
                    if showing { result }
                }
            } else if showing {
                Button { writer.clear(); from = nil } label: { Label("Ask for another", systemImage: "chevron.left") }.buttonStyle(SmallButtonStyle(primary: false))
                result
            } else { ask; yours }
        }
        .onAppear {
            guard !begun else { return }
            begun = true
            if let d = writer.draft { writer.draft = nil; writer.clear(); words = d; return }
            // Today's "Write it" comes here with one to write; anything left from last time makes way.
            if let r = store.work.reports.first(where: { $0.id == start }) { writer.clear(); write(r) } else if let start, !store.work.reports.contains(where: { $0.id == start }) { writer.problem = "That report was deleted." }
        }
    }

    private var ask: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ask for a report").font(Theme.Pic.text).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            TextField("The last 3 days on a project: work done, blockers, and milestones for the next month", text: $words, axis: .vertical).lineLimit(3...7).textFieldStyle(.plain).font(Theme.Pic.plain)
                .focused($typing).submitLabel(.send).returnSends($words, go)
                .padding(.horizontal, 15).padding(.vertical, 12)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                .accessibilityLabel("What the report should cover")
            Button("Write it", action: go).buttonStyle(SmallButtonStyle(primary: true)).disabled(writer.working || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let p = writer.problem { Text(p).font(Theme.Pic.sub).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            Text("Your words go to the AI, then the records from those days that it covers.").font(Theme.caption).foregroundStyle(Theme.inkSecondary)
        }
        .glassCard()
    }

    @ViewBuilder private var yours: some View {
        let list = store.work.reports
        if !list.isEmpty {
            Text("YOURS").sectionLabel()
            VStack(spacing: 9) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, r in
                    HStack(spacing: 4) {
                        Button { write(r) } label: {
                            PicRow(title: r.title, detail: r.detail, first: i == 0) {
                                Image(systemName: r.everyWeeks == nil ? "doc.text" : "arrow.triangle.2.circlepath").font(Theme.callout).foregroundStyle(Theme.link).frame(width: 24)
                            } end: { EmptyView() }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityHint("Writes it again from what\u{2019}s true now").disabled(writer.working)
                        Menu {
                            ForEach([0, 1, 2], id: \.self) { w in Button(ReportDesk.often(w)) { change(r, w) } }
                            Button("Delete", role: .destructive) { store.dropReport(r.id) }
                        } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                            .foregroundStyle(Theme.inkSecondary).accessibilityLabel("More for \(r.title)")
                    }
                }
            }
            .glassCard()
        }
    }

    @ViewBuilder private var result: some View {
        if let o = writer.out {
            WrittenReportView(report: o, kept: from, change: { said in
                words = writer.ask + "\nChange: " + said
                from = nil
                go()
            }, keep: { w in
                let r = KeptReport(title: o.plan.title, ask: writer.ask, everyWeeks: w == 0 ? nil : w)
                store.keepReport(r)
                from = r.id
            })
        } else {
            HStack(spacing: 12) { ProgressView(); Text("Reading your records for it").font(Theme.Pic.plain).foregroundStyle(Theme.inkSecondary) }
                .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading).glassCard()
        }
    }

    static func often(_ w: Int) -> String { w == 0 ? "Only when I ask" : w == 1 ? "Every week" : "Every \(w) weeks" }

    private func change(_ r: KeptReport, _ w: Int) {
        var n = KeptReport(title: r.title, ask: r.ask, everyWeeks: w == 0 ? nil : w)
        n.id = r.id
        func put(_ x: KeptReport) { store.changeWork { b in if let i = b.reports.firstIndex(where: { $0.id == x.id }) { b.reports[i] = x; b.reports[i].changedAt = Date() } } }
        put(n)
        UndoCenter.shared.record("\(ReportDesk.often(w)): \(r.title)") { put(r) }
    }

    private func go() {
        let w = words
        typing = false
        from = nil
        Task { await writer.write(w, store: store) }
    }

    private func write(_ r: KeptReport) {
        words = r.ask
        from = r.id
        Task {
            await writer.write(r.ask, store: store)
            // Only one that was really written counts as this time's.
            if writer.out != nil, writer.ask == r.ask.trimmingCharacters(in: .whitespacesAndNewlines) { store.ranReport(r.id) }
        }
    }
}

/// What came back: what it understood, the report, and what to do with it.
private struct WrittenReportView: View {
    let report: WrittenReport
    let kept: UUID?
    let change: (String) -> Void
    let keep: (Int) -> Void
    @EnvironmentObject private var store: MeetingStore
    @State private var changing = false
    @State private var keeping = false
    @State private var said = ""
    @State private var copied = false
    @State private var sentIt = false
    @State private var mail: OutgoingMail?
    @State private var notice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(report.plan.title).font(Theme.Pic.big).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            FlowButtons {
                ForEach(report.plan.chips, id: \.self) { Text($0).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).padding(.horizontal, 12).padding(.vertical, 7).background(Capsule().fill(Theme.selected)) }
            }
            .accessibilityElement(children: .combine).accessibilityLabel("Covers " + report.plan.chips.joined(separator: ", "))
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(report.sections.enumerated()), id: \.offset) { _, s in section(s) }
                ForEach(report.quiet, id: \.self) { Text($0).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true) }
                buttons
                if let notice { Text(notice).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
                if changing { changer }
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
            if keeping, kept == nil { keeper }
        }
        .frame(maxWidth: 760, alignment: .leading)
        .mailing($mail, notice: { notice = $0 }, outcome: { notice = $0 })
    }

    private func section(_ s: WrittenReport.Section) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(s.head).font(Theme.Pic.text).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            if s.lines.isEmpty { Text("Nothing heard").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            ForEach(Array(s.lines.enumerated()), id: \.offset) { _, l in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\u{2022}").accessibilityHidden(true)
                    (Text(l.text).foregroundColor(Theme.ink) + Text(l.note.isEmpty ? "" : "  " + l.note).foregroundColor(Theme.inkSecondary)).fixedSize(horizontal: false, vertical: true)
                }
                .font(Theme.Pic.plain).foregroundStyle(Theme.ink)
            }
        }
        .textSelection(.enabled)
    }

    private var buttons: some View {
        FlowButtons {
            Button(copied ? "Copied" : "Copy") { Platform.pasteboardString = report.text; copied = true; Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: true))
            Button("Email") { mail = OutgoingMail(to: [], subject: report.plan.title, body: report.text) }.buttonStyle(SmallButtonStyle(primary: false))
            if !sentIt { Button("I sent this") { store.sent(report.text, to: "People who get this report", projects: report.plan.projects); sentIt = true; Platform.announce("Kept") }.buttonStyle(SmallButtonStyle(primary: false)).accessibilityHint("Jonas tells you when something in it stops being true") }
            Button("Change it") { changing.toggle() }.buttonStyle(SmallButtonStyle(primary: false))
            if kept == nil { Button("Keep it") { keeping.toggle() }.buttonStyle(SmallButtonStyle(primary: false)) }
        }
    }

    private var changer: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Say what to change", text: $said, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain).font(Theme.Pic.plain).submitLabel(.send).returnSends($said, send)
                .padding(.horizontal, 15).padding(.vertical, 10).frame(minHeight: 52)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
            Button("Write it again", action: send).buttonStyle(SmallButtonStyle(primary: true)).disabled(said.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func send() {
        let t = said.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        said = ""; changing = false
        change(t)
    }

    private var keeper: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Keep this report").font(Theme.Pic.text).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text("It\u{2019}s written fresh each time, from what\u{2019}s true that day.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
            FlowButtons { ForEach([0, 1, 2], id: \.self) { w in Button(ReportDesk.often(w)) { keep(w); keeping = false }.buttonStyle(SmallButtonStyle(primary: false)) } }
            Text("When one is due, it waits for you on Today. Nothing is sent.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
        }
        .glassCard()
    }
}
