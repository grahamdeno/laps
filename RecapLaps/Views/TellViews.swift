import SwiftUI

/// The words for someone a change touches (0.31): over the page on iPhone, beside it on iPad and Mac. The user reads them, changes them, and presses Send
/// in Mail or Teams; the app sends nothing.
struct TellPanel: View {
    let tell: Tell
    var beside = false
    /// Part of a page about who to tell: as tall as its words, with nothing to close (0.31).
    var inPage = false
    let close: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.openURL) private var openURL
    @State private var words = ""
    /// Teams first: a quick question to a teammate is a message, not an email (product owner, 2026-12-27). The last way used is kept for each person.
    @State private var teams = true
    @State private var typed = ""
    @State private var mail: OutgoingMail?
    @State private var said: String?

    var body: some View {
        // Never a message to the user themself, whatever led here (0.68).
        if store.isMe(tell.who) {
            VStack(alignment: .leading, spacing: 14) {
                if !inPage { HStack { Spacer(); Button("Close", action: close).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) } }
                Text("This one is yours, so there\u{2019}s nobody to write to.").font(Theme.Pic.text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if !inPage { Spacer(minLength: 0) }
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading).background((beside ? Theme.surface : Theme.ground).ignoresSafeArea(edges: inPage ? [] : .all))
        } else { message }
    }

    private var message: some View {
        let address = store.knowHow.address(for: tell.who)
        return VStack(alignment: .leading, spacing: 14) {
            if beside {
                HStack {
                    PicLabel("TELL \(Tell.first(tell.who).uppercased())")
                    Spacer()
                    if !inPage { Button("Close", action: close).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) }
                }
                .padding(.vertical, inPage ? 0 : -14)
            }
            HStack(spacing: 12) {
                Text("To \(Tell.first(tell.who))").font(Theme.Pic.text).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                chip("Teams", teams) { pick(true) }
                chip("Mail", !teams) { pick(false) }
                #if os(macOS)
                // A Mac's sheet can't be pulled down, so without this it couldn't be left (0.74).
                if !beside, !inPage { Button("Close", action: close).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44) }
                #endif
            }
            .frame(minHeight: 46)
            TextField("What to say", text: $words, axis: .vertical).textFieldStyle(.plain).font(Theme.Pic.buttonWide.weight(.regular)).foregroundStyle(Theme.ink)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            if let said { Text(said).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            else if teams, address == nil {
                Text("Teams needs \(Tell.first(tell.who))\u{2019}s work address, once.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                HStack(spacing: 8) {
                    TextField("Work address", text: $typed, prompt: Text(verbatim: "name@work.com").foregroundStyle(Theme.inkSecondary)).emailContent().textFieldStyle(.plain).font(Theme.Pic.plain).padding(.horizontal, 14).frame(minHeight: 44)
                        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.outline, lineWidth: 1.5))
                    Button("Save") { if !store.setAddress(typed, for: tell.who) { said = "That doesn\u{2019}t look like an address." } }.buttonStyle(SmallButtonStyle(primary: false, compact: true)).disabled(!typed.contains("@"))
                }
            }
            if !inPage { Spacer(minLength: 0) }
            Button {
                if teams { if let address, let u = TeamsLink.chat(to: address, message: words) { Platform.pasteboardString = words; openURL(u); opened(); close() } }
                else { mail = OutgoingMail(to: address.map { [$0] } ?? [], subject: tell.subject, body: words) }
            } label: { Text(teams ? "Open in Teams" : "Open in Mail").frame(maxWidth: .infinity) }
                .buttonStyle(PrimaryButtonStyle()).disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || teams && address == nil)
            Text("You press Send").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20).padding(.top, inPage ? 20 : beside ? 28 : 26).padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: inPage ? nil : .infinity, alignment: .top)
        .background((beside ? Theme.surface : Theme.ground).ignoresSafeArea(edges: inPage ? [] : .all))
        .onAppear { words = tell.words; teams = TellWay.byTeams(tell.who) }
        .mailing($mail, notice: { said = $0 }, outcome: { said = $0; if $0 == "Opened in Mail" { opened() } else if $0 == "Sent" { tell.done?() }; if $0 == "Sent" { close() } })
    }

    /// Teams or Mail has it, and only the user knows whether it was sent: it's on their list until it's known (0.76).
    private func opened() {
        var h = Handed(title: "Send \(Tell.first(tell.who)) the message" + (tell.subject.isEmpty ? "" : " about \(Tell.lower(tell.subject))"), kind: .message, who: tell.who, project: store.project(named: tell.project)?.name ?? "", words: words)
        h.action = tell.about
        UndoCenter.shared.together("Opened for \(Tell.first(tell.who))") { tell.done?(); store.handOver(h) }
    }

    private func pick(_ t: Bool) { teams = t; TellWay.set(tell.who, byTeams: t) }

    private func chip(_ t: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Text(t).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).padding(.horizontal, 14).frame(minHeight: 40)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(on ? Theme.link : Theme.outline, lineWidth: on ? 2.5 : 1.5))
                .contentShape(Rectangle().inset(by: -3))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
