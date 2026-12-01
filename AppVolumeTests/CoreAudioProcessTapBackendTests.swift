import CoreAudio
import GainStateC
import Testing
@testable import AppVolume

/// A stand-in for a registered I/O proc, so its function pointer can travel
/// through `IOProcID`.
func unusedIOProc(
    _ inDevice: AudioObjectID,
    _ inNow: UnsafePointer<AudioTimeStamp>,
    _ inInputData: UnsafePointer<AudioBufferList>,
    _ inInputTime: UnsafePointer<AudioTimeStamp>,
    _ outOutputData: UnsafeMutablePointer<AudioBufferList>,
    _ inOutputTime: UnsafePointer<AudioTimeStamp>,
    _ inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    noErr
}

@Suite struct CoreAudioProcessTapBackendTests {
    @Test func testAggregateDescriptionWiresTapAndOutput() {
        let description = CoreAudioProcessTapBackend.aggregateDeviceDescription(tapUID: "TAP-UID", outputDeviceUID: "OUT-UID")

        #expect((description[kAudioAggregateDeviceSubDeviceListKey] as? [[String: String]]) == [[kAudioSubDeviceUIDKey: "OUT-UID"]])
        #expect((description[kAudioAggregateDeviceTapListKey] as? [[String: String]]) == [[kAudioSubTapUIDKey: "TAP-UID"]])
        #expect(description[kAudioAggregateDeviceMainSubDeviceKey] as? String == "OUT-UID")
        #expect((description[kAudioAggregateDeviceIsPrivateKey] as? Int) == 1)
        #expect((description[kAudioAggregateDeviceUIDKey] as? String)?.isEmpty == false)
        // tapautostart would make AudioDeviceStart block until the tapped
        // process makes sound.
        #expect(description[kAudioAggregateDeviceTapAutoStartKey] == nil)
    }

    @Test func testErrorStatusIsFourCharCode() {
        let perm = OSStatus(0x7065726D)
        let error = CoreAudioError(stage: .createTap, status: perm)

        #expect(error.statusDescription == "'perm'")
        #expect(error.stage == .createTap)
    }

    @Test func testProcessBuffersAppliesAtomicGain() throws {
        let gainState = try #require(AVGainStateCreate(0.5))
        defer { AVGainStateDestroy(gainState) }
        let inputList = GuardedBufferList(channelCounts: [1, 1], sampleCounts: [3, 3], fill: 0)
        inputList.write([1, 0.5, 0.25], to: 0)
        inputList.write([-1, -0.5, -0.25], to: 1)
        let outputList = GuardedBufferList(channelCounts: [2], sampleCounts: [6])

        CoreAudioProcessTapBackend.processBuffers(gainState: gainState, input: inputList.pointer, output: outputList.mutablePointer)

        #expect(outputList.samples(0) == [0.5, -0.5, 0.25, -0.25, 0.125, -0.125])

        AVGainStateStore(gainState, 0.25)
        CoreAudioProcessTapBackend.processBuffers(gainState: gainState, input: inputList.pointer, output: outputList.mutablePointer)

        #expect(outputList.samples(0) == [0.25, -0.25, 0.125, -0.125, 0.0625, -0.0625])
        outputList.assertGuardsIntact()
    }

    @Test func testIOProcIDRoundTrips() {
        // A C function pointer is a thin address; the Swift function value is not.
        let proc: AudioDeviceIOProc = unusedIOProc
        let address = unsafeBitCast(proc, to: UInt.self)

        let id = IOProcID(proc)

        #expect(id.rawValue == address)
        #expect(unsafeBitCast(id.audioDeviceIOProcID, to: UInt.self) == address)
        #expect(id != IOProcID(rawValue: 0))
    }
}
