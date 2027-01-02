import SwiftUI

/// Both addresses, one time (0.83, drawing 111).
struct EmailSettings: View {
    @State private var from = AppSettings.sendFrom
    @State private var to = AppSettings.workEmail

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 2) {
                    BigTitle("Email")
                    Text("Once here, and you\u{2019}re never asked again.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                }
                field("Send from", $from, Platform.isMac ? "On iPhone and iPad, the account Mail uses for what you write here. On this Mac, Mail picks it." : "The account Mail uses for every email you write here. It has to be set up in Apple Mail on this \(Platform.deviceWord).") { AppSettings.sendFrom = $0 }
                field("Send to me at", $to, "Where \u{201C}Email it to me\u{201D} goes, everywhere in the app.") { AppSettings.workEmail = $0 }
                Text("Kept in your iCloud Keychain, so your other devices have them too. Never sent to the AI.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(18).frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
        .screenBackground().navigationTitle("").inlineTitle()
    }

    private func field(_ name: String, _ words: Binding<String>, _ under: String, _ keep: @escaping (String) -> Void) -> some View {
        let t = words.wrappedValue.trimmingCharacters(in: .whitespaces), wrong = !t.isEmpty && !(t.contains("@") && t.contains("."))
        return VStack(alignment: .leading, spacing: 7) {
            Text(name).font(Theme.Pic.text).foregroundStyle(Theme.ink)
            TextField(name, text: words, prompt: Text("you@example.com").foregroundStyle(Theme.inkSecondary)).textFieldStyle(.plain).emailContent().font(Theme.Pic.plain).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).frame(minHeight: 50)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(wrong ? Theme.warning : Theme.outline, lineWidth: 1))
                .onChange(of: words.wrappedValue) { _, now in
                    let n = now.trimmingCharacters(in: .whitespaces)
                    if n.isEmpty || n.contains("@") && n.contains(".") { keep(n) }
                }
            Text(wrong ? "That doesn\u{2019}t look like an email address yet." : under).font(Theme.Pic.sub).foregroundStyle(wrong ? Theme.warning : Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
