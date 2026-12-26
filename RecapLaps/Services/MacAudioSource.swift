#if os(macOS)
import AVFoundation
import CoreAudio
import AudioToolbox
import Foundation

/// Where the Mac app listens: everything the Mac plays (a Teams call, a video), or the microphone.
enum MacListenSource: String, CaseIterable, Identifiable {
    case both
    case thisMac = "system"
    case microphone = "mic"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .both: return "The call and your microphone"
        case .thisMac: return "Everything this Mac plays"
        case .microphone: return "Microphone"
        }
    }

    static var current: MacListenSource {
        get { MacListenSource(rawValue: UserDefaults.standard.string(forKey: "macListenSource") ?? "") ?? .both }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "macListenSource") }
    }
}

/// Hears what the Mac plays through a Core Audio process tap, wrapped in a private aggregate device that
/// becomes the audio engine's input. The sound still plays normally; nothing is recorded to disk.
/// Audio never leaves the Mac: it goes to Apple's speech recognizer like the microphone does.
@MainActor
final class MacAudioSource {
    static let shared = MacAudioSource()

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)

    enum Failure: LocalizedError {
        case tap(OSStatus), aggregate(OSStatus), device(OSStatus), noOutput
        var errorDescription: String? {
            switch self {
            case .noOutput: return "Jonas couldn't find this Mac's sound output."
            default: return "Jonas couldn't hear this Mac's sound. Allow it in System Settings, Privacy & Security, Screen & System Audio Recording, or switch to the microphone in Settings."
            }
        }
    }

    /// Points the engine's input at what the Mac plays, when that's the chosen source.
    func attach(to engine: AVAudioEngine) throws {
        guard MacListenSource.current != .microphone else { return }
        if aggregateID == kAudioObjectUnknown { try create() }
        guard let unit = engine.inputNode.audioUnit else { throw Failure.device(-1) }
        var device = aggregateID
        let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else { throw Failure.device(status) }
    }

    /// Removes the tap and its device. Called when listening stops.
    func release() {
        if aggregateID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = AudioObjectID(kAudioObjectUnknown)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private func create() throws {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.muteBehavior = .unmuted
        description.isPrivate = true
        description.name = "Jonas"

        var tap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &tap)
        guard tapStatus == noErr else { throw Failure.tap(tapStatus) }
        tapID = tap

        guard let outputUID = Self.defaultOutputUID() else {
            release()
            throw Failure.noOutput
        }
        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Jonas listening",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]],
        ]
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        let aggStatus = AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate)
        guard aggStatus == noErr else {
            release()
            throw Failure.aggregate(aggStatus)
        }
        aggregateID = aggregate
    }

    private static func defaultOutputUID() -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr
        else { return nil }
        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }
}
#endif
