import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation

/// Why an input unit could not start.
enum HALInputError: Error {
    /// The device has no input channels.
    case noInput
    /// A Core Audio call failed: which step, and its status.
    case audioUnit(step: String, status: OSStatus)
}

/// An AUHAL unit that records from one device and nothing else.
///
/// The unit is bound to the device before it is initialized, so it never
/// opens the Mac's default input. `AVAudioEngine` does: its input node first
/// opens a private aggregate of the default devices, and when the default
/// input is AirPods that switches them to their 24 kHz headset mode before
/// any rebind, which makes the engine's start fail (-10868).
///
/// The IO thread renders each slice into a new buffer and hands it to a
/// serial queue, so `deliver` never runs on the real-time thread.
nonisolated final class HALInputUnit: @unchecked Sendable {

    // MARK: - Constants

    /// AUHAL's element for the input side of the device.
    private static let inputElement: AudioUnitElement = 1
    /// AUHAL's element for the output side of the device.
    private static let outputElement: AudioUnitElement = 0

    let device: AudioDeviceID
    private let unit: AudioUnit
    private let deliver: @Sendable (AVAudioPCMBuffer) -> Void
    private let delivery = DispatchQueue(label: "vcdr.hal-input.delivery")
    /// Written only while the unit is stopped, read by the IO thread while
    /// it runs.
    private var format: AVAudioFormat?
    private var formatListener: (DispatchQueue, @Sendable () -> Void)?
    private var aliveListener: AudioObjectPropertyListenerBlock?
    private var listenerQueue: DispatchQueue?

    /// Makes the unit and binds it to `device`. Nothing is opened yet.
    init(device: AudioDeviceID, deliver: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        guard let component = AudioComponentFindNext(nil, &description) else {
            throw HALInputError.audioUnit(step: "find AUHAL", status: kAudioUnitErr_InvalidElement)
        }
        var instance: AudioUnit?
        try Self.check(AudioComponentInstanceNew(component, &instance), "create AUHAL")
        guard let instance else { throw HALInputError.audioUnit(step: "create AUHAL", status: kAudioUnitErr_Uninitialized) }
        self.unit = instance
        self.device = device
        self.deliver = deliver

        do {
            try setProperty(kAudioOutputUnitProperty_EnableIO, scope: kAudioUnitScope_Input, element: Self.inputElement, value: UInt32(1), step: "enable input")
            try setProperty(kAudioOutputUnitProperty_EnableIO, scope: kAudioUnitScope_Output, element: Self.outputElement, value: UInt32(0), step: "disable output")
            try setProperty(kAudioOutputUnitProperty_CurrentDevice, scope: kAudioUnitScope_Global, element: 0, value: device, step: "bind device")
            var callback = AURenderCallbackStruct(inputProc: Self.render, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
            try Self.check(
                AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &callback, UInt32(MemoryLayout<AURenderCallbackStruct>.size)),
                "set input callback"
            )
        } catch {
            AudioComponentInstanceDispose(instance)
            throw error
        }
    }

    deinit {
        AudioComponentInstanceDispose(unit)
    }

    /// Takes the device's current format and starts capturing. Blocks while
    /// the hardware starts.
    func start() throws {
        try adoptDeviceFormat()
        try Self.check(AudioUnitInitialize(unit), "initialize")
        do {
            try Self.check(AudioOutputUnitStart(unit), "start")
        } catch {
            AudioUnitUninitialize(unit)
            throw error
        }
    }

    /// Stops, takes the device's new format and starts again.
    func restart() throws {
        halt()
        try start()
    }

    /// True when the device's input format is no longer the one the unit
    /// captures in. AUHAL also reports a format change during its own setup,
    /// and that one needs no restart.
    func deviceFormatChanged() -> Bool {
        var hardware = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, Self.inputElement, &hardware, &size)
        guard status == noErr, let format else { return true }
        return hardware.mSampleRate != format.sampleRate || hardware.mChannelsPerFrame != format.channelCount
    }

    /// Stops capturing and ends the listeners. Every buffer captured before
    /// this call has gone to `deliver` when it returns. Later calls change
    /// nothing.
    func close() {
        removeListeners()
        halt()
    }

    /// Calls `formatChanged` on `queue` when the device's input format
    /// changes, and `deviceLost` when the device goes away.
    func observe(on queue: DispatchQueue, formatChanged: @escaping @Sendable () -> Void, deviceLost: @escaping @Sendable () -> Void) {
        formatListener = (queue, formatChanged)
        AudioUnitAddPropertyListener(unit, kAudioUnitProperty_StreamFormat, Self.streamFormatChanged, Unmanaged.passUnretained(self).toOpaque())

        let device = device
        let alive: AudioObjectPropertyListenerBlock = { _, _ in
            if !CoreAudioHelpers.isAlive(device) { deviceLost() }
        }
        var address = CoreAudioHelpers.isAliveAddress
        AudioObjectAddPropertyListenerBlock(device, &address, queue, alive)
        aliveListener = alive
        listenerQueue = queue
    }

    // MARK: - Lifecycle

    private func halt() {
        // Returns after the IO thread leaves the render callback.
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        delivery.sync {}
    }

    private func removeListeners() {
        if formatListener != nil {
            AudioUnitRemovePropertyListenerWithUserData(unit, kAudioUnitProperty_StreamFormat, Self.streamFormatChanged, Unmanaged.passUnretained(self).toOpaque())
            formatListener = nil
        }
        if let aliveListener, let listenerQueue {
            var address = CoreAudioHelpers.isAliveAddress
            AudioObjectRemovePropertyListenerBlock(device, &address, listenerQueue, aliveListener)
            self.aliveListener = nil
        }
    }

    /// Asks the unit for the device's own rate and channels as float
    /// samples, so the unit never converts and the writer gets every
    /// channel.
    private func adoptDeviceFormat() throws {
        var hardware = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        try Self.check(
            AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, Self.inputElement, &hardware, &size),
            "read device format"
        )
        guard hardware.mSampleRate > 0, hardware.mChannelsPerFrame > 0,
              let format = AVAudioFormat(standardFormatWithSampleRate: hardware.mSampleRate, channels: hardware.mChannelsPerFrame)
        else { throw HALInputError.noInput }
        try setProperty(kAudioUnitProperty_StreamFormat, scope: kAudioUnitScope_Output, element: Self.inputElement, value: format.streamDescription.pointee, step: "set client format")
        self.format = format
    }

    // MARK: - IO thread

    private static let render: AURenderCallback = { refCon, flags, timeStamp, bus, frameCount, _ in
        let input = Unmanaged<HALInputUnit>.fromOpaque(refCon).takeUnretainedValue()
        guard let format = input.format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)
        else { return noErr }
        buffer.frameLength = frameCount
        let status = AudioUnitRender(input.unit, flags, timeStamp, bus, frameCount, buffer.mutableAudioBufferList)
        guard status == noErr else { return status }
        let deliver = input.deliver
        input.delivery.async { deliver(buffer) }
        return noErr
    }

    private static let streamFormatChanged: AudioUnitPropertyListenerProc = { refCon, _, _, scope, element in
        guard scope == kAudioUnitScope_Input, element == inputElement else { return }
        let input = Unmanaged<HALInputUnit>.fromOpaque(refCon).takeUnretainedValue()
        guard let (queue, handler) = input.formatListener else { return }
        queue.async(execute: handler)
    }

    // MARK: - Helpers

    private func setProperty<Value>(
        _ property: AudioUnitPropertyID,
        scope: AudioUnitScope,
        element: AudioUnitElement,
        value: Value,
        step: String
    ) throws {
        var value = value
        try Self.check(AudioUnitSetProperty(unit, property, scope, element, &value, UInt32(MemoryLayout<Value>.size)), step)
    }

    private static func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else { throw HALInputError.audioUnit(step: step, status: status) }
    }
}
