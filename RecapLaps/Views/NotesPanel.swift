import SwiftUI

/// Notes beside the live meeting on iPad and Mac (and on a companion device). Each note is stamped with the time
/// and goes out with the next brief, which answers it if it's a question.
struct NotesPanel: View {
    let notes: [String]
    let add: (String) -> Void
    /// Make this an action (0.9.2): the note becomes the user's own action. Nil hides it.
    var makeAction: ((String) -> Void)? = nil
    /// Notes that are actions already.
    var made: [String] = []
    /// Its own heading; off where the page already has one.
    var titled = true
    @State private var text = ""
    @State private var room: CGFloat = 0
    @State private var notesHeight: CGFloat = 0
    /// iPad: the space under the notes is where a new one is written.
    private var writes: Bool { !titled && Platform.isPad }
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if titled { Text("Your notes").sectionLabel() }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 10) {
                        if notes.isEmpty {
                            Text("Notes go with the next brief. A question gets answered.")
                                .font(Theme.callout).foregroundStyle(Theme.inkSecondary)
                        }
                        ForEach(Array(notes.enumerated()), id: \.offset) { i, n in
                            VStack(alignment: .leading, spacing: 0) {
                                Text(n).font(Theme.callout).foregroundStyle(Theme.ink).frame(maxWidth: .infinity, alignment: .leading)
                                if made.contains(n) {
                                    Label("Your action", systemImage: "checkmark").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary).frame(minHeight: 32)
                                } else if let makeAction {
                                    Button { makeAction(n) } label: {
                                        Text("Make it an action").font(Theme.Pic.subStrong).foregroundStyle(Theme.link).frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain).padding(.vertical, -6)
                                }
                            }
                            .contextMenu { if let makeAction { Button { makeAction(n) } label: { Label("Make this an action", systemImage: "checklist") } } }
                            .accessibilityActions { if let makeAction { Button("Make this an action") { makeAction(n) } } }
                            .id(i)
                        }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { notesHeight = $0 }
                        #if os(iOS)
                        if writes { WriteBox(text: $text, add: send).frame(minHeight: max(120, room - notesHeight - 10)) }
                        #endif
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
                .onChange(of: notes.count) { _, c in withAnimation { proxy.scrollTo(c - 1, anchor: .bottom) } }
            }
            if writes {
                HStack {
                    Text("Write anywhere here, or type").font(Theme.Pic.sub).foregroundStyle(Theme.inkSecondary)
                    Spacer()
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Button("Add", action: send).buttonStyle(SmallButtonStyle(primary: true, compact: true)).accessibilityLabel("Add note") }
                }
                .frame(minHeight: 44)
            } else { HStack(spacing: 8) {
                TextField("Type a note", text: $text, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .onSubmit(send)
                    .returnSends($text, send)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.surfaceRaised))
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(Theme.icon.weight(.bold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.accent)).platinumRailCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add note")
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } }
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).stroke(Theme.hairline, lineWidth: 0.5))
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        add(NotesPanel.stamped(t))
        text = ""
        if !writes { focused = true }
    }

    /// "10:14 · Who owns rollback?"
    static func stamped(_ text: String, at date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "h:mm"
        return "\(f.string(from: date)) · \(text)"
    }
}
