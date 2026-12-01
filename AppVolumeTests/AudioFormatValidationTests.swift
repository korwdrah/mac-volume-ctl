import CoreAudio
import Testing
@testable import AppVolume

@Suite struct AudioFormatValidationTests {
    @Test func testAcceptsMatchingPlanarFloat32() throws {
        try CoreAudioProcessTapBackend.validateAudioFormats(
            input: .float32(channels: 2, interleaved: false), output: .float32(channels: 2, interleaved: false))
    }

    @Test func testAcceptsMatchingInterleavedFloat32() throws {
        try CoreAudioProcessTapBackend.validateAudioFormats(
            input: .float32(channels: 2, interleaved: true), output: .float32(channels: 2, interleaved: true))
    }

    @Test func testAcceptsPlanarInputAndInterleavedOutput() throws {
        // The layout of the real pipeline: a stereo mixdown tap feeding a
        // device whose stream carries both channels in one buffer.
        try CoreAudioProcessTapBackend.validateAudioFormats(
            input: .float32(channels: 2, interleaved: false), output: .float32(channels: 2, interleaved: true))
    }

    @Test func testRejectsInt16() {
        #expect(throws: AudioFormatError.self) {
            try CoreAudioProcessTapBackend.validateAudioFormats(
                input: .float32(channels: 2, interleaved: false), output: .int16(channels: 2))
        }
    }

    @Test func testRejectsSampleRateMismatch() {
        #expect(throws: AudioFormatError.sampleRateMismatch(input: 48_000, output: 44_100)) {
            try CoreAudioProcessTapBackend.validateAudioFormats(
                input: .float32(channels: 2, interleaved: false),
                output: .float32(channels: 2, rate: 44_100, interleaved: true))
        }
    }

    @Test func testRejectsChannelMismatch() {
        #expect(throws: AudioFormatError.channelCountMismatch(input: 2, output: 1)) {
            try CoreAudioProcessTapBackend.validateAudioFormats(
                input: .float32(channels: 2, interleaved: false), output: .float32(channels: 1, interleaved: true))
        }
    }

    @Test func testRejectsBigEndianFloat32() {
        // Samples are scaled in native byte order; a big-endian stream
        // would turn into noise.
        var bigEndian = AudioStreamBasicDescription.float32(channels: 2, interleaved: true)
        bigEndian.mFormatFlags |= kAudioFormatFlagIsBigEndian

        #expect(throws: AudioFormatError.unsupportedFormat(side: .output)) {
            try CoreAudioProcessTapBackend.validateAudioFormats(
                input: .float32(channels: 2, interleaved: false), output: bigEndian)
        }
    }

    @Test func testRejectsUnexpectedBitsPerChannel() {
        var wide = AudioStreamBasicDescription.float32(channels: 2, interleaved: true)
        wide.mBitsPerChannel = 64

        #expect(throws: AudioFormatError.unsupportedFormat(side: .output)) {
            try CoreAudioProcessTapBackend.validateAudioFormats(
                input: .float32(channels: 2, interleaved: false), output: wide)
        }
    }

    @Test func testRejectsNonPCMInput() {
        #expect(throws: AudioFormatError.self) {
            try CoreAudioProcessTapBackend.validateAudioFormats(
                input: .compressed(channels: 2), output: .float32(channels: 2, interleaved: true))
        }
    }
}

extension AudioStreamBasicDescription {
    static func float32(channels: UInt32, rate: Float64 = 48_000, interleaved: Bool) -> AudioStreamBasicDescription {
        var format = AudioStreamBasicDescription()
        format.mSampleRate = rate
        format.mFormatID = kAudioFormatLinearPCM
        format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
            | (interleaved ? 0 : kAudioFormatFlagIsNonInterleaved)
        format.mBytesPerPacket = interleaved ? 4 * channels : 4
        format.mFramesPerPacket = 1
        format.mBytesPerFrame = format.mBytesPerPacket
        format.mChannelsPerFrame = channels
        format.mBitsPerChannel = 32
        return format
    }

    static func int16(channels: UInt32) -> AudioStreamBasicDescription {
        var format = float32(channels: channels, interleaved: true)
        format.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked | kAudioFormatFlagIsAlignedHigh
        format.mBytesPerPacket = 2 * channels
        format.mBytesPerFrame = 2 * channels
        format.mBitsPerChannel = 16
        return format
    }

    static func compressed(channels: UInt32) -> AudioStreamBasicDescription {
        var format = float32(channels: channels, interleaved: false)
        format.mFormatID = kAudioFormatULaw
        return format
    }
}
