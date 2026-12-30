import SwiftUI
import UniformTypeIdentifiers

/// Settings, Clean up (0.63.2): one export, sorted outside the app, and brought back. Taken out again when it's done.
struct CleanupView: View {
    @EnvironmentObject private var store: MeetingStore
    @State private var file: URL?
    @State private var picking = false
    @State private var saving = false
    @State private var ready: CleanupChanges?
    @State private var said: String?
    @State private var busy = false
    @State private var sure = false

    var body: some View {
        DetailPage(title: "Clean up") {
            Section {
                if let file {
                    ShareLink(item: file) { Label("Share the export", systemImage: "square.and.arrow.up").frame(minHeight: 44) }
                    Button { saving = true } label: { Label("Save it to Files", systemImage: "folder").frame(minHeight: 44) }
                }
                else { Button { export() } label: { Label("Export everything", systemImage: "tray.and.arrow.up").frame(minHeight: 44) } }
            } header: { Text("1. Export") } footer: {
                Text("One file with your projects, meetings\u{2019} summaries, actions, people and Jira items. No transcripts, email addresses, photos, voices or keys. Then leave Jonas alone on every device until the import.")
            }
            Section {
                Button { picking = true } label: { Label("Choose the file that came back", systemImage: "tray.and.arrow.down").frame(minHeight: 44) }
                if let c = ready {
                    if let n = c.note, !n.isEmpty { Text(n).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                    ForEach(Cleanup.counts(c)) { r in
                        HStack { Text(r.name).foregroundStyle(Theme.ink); Spacer(); Text("\(r.was) to \(r.now)").foregroundStyle(Theme.inkSecondary).monospacedDigit() }.accessibilityElement(children: .combine)
                    }
                    Button { apply(c) } label: { Text("Apply it").font(Theme.Pic.buttonWide).frame(maxWidth: .infinity, minHeight: 44) }.disabled(busy)
                }
            } header: { Text("2. Import") } footer: { Text("Nothing changes until you tap Apply it. A full copy is kept first. Anything you changed since the export stays as you left it.") }
            if store.canPutCleanupBack {
                Section { Button("Put everything back", role: .destructive) { sure = true }.frame(minHeight: 44) } footer: { Text("As it was before the import. What you did after it stays.") }
            }
            if busy { HStack(spacing: 10) { ProgressView(); Text("Working").foregroundStyle(Theme.inkSecondary) } }
            if let said { Text(said).font(Theme.callout).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { r in
            guard case .success(let url) = r else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { ready = try store.readCleanup(Data(contentsOf: url)); said = nil } catch { ready = nil; said = "That isn\u{2019}t the cleanup file, or it\u{2019}s damaged. Nothing was changed." }
        }
        .fileMover(isPresented: $saving, file: file) { r in
            // Moved, so there's nothing left here to share.
            if case .success = r { file = nil; said = "Saved. Don\u{2019}t change anything in Jonas until the import." }
        }
        .confirmationDialog("Put everything back?", isPresented: $sure, titleVisibility: .visible) {
            Button("Put it back", role: .destructive) { run("Everything is as it was before the import.") { try store.putCleanupBack() } }
        }
    }

    private var blocked: String? {
        if ActiveMeeting.shared.session != nil { return "A meeting is being recorded. Do this after it." }
        if !store.projectsReady { return "Your projects are still arriving from iCloud. Try again in a minute." }
        return nil
    }

    private func export() {
        if let blocked { said = blocked; return }
        run("Ready. Share it, then don\u{2019}t change anything in Jonas until the import.") { file = try store.exportCleanup() }
    }

    private func apply(_ c: CleanupChanges) {
        if let blocked { said = blocked; return }
        run("Done. Give your other devices a few minutes with Jonas open to catch up.") { try store.applyCleanup(c); ready = nil }
    }

    private func run(_ done: String, _ work: @escaping () throws -> Void) {
        busy = true; said = nil
        Task {
            // So "Working" shows first.
            try? await Task.sleep(nanoseconds: 100_000_000)
            do { try work(); said = done } catch { said = "That didn\u{2019}t work, and nothing was changed. \(error.localizedDescription)" }
            busy = false
        }
    }
}
