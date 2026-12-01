import CoreAudio
import Foundation
import GainStateC
import os

/// Why an audio layout cannot be rendered by the pipeline.
enum AudioFormatError: Error, Equatable {
    /// The format is not packed Float32 linear PCM.
    case unsupportedFormat(side: Side)
    case sampleRateMismatch(input: Float64, output: Float64)
    case channelCountMismatch(input: UInt32, output: UInt32)

    enum Side: String { case input, output }
}

/// A failed Core Audio call, with the session stage and the OSStatus.
struct CoreAudioError: Error, Equatable {
    enum Stage: String {
        case createTap, destroyTap, createAggregate, destroyAggregate
        case validateFormat, createIOProc, destroyIOProc, startDevice, stopDevice, readProperty
    }

    let stage: Stage
    let status: OSStatus

    /// The status as its four-character code, e.g. "'perm'".
    var statusDescription: String {
        Self.fourCharCode(status)
    }

    static func fourCharCode(_ status: OSStatus) -> String {
        let value = UInt32(bitPattern: status)
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: value >> UInt32($0)) }
        guard bytes.allSatisfy({ (0x20...0x7e).contains($0) }) else {
            return "0x" + String(value, radix: 16)
        }
        return "'" + String(bytes.map { Character(UnicodeScalar($0)) }) + "'"
    }
}

extension IOProcID {
    /// Wraps the token Core Audio hands out, which it types as a function
    /// pointer. The token is a plain address.
    init(_ id: AudioDeviceIOProcID) {
        rawValue = unsafeBitCast(id, to: UInt.self)
    }

    var audioDeviceIOProcID: AudioDeviceIOProcID {
        unsafeBitCast(rawValue, to: AudioDeviceIOProcID.self)
    }
}

/// Real Core Audio adapter for `ProcessTapBackend`.
///
/// Every call runs on the control thread. Failures surface as
/// `CoreAudioError`, naming the stage and the OSStatus, and are logged under
/// the app's subsystem.
final class CoreAudioProcessTapBackend: ProcessTapBackend {
    private static let logger = Logger(subsystem: "com.korwdrah.AppVolume", category: "tap")
    private static let tapName = "AppVolume"

    // MARK: Tap

