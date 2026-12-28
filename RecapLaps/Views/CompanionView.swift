import SwiftUI
import MultipeerConnectivity

/// On the recording device: the code a companion types to join.
struct ShowOnDeviceSheet: View {
    @ObservedObject private var link = DeviceLink.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("On your other device, open Jonas and tap Follow a meeting on another device. Then type this code.")
                    .font(Theme.body).foregroundStyle(Theme.inkSecondary).multilineTextAlignment(.center)
                Text(link.code)
                    .font(Theme.code(56))
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("Code \(link.code.map(String.init).joined(separator: " "))")
                if link.connectedNames.isEmpty {
                    Label("Waiting for a device", systemImage: "antenna.radiowaves.left.and.right")
                        .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                } else {
                    Label("Connected: \(link.connectedNames.joined(separator: ", "))", systemImage: "checkmark.circle.fill")
                        .font(Theme.callout.weight(.semibold)).foregroundStyle(Theme.live)
                }
                if let p = link.problem { Text(p).font(Theme.caption).foregroundStyle(Theme.warning).multilineTextAlignment(.center) }
                Text("Devices connect directly over Wi-Fi or Bluetooth, with no server. The link ends when the meeting ends.")
                    .font(Theme.caption).foregroundStyle(Theme.inkSecondary).multilineTextAlignment(.center)
                Spacer()
            }
            .padding(24)
            .screenBackground()
            .navigationTitle("Show on another device")
            .inlineTitle()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// On the other device: type the code shown on the recording one, then the meeting is here.
struct CompanionView: View {
    @ObservedObject private var link = DeviceLink.shared
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss
    @State private var picked: MCPeerID?
    @State private var code = ""
    @FocusState private var typing: Bool
    /// The only one recording nearby needs no picking.
    private var chosen: MCPeerID? { picked.flatMap { link.nearby.contains($0) ? $0 : nil } ?? (link.nearby.count == 1 ? link.nearby.first : nil) }

    var body: some View {
        Group {
            if let e = link.ended {
                over(e)
            } else if let s = link.state, !link.needsCode, link.role == .joined || link.role == .joining {
                // Once joined, the meeting stays on screen through a drop while it reconnects (0.9.2).
                CompanionDesk(state: s, link: link, leave: close)
            } else {
                NavigationStack {
                    joining.screenBackground().navigationTitle("Join a meeting").inlineTitle()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) } }
                }
            }
        }
        .onAppear { link.ended = nil; if !Demo.isOn { link.browse() } }
        .onDisappear { link.ended = nil; link.stop() }
    }

    private func close() { dismiss() }

    /// The meeting ended: what changed, as soon as its summary arrives from the recording device through iCloud.
    @ViewBuilder private func over(_ e: DeviceLink.Ended) -> some View {
        if e.unsent.isEmpty, let id = e.id, let m = store.meeting(id), m.summary != nil, !m.isDeleted {
            SettleView(meetingID: id) { dismiss() }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text(e.title.isEmpty ? "The meeting" : e.title).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                Text(e.id == nil ? "Nothing was kept" : "It\u{2019}s over, and saved").font(Theme.Pic.question).foregroundStyle(Theme.ink)
                Text(e.id == nil ? "The recording was thrown away, or was too short to be a meeting."
                     : "The summary is being written on your other device. What changed shows here when it arrives. You can close this: it will be on Today too.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                if !e.unsent.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        PicLabel("THESE NOTES DIDN\u{2019}T REACH IT")
                        ForEach(Array(e.unsent.enumerated()), id: \.offset) { _, n in Text(n).font(Theme.callout).foregroundStyle(Theme.ink).textSelection(.enabled) }
                        Button("Copy them") { Platform.pasteboardString = e.unsent.joined(separator: "\n"); Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                    .glassCard()
                }
                if e.id != nil { PicWave(settling: true).frame(height: 90) }
                Spacer()
                Button("Close", action: close).buttonStyle(SmallButtonStyle(primary: true))
            }
            .padding(28).frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading).frame(maxWidth: .infinity)
            .screenBackground().environment(\.colorScheme, .dark)
        }
    }

    private var joining: some View {
        Form {
            Section {
                if link.nearby.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Looking for a device recording a meeting…").foregroundStyle(Theme.inkSecondary)
                    }
                }
                ForEach(link.nearby, id: \.self) { peer in
                    Button { picked = peer } label: {
                        HStack {
                            Text(peer.displayName).foregroundStyle(Theme.ink)
                            Spacer()
                            if chosen == peer { Image(systemName: "checkmark").foregroundStyle(Theme.accentText) }
                        }
                        .frame(minHeight: 44)
                    }
                }
            } header: {
                Text("Recording nearby")
            } footer: {
                Text("On the recording device, open the ••• menu and tap Show on another device.")
            }
            if let peer = chosen {
                Section("Code shown on the \(peer.displayName)") {
                    TextField("4 digits", text: $code)
                        .font(Theme.code(28))
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .focused($typing)
                        .onAppear { typing = true }
                        // The fourth digit joins.
                        .onChange(of: code) { _, c in if c.count == 4 { link.join(peer, code: c) } }
                        .onChange(of: link.problem) { _, p in if p != nil, link.state == nil || link.needsCode { code = ""; typing = true } }
                    Button("Join") { link.join(peer, code: code) }
                        .font(Theme.body.weight(.semibold))
                        .disabled(code.count != 4)
                }
            }
            if let p = link.problem {
                Section { Text(p).foregroundStyle(Theme.warning) }
            }
        }
        .scrollContentBackground(.hidden)
    }
}
