import SwiftUI

/// The call, in the text box's place (0.84, drawing 125): what was heard, his answer, whose turn it is, and End. The page stays above it.
struct CallBar: View {
    @ObservedObject private var call = JonasCall.shared
    @EnvironmentObject private var store: MeetingStore

    private var words: String { call.look == .listening ? "Listening" : call.look == .thinking ? "Thinking" : "Talking" }
    private var hint: String { call.look == .listening ? "Stop talking and I\u{2019}ll answer" : call.look == .thinking ? "A moment" : "Tap to cut in" }

    var body: some View {
        let talking = call.look == .talking, ink = talking ? Theme.onButton : Theme.ink
        VStack(alignment: .leading, spacing: 10) {
            if !call.said.isEmpty || !call.answer.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if !call.said.isEmpty {
                        Text(call.said).font(Theme.Pic.plain).foregroundStyle(Theme.onButton).lineLimit(3)
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).fill(Theme.button))
                            .frame(maxWidth: .infinity, alignment: .trailing).accessibilityLabel("You said: \(call.said)")
                    }
                    if !call.answer.isEmpty { Text(store.named(call.answer)).font(Theme.Pic.plain).foregroundStyle(Theme.ink).lineLimit(5).frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel("Jonas said: \(call.answer)") }
                }
                .padding(14).background(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.notice, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            }
            HStack(spacing: 12) {
                Button { call.cutIn() } label: {
                    HStack(spacing: 12) {
                        CallLevel(color: ink, moving: call.look != .thinking)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(words).font(Theme.Pic.subStrong)
                            Text(hint).font(Theme.caption)
                        }
                        .foregroundStyle(ink).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).allowsHitTesting(talking).accessibilityLabel(words).accessibilityHint(talking ? "Stops him, and listens" : hint)
                Button { call.end() } label: {
                    Text("End").font(Theme.Pic.button).foregroundStyle(talking ? Theme.ink : Theme.onButton).padding(.horizontal, 20).frame(minHeight: 44)
                        .background(Capsule().fill(talking ? Theme.ground : Theme.button)).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityHint("Ends the call with Jonas")
            }
            .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.bar, style: .continuous).fill(talking ? Theme.button : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.bar, style: .continuous).strokeBorder(Theme.line, lineWidth: 1.5))
        }
        .animation(.easeOut(duration: 0.15), value: call.look)
    }
}

/// His voice or the user's, as a few bars. Still with Reduce Motion.
private struct CallLevel: View {
    let color: Color
    let moving: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    private static let shape: [Double] = [0.35, 0.6, 1, 0.5, 0.85, 0.55, 0.3]

    private func height(_ i: Int, loud: Double, now: Double) -> CGFloat {
        let sway: Double = still || !moving ? 1 : 0.75 + 0.25 * sin(now * 9 + Double(i))
        let full: Double = 26 * Self.shape[i] * (0.3 + 0.7 * loud)
        return CGFloat(max(5, full * sway))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: still || !moving)) { t in
            bars(loud: moving && !still ? JonasCall.shared.loudness : 0.35, now: t.date.timeIntervalSinceReferenceDate)
        }
        .frame(width: 46, height: 28).accessibilityHidden(true)
    }

    private func bars(loud: Double, now: Double) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<Self.shape.count, id: \.self) { i in
                Capsule().fill(color).frame(width: 3.5, height: height(i, loud: loud, now: now))
            }
        }
    }
}