    func createTap(processObjects: [AudioObjectID]) throws -> AudioObjectID {
        let description = CATapDescription(stereoMixdownOfProcesses: processObjects)
        description.name = Self.tapName
        description.isPrivate = true
        // The tapped process stays audible whenever nothing reads the tap,
        // so a stopped or crashed session never leaves it muted.
        description.muteBehavior = .mutedWhenTapped

        var tapID = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(description, &tapID), stage: .createTap)
        Self.logger.notice("created tap \(tapID) for processes \(processObjects)")
        return tapID
    }

    func destroyTap(_ id: AudioObjectID) throws {
        try check(AudioHardwareDestroyProcessTap(id), stage: .destroyTap)
        Self.logger.notice("destroyed tap \(id)")
    }

    // MARK: Aggregate device

    func createAggregate(tapID: AudioObjectID, outputDeviceID: AudioObjectID) throws -> AudioObjectID {
        let tapUID = try stringProperty(kAudioTapPropertyUID, of: tapID)
        let outputUID = try stringProperty(kAudioDevicePropertyDeviceUID, of: outputDeviceID)
        let description = Self.aggregateDeviceDescription(tapUID: tapUID, outputDeviceUID: outputUID) as CFDictionary

        var deviceID = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateAggregateDevice(description, &deviceID), stage: .createAggregate)
        Self.logger.notice("created aggregate \(deviceID) from tap \(tapID) on output \(outputDeviceID)")
        return deviceID
    }

    /// Describes the private aggregate device that plays `tapUID` through the
    /// device with `outputDeviceUID`.
    ///
    /// `tapautostart` is left out on purpose: it makes `AudioDeviceStart`
    /// wait until the tapped process makes sound, so starting a session on a
    /// silent process would block the control thread.
    static func aggregateDeviceDescription(tapUID: String, outputDeviceUID: String) -> [String: Any] {
        [
            kAudioAggregateDeviceNameKey: tapName,
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputDeviceUID]],
            kAudioAggregateDeviceMainSubDeviceKey: outputDeviceUID,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapUID]],
        ]
    }

    func destroyAggregate(_ id: AudioObjectID) throws {
        try check(AudioHardwareDestroyAggregateDevice(id), stage: .destroyAggregate)
        Self.logger.notice("destroyed aggregate \(id)")
    }

    // MARK: Format

    /// Accepts only the Float32 PCM layouts the pipeline can render: both
    /// sides packed little-endian 32-bit Float32 at one sample per packet,
    /// the same sample rate and the same number of channels. Planar and interleaved buffers may
    /// be mixed, `GainProcessor.render` pairs channels either way.
    static func validateAudioFormats(input: AudioStreamBasicDescription, output: AudioStreamBasicDescription) throws {
        try checkRenderable(input, side: .input)
        try checkRenderable(output, side: .output)
        guard input.mSampleRate == output.mSampleRate else {
            throw AudioFormatError.sampleRateMismatch(input: input.mSampleRate, output: output.mSampleRate)
        }
        guard input.mChannelsPerFrame == output.mChannelsPerFrame else {
            throw AudioFormatError.channelCountMismatch(input: input.mChannelsPerFrame, output: output.mChannelsPerFrame)
        }
    }

    private static func checkRenderable(_ format: AudioStreamBasicDescription, side: AudioFormatError.Side) throws {
        let float32Packed: AudioFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
        // Compared as Int: a bogus channel count must not overflow.
        let bytesPerPacket = MemoryLayout<Float>.size * (interleaved ? Int(format.mChannelsPerFrame) : 1)
        let renderable = format.mFormatID == kAudioFormatLinearPCM
            && format.mFormatFlags & float32Packed == float32Packed
            && format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0
            && format.mBitsPerChannel == UInt32(MemoryLayout<Float>.stride * 8)
            && format.mFramesPerPacket == 1
            && Int(format.mBytesPerPacket) == bytesPerPacket
            && Int(format.mBytesPerFrame) == bytesPerPacket
            && format.mChannelsPerFrame > 0
            && format.mSampleRate.isFinite && format.mSampleRate > 0
        guard renderable else { throw AudioFormatError.unsupportedFormat(side: side) }
    }

    func validateFormat(deviceID: AudioObjectID, tapID: AudioObjectID) throws {
        let tap = try formatProperty(kAudioTapPropertyFormat, of: tapID)
        let input = try streamFormat(of: deviceID, scope: kAudioObjectPropertyScopeInput)
        let output = try streamFormat(of: deviceID, scope: kAudioObjectPropertyScopeOutput)
        Self.logger.notice("tap \(tapID) format \(Self.describe(tap), privacy: .public)")
        Self.logger.notice("aggregate \(deviceID) input \(Self.describe(input), privacy: .public), output \(Self.describe(output), privacy: .public)")
        try Self.validateAudioFormats(input: input, output: output)
    }

    static func describe(_ format: AudioStreamBasicDescription) -> String {
        let planar = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        return "\(format.mSampleRate)Hz \(format.mChannelsPerFrame)ch \(planar ? "planar" : "interleaved") flags=0x\(String(format.mFormatFlags, radix: 16))"
    }

    // MARK: I/O proc

    func createIOProc(deviceID: AudioObjectID, gainState: OpaquePointer) throws -> IOProcID {
        var ioProcID: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcID(deviceID, Self.audioIOProc, UnsafeMutableRawPointer(gainState), &ioProcID)
        guard status == noErr, let ioProcID else {
            throw CoreAudioError(stage: .createIOProc, status: status == noErr ? kAudioHardwareUnspecifiedError : status)
        }
        let identifier = IOProcID(ioProcID)
        Self.logger.notice("registered I/O proc \(identifier.rawValue) on device \(deviceID)")
        return identifier
    }

    /// The C callback Core Audio invokes on its I/O thread. It touches only
    /// the gain state and the HAL's buffers, and reports nothing.
    private static let audioIOProc: AudioDeviceIOProc = { _, _, inputData, _, outputData, _, clientData in
        guard let clientData else { return kAudioHardwareIllegalOperationError }
        processBuffers(gainState: OpaquePointer(clientData), input: inputData, output: outputData)
        return noErr
    }

    /// The callback body: reads the gain once, then renders.
    static func processBuffers(gainState: OpaquePointer, input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>) {
        GainProcessor.render(input: input, output: output, gain: AVGainStateLoad(gainState))
    }

    func destroyIOProc(deviceID: AudioObjectID, ioProcID: IOProcID) throws {
        try check(AudioDeviceDestroyIOProcID(deviceID, ioProcID.audioDeviceIOProcID), stage: .destroyIOProc)
        Self.logger.notice("destroyed I/O proc \(ioProcID.rawValue)")
    }

    func startDevice(deviceID: AudioObjectID, ioProcID: IOProcID) throws {
        try check(AudioDeviceStart(deviceID, ioProcID.audioDeviceIOProcID), stage: .startDevice)
        Self.logger.notice("started device \(deviceID)")
    }

    func stopDevice(deviceID: AudioObjectID, ioProcID: IOProcID) throws {
        try check(AudioDeviceStop(deviceID, ioProcID.audioDeviceIOProcID), stage: .stopDevice)
        Self.logger.notice("stopped device \(deviceID)")
    }

    // MARK: Helpers

    private func check(_ status: OSStatus, stage: CoreAudioError.Stage) throws {
        guard status != noErr else { return }
        Self.logger.error("\(stage.rawValue, privacy: .public) failed with status \(CoreAudioError.fourCharCode(status), privacy: .public)")
        throw CoreAudioError(stage: stage, status: status)
    }

    private func propertyAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// Reads a global-scope property of `objectID` into `value`.
    private func readProperty<T>(_ selector: AudioObjectPropertySelector, of objectID: AudioObjectID, into value: inout T) throws {
        var address = propertyAddress(selector)
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) { buffer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, buffer)
        }
        guard status == noErr else { throw CoreAudioError(stage: .readProperty, status: status) }
    }

    /// Reads a Core Foundation object that the API returns with a +1 retain
    /// ("the caller is responsible for releasing") and consumes that retain.
    static func readRetainedObject<T: AnyObject>(_ read: (UnsafeMutablePointer<Unmanaged<T>?>) -> OSStatus) throws -> T {
        var value: Unmanaged<T>?
        let status = read(&value)
        guard status == noErr else { throw CoreAudioError(stage: .readProperty, status: status) }
        guard let value else { throw CoreAudioError(stage: .readProperty, status: kAudioHardwareUnspecifiedError) }
        return value.takeRetainedValue()
    }

    private func stringProperty(_ selector: AudioObjectPropertySelector, of objectID: AudioObjectID) throws -> String {
        var address = propertyAddress(selector)
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let value: CFString = try Self.readRetainedObject { buffer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, buffer)
        }
        return value as String
    }

    private func formatProperty(_ selector: AudioObjectPropertySelector, of objectID: AudioObjectID) throws -> AudioStreamBasicDescription {
        var format = AudioStreamBasicDescription()
        try readProperty(selector, of: objectID, into: &format)
        return format
    }

    /// The device's stream format on `scope`, from the main element or, when
    /// the device has no single main format, its first stream.
    private func streamFormat(of deviceID: AudioObjectID, scope: AudioObjectPropertyScope) throws -> AudioStreamBasicDescription {
        var lastStatus = noErr
        for element in [kAudioObjectPropertyElementMain, AudioObjectPropertyElement(1)] {
            var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamFormat, mScope: scope, mElement: element)
            var format = AudioStreamBasicDescription()
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            let status = withUnsafeMutablePointer(to: &format) { buffer in
                AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, buffer)
            }
            if status == noErr { return format }
            lastStatus = status
        }
        throw CoreAudioError(stage: .validateFormat, status: lastStatus)
    }
}
