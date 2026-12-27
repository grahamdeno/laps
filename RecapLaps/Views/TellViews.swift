import SwiftUI

/// The words for someone a change touches (0.31): over the page on iPhone, beside it on iPad and Mac. The user reads them, changes them, and presses Send
/// in Mail or Teams; the app sends nothing.
struct TellPanel: View {
    let tell: Tell
    var beside = false
    let close: () -> Void
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.openURL) private var openURL
    @State private var words = ""
    @State private var teams = false
    @State private var mail: OutgoingMail?
    @State private var said: String?

    var body: some View {
        let address = store.knowHow.address(for: tell.who)
        VStack(alignment: .leading, spacing: 14) {
            if beside {
                HStack {
                    PicLabel("TELL \(Tell.first(tell.who).uppercased())")
                    Spacer()
                    Button("Close", action: close).font(Theme.Pic.subStrong).foregroundStyle(Theme.link).buttonStyle(.plain).frame(minHeight: 44)
                }
                .padding(.vertical, -14)
            }
            HStack(spacing: 12) {
                Text("To \(Tell.first(tell.who))").font(Theme.Pic.text).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                chip("Mail", !teams) { teams = false }
                chip("Teams", teams) { teams = true }
            }
            .frame(minHeight: 46)
            TextField("What to say", text: $words, axis: .vertical).textFieldStyle(.plain).font(Theme.Pic.buttonWide.weight(.regular)).foregroundStyle(Theme.ink)
                .padding(16)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            if let said { Text(said).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary) }
            else if teams, address == nil { Text("Teams needs \(Tell.first(tell.who))'s work address. Add it in People.").font(Theme.Pic.sub).foregroundStyle(Theme.warning) }
            Spacer(minLength: 0)
            Button {
                if teams { if let address, let u = TeamsLink.chat(to: address, message: words) { openURL(u) } }
                else { mail = OutgoingMail(to: address.map { [$0] } ?? [], subject: tell.subject, body: words) }
            } label: { Text(teams ? "Open in Teams" : "Open in Mail").frame(maxWidth: .infinity) }
                .buttonStyle(PrimaryButtonStyle()).disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || teams && address == nil)
            Text("You press Send").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 20).padding(.top, beside ? 28 : 26).padding(.bottom, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background((beside ? Theme.surface : Theme.ground).ignoresSafeArea())
        .onAppear { words = tell.words }
        .mailing($mail, notice: { said = $0 }, outcome: { said = $0; if $0 == "Sent" { close() } })
    }

    private func chip(_ t: String, _ on: Bool, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            Text(t).font(Theme.Pic.subStrong).foregroundStyle(Theme.ink).padding(.horizontal, 14).frame(minHeight: 40)
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(on ? Theme.link : Theme.outline, lineWidth: on ? 2.5 : 1.5))
                .contentShape(Rectangle().inset(by: -3))
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
