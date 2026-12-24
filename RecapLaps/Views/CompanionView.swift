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

/// On the companion device: pick the recording device, type its code, then follow the meeting and take notes.
struct CompanionView: View {
    @ObservedObject private var link = DeviceLink.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("briefMode") private var modeRaw = BriefMode.understand.rawValue
    @State private var picked: MCPeerID?
    @State private var code = ""

    var body: some View {
        NavigationStack {
            Group {
                // Once joined, the meeting stays on screen through a drop while it reconnects (0.9.2).
                if let s = link.state, link.role == .joined || link.role == .joining {
                    CompanionDesk(state: s, link: link)
                } else {
                    joining
                }
            }
            .screenBackground()
            .navigationTitle(link.state?.title ?? "Join a meeting")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(link.state != nil ? "Leave" : "Cancel") {
                        link.stop()
                        dismiss()
                    }
                }
            }
        }
        .onAppear { link.browse() }
        .onDisappear { link.stop() }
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
                            if picked == peer { Image(systemName: "checkmark").foregroundStyle(Theme.accentText) }
                        }
                        .frame(minHeight: 44)
                    }
                }
            } header: {
                Text("Recording nearby")
            } footer: {
                Text("On the recording device, open the ••• menu and tap Show on another device.")
            }
            if let peer = picked {
                Section("Code shown on the \(peer.displayName)") {
                    TextField("4 digits", text: $code)
                        .font(Theme.code(28))
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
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

    private func joined(_ s: LinkState) -> some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(s.label).font(Theme.heading()).foregroundStyle(Theme.ink)
                    Spacer()
                    Picker("Brief style", selection: $modeRaw) {
                        Text("Understand").tag(BriefMode.understand.rawValue)
                        Text("Catch up").tag(BriefMode.catchUp.rawValue)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
                ScrollView {
                    if let b = s.brief {
                        BriefView(data: b, mode: BriefMode(rawValue: modeRaw) ?? .understand)
                    } else {
                        Text("Tap Brief me when you want to understand what's being said.")
                            .font(Theme.body).foregroundStyle(Theme.inkSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
                .opacity(s.working ? 0.5 : 1)
                VStack(alignment: .leading, spacing: 4) {
                    Label(s.listening ? "Hearing on the other device" : "Recording stopped",
                          systemImage: s.listening ? "dot.radiowaves.left.and.right" : "stop.circle")
                        .font(Theme.caption.weight(.semibold))
                        .foregroundStyle(s.listening ? Theme.live : Theme.warning)
                    Text(s.hearing.isEmpty ? "…" : s.hearing).font(Theme.callout).foregroundStyle(Theme.ink).lineLimit(2)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                Button { link.briefMe() } label: {
                    Text(s.working ? "Writing…" : "Brief me")
                        .font(Theme.lapButton)
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.accent))
                    .platinumRail(cornerRadius: Theme.Radius.card)
                }
                .buttonStyle(.plain)
                .disabled(!s.listening)
                .accessibilityHint("Asks the recording device for a brief.")
            }
            NotesPanel(notes: s.notes) { link.addNote($0) }
                .frame(maxWidth: 340)
        }
        .padding(16)
    }
}
