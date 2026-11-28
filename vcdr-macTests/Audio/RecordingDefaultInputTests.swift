import AVFoundation
import CoreAudio
import Foundation
import Testing
@testable import vcdr_mac

/// A recording on the preferred microphone leaves the Mac's default input
/// alone, so Zoom, Teams and FaceTime keep the microphone they use.
///
/// This needs a microphone grant and a second input that can be the
/// default (a USB or Bluetooth microphone), so it is skipped on a Mac or a
/// test host without them (`docs/architecture/overview.md`).
@Suite("Recording and the Mac's default input")
@MainActor
struct RecordingDefaultInputTests {

    /// An input that is not the default and could become it, by the UID the
    /// settings store. Virtual inputs such as Zoom's and Teams' cannot be the
    /// default, so a recording on one could never move the default.
    private nonisolated static var otherInputUID: String? {
        let current = defaultInputDevice()
        return AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        ).devices
            .map(\.uniqueID)
            .first { uid in
                guard let device = CoreAudioHelpers.deviceID(forUID: uid) else { return false }
                return device != current && canBeDefaultInput(device)
            }
    }

    private nonisolated static var canRecord: Bool {
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized && otherInputUID != nil
    }

    @Test(
        "Recording on a microphone that is not the default leaves the default input unchanged",
        .enabled(if: canRecord, "Needs a microphone grant and a second input that can be the default")
    )
    func defaultInputIsUnchanged() async throws {
        let preferred = try #require(Self.otherInputUID)
        let before = Self.defaultInputDevice()
        let recorder = AudioRecorder()

        let handle = try await recorder.startRecording(deviceUID: preferred).get()
        let during = Self.defaultInputDevice()
        let file = await recorder.stop(handle)
        let after = Self.defaultInputDevice()
        if let file { try? FileManager.default.removeItem(at: file) }

        #expect(during == before)
        #expect(after == before)
    }

    private nonisolated static func canBeDefaultInput(_ device: AudioDeviceID) -> Bool {
        var canBeDefault = UInt32(0)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceCanBeDefaultDevice,
            mScope: kAudioObjectPropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &canBeDefault)
        return status == noErr && canBeDefault != 0
    }

    private nonisolated static func defaultInputDevice() -> AudioDeviceID {
        var deviceID = AudioDeviceID(0)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
        return deviceID
    }
}
