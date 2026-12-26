import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The Live Activity for a meeting that's recording (0.7). Plum and platinum, Geist where the system allows.
@main
struct RecapLapsWidgets: WidgetBundle {
    var body: some Widget {
        MeetingLiveActivity()
        RecordControl()
    }
}

/// Record, in Control Center, on the Lock Screen or the Action button (0.22).
struct RecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.grahamdeno.recaplaps.record") {
            ControlWidgetButton(action: RecordMeetingIntent()) { Label("Record", systemImage: "record.circle") }
        }
        .displayName("Record a meeting")
        .description("Opens Jonas and starts recording at once.")
    }
}

private enum Look {
    static let plum = Color(red: 0x4C / 255, green: 0x01 / 255, blue: 0x35 / 255)
    static let platinum = Color(red: 0xC9 / 255, green: 0xCC / 255, blue: 0xD1 / 255)
    static let ink = Color(red: 0xF2 / 255, green: 0xF3 / 255, blue: 0xF5 / 255)
    static let amber = Color(red: 0xF0 / 255, green: 0xA8 / 255, blue: 0x7A / 255)
    static let live = Color(red: 0x9F / 255, green: 0xC7 / 255, blue: 0xB4 / 255)
    static func font(_ name: String, _ size: CGFloat, _ style: Font.TextStyle) -> Font { .custom(name, size: size, relativeTo: style) }
}

struct MeetingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: MeetingActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color(red: 0x12 / 255, green: 0x13 / 255, blue: 0x14 / 255))
                .activitySystemActionForegroundColor(Look.platinum)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Jonas", systemImage: "waveform").font(Look.font("Geist-SemiBold", 13, .caption)).foregroundStyle(Look.platinum)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                        .font(Look.font("Geist-Medium", 13, .caption)).monospacedDigit().foregroundStyle(Look.platinum)
                        .frame(maxWidth: 70, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.state.headline ?? context.attributes.title)
                            .font(Look.font("Geist-SemiBold", 15, .subheadline)).foregroundStyle(Look.ink).lineLimit(2)
                        BriefButton(writing: context.state.writing)
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.nameHeardAt.map { Date().timeIntervalSince($0) < 120 } == true ? "person.wave.2.fill" : "waveform")
                    .foregroundStyle(context.state.nameHeardAt.map { Date().timeIntervalSince($0) < 120 } == true ? Look.amber : Look.live)
            } compactTrailing: {
                Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                    .monospacedDigit().frame(maxWidth: 44).font(.caption2).foregroundStyle(Look.platinum)
            } minimal: {
                Image(systemName: "waveform").foregroundStyle(Look.live)
            }
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<MeetingActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(context.state.listening ? Look.live : Look.platinum).frame(width: 7, height: 7)
                Text(context.state.listening ? "RECORDING" : "PAUSED")
                    .font(Look.font("Geist-SemiBold", 11, .caption2)).foregroundStyle(Look.platinum)
                Spacer()
                Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                    .font(Look.font("Geist-Medium", 12, .caption)).monospacedDigit().foregroundStyle(Look.platinum)
                    .multilineTextAlignment(.trailing).frame(maxWidth: 70)
            }
            Text(context.attributes.title).font(Look.font("Geist-Bold", 17, .headline)).foregroundStyle(Look.ink).lineLimit(1)
            if let h = context.state.headline {
                Text(h).font(Look.font("Geist-Regular", 14, .subheadline)).foregroundStyle(Look.ink.opacity(0.85)).lineLimit(2)
            }
            if let heard = context.state.nameHeardAt, Date().timeIntervalSince(heard) < 120 {
                Label("Your name was just said", systemImage: "person.wave.2.fill")
                    .font(Look.font("Geist-SemiBold", 13, .caption)).foregroundStyle(Look.amber)
            }
            BriefButton(writing: context.state.writing)
        }
        .padding(14)
    }
}

private struct BriefButton: View {
    let writing: Bool
    var body: some View {
        Button(intent: BriefMeIntent()) {
            Text(writing ? "Writing a brief…" : "Brief me")
                .font(Look.font("Geist-Bold", 15, .headline))
                .foregroundStyle(Look.ink)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Look.plum))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Look.platinum.opacity(0.8), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(writing)
    }
}
