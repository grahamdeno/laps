import SwiftUI
import MultipeerConnectivity

/// On the recording device: the code a companion types to join.
struct ShowOnDeviceSheet: View {
    @ObservedObject private var link = DeviceLink.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("On your other device, open Jonas and tap Follow a meeting. On an iPhone it\u{2019}s in Meetings. Then type this code.")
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

/// On the other device: the code shown on the recording one (0.31, drawing approved 2026-12-27). The fourth digit joins.
struct JoinCard: View {
    let cancel: () -> Void
    @ObservedObject private var link = DeviceLink.shared
    @State private var picked: MCPeerID?
    @State private var code = ""
    @FocusState private var typing: Bool
    /// The only one recording nearby needs no picking.
    private var chosen: MCPeerID? { picked.flatMap { link.nearby.contains($0) ? $0 : nil } ?? (link.nearby.count == 1 ? link.nearby.first : nil) }
    private var joining: Bool { code.count == 4 && link.problem == nil }
    private var word: String { chosen?.displayName ?? (Demo.isOn ? "iPhone" : "") }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Follow a meeting").font(Theme.Pic.big).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            devices
            if !word.isEmpty {
                Text("Type the code on your \(word)").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                boxes
                // The fourth digit joins; this says so while the two find each other (0.35).
                if joining { HStack(spacing: 10) { ProgressView(); Text("Joining \(word)").font(Theme.Pic.text).foregroundStyle(Theme.ink) }.accessibilityElement(children: .combine) }
            }
            if let p = link.problem { Text(p).font(Theme.Pic.subStrong).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true) }
            Button("Cancel", action: cancel).buttonStyle(SmallButtonStyle(primary: false)).keyboardShortcut(.cancelAction)
        }
        .padding(28).frame(maxWidth: 480, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .screenBackground()
        .onChange(of: link.problem) { _, p in if p != nil { code = ""; typing = true } }
    }

    @ViewBuilder private var devices: some View {
        if link.nearby.isEmpty, !Demo.isOn {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) { ProgressView(); Text("Looking for a device that\u{2019}s recording").font(Theme.Pic.text).foregroundStyle(Theme.ink) }
                Text("On that one, open the \u{2022}\u{2022}\u{2022} menu and tap Show on another device.").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).glassCard()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if Demo.isOn { device("iPhone", on: true, first: true) }
                ForEach(Array(link.nearby.enumerated()), id: \.element) { n, p in
                    Button { picked = p; code = ""; typing = true } label: { device(p.displayName, on: p == chosen, first: n == 0).contentShape(Rectangle()) }.buttonStyle(.plain)
                        .accessibilityAddTraits(p == chosen ? .isSelected : [])
                }
            }
            .glassCard()
        }
    }

    private func device(_ name: String, on: Bool, first: Bool) -> some View {
        PicRow(title: name, detail: "Recording nearby", first: first) { EmptyView() } end: {
            if on { Pic(.check, 18, color: Theme.onButton).frame(width: 32, height: 32).background(Circle().fill(Theme.button)) }
        }
    }

    /// Four boxes over one field, so typing, pasting and VoiceOver all work as in any field.
    private var boxes: some View {
        let digits = Array(code)
        return HStack(spacing: 12) {
            ForEach(0..<4, id: \.self) { n in
                let next = n == min(digits.count, 3) && typing
                Text(n < digits.count ? String(digits[n]) : " ").font(Theme.code(36)).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, minHeight: 78)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).fill(Theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(next ? Theme.link : Theme.outline, lineWidth: next ? 2.5 : 1.5))
            }
        }
        .accessibilityHidden(true)
        .overlay {
            TextField("", text: $code).textFieldStyle(.plain).focused($typing)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .foregroundStyle(Color.clear).tint(Color.clear).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                .accessibilityLabel("Code, 4 digits")
        }
        .onTapGesture { typing = true }
        .onAppear { if Demo.isOn { code = "04" }; typing = true }
        .onChange(of: code) { _, c in
            let clean = String(c.filter(\.isNumber).prefix(4))
            if clean != c { code = clean; return }
            if clean.count == 4, let p = chosen { typing = false; link.join(p, code: clean); Platform.announce("Joining") }
        }
    }
}

/// The code, over the page. Once it's in, the meeting opens full screen.
struct JoinSheet: View {
    let joined: () -> Void
    @ObservedObject private var link = DeviceLink.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        JoinCard { dismiss() }
            .onAppear { if !Demo.isOn { link.browse() } }
            .onDisappear { if link.role != .joined { link.stop() } }
            .onChange(of: link.role) { _, r in if r == .joined { joined() } }
    }
}

/// The meeting on the other device, once the code is in.
struct CompanionView: View {
    @ObservedObject private var link = DeviceLink.shared
    @EnvironmentObject private var store: MeetingStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let e = link.ended {
                over(e).preferredColorScheme(.dark)
            } else if link.needsCode {
                JoinCard(cancel: close)
            } else if let s = link.state {
                // The meeting stays on screen through a drop while it reconnects (0.9.2).
                CompanionDesk(state: s, link: link, leave: close).preferredColorScheme(.dark)
            } else {
                VStack(spacing: 14) {
                    ProgressView()
                    Text(link.problem ?? "Opening the meeting").font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                    Button("Close", action: close).buttonStyle(SmallButtonStyle(primary: false))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).screenBackground()
            }
        }
        .onDisappear { link.ended = nil; link.stop() }
    }

    private func close() { if !link.leave() { dismiss() } }

    /// The meeting ended: what changed, as soon as its summary arrives from the recording device through iCloud.
    @ViewBuilder private func over(_ e: DeviceLink.Ended) -> some View {
        if e.unsent.isEmpty, let id = e.id, let m = store.meeting(id), m.summary != nil, !m.isDeleted {
            AfterMeeting(meetingID: id) { dismiss() }
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text(e.title.isEmpty ? "The meeting" : e.title).font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                Text(e.left ? "Some things didn\u{2019}t get through" : e.id == nil ? "Nothing was kept" : "It\u{2019}s over, and saved").font(Theme.Pic.question).foregroundStyle(Theme.ink)
                Text(e.left ? "The link to the recording device dropped before these were sent. Copy them to keep them." : e.id == nil ? "The recording was thrown away, or was too short to be a meeting."
                     : "The summary is being written on your other device. What changed shows here when it arrives. You can close this: it will be on Today too.")
                    .font(Theme.callout).foregroundStyle(Theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
                if !e.unsent.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        PicLabel("THESE DIDN\u{2019}T REACH IT")
                        ForEach(Array(e.unsent.enumerated()), id: \.offset) { _, n in Text(n).font(Theme.callout).foregroundStyle(Theme.ink).textSelection(.enabled) }
                        Button("Copy them") { Platform.pasteboardString = e.unsent.joined(separator: "\n"); Platform.announce("Copied") }.buttonStyle(SmallButtonStyle(primary: false))
                    }
                    .glassCard()
                }
                if e.id != nil, !e.left { PicWave(settling: true).frame(height: 90) }
                Spacer()
                Button("Close", action: close).buttonStyle(SmallButtonStyle(primary: true))
            }
            .padding(28).frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading).frame(maxWidth: .infinity)
            .screenBackground().environment(\.colorScheme, .dark)
        }
    }
}
