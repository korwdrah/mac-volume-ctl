import CoreAudio
import Foundation
import GainStateC
import Testing
@testable import AppVolume

/// A02's offline measurement: a fixed tone rendered through the audio
/// callback body at 100%, 50% and 0% gain, compared by RMS.
@Suite struct AudioMeasurementTests {
    /// 100 ms of a 440 Hz sine at unity amplitude.
    private let tone: [Float] = (0..<4800).map { sinf(2 * .pi * 440 * Float($0) / 48_000) }

    @Test func testRmsRatioFollowsGainAtCallbackBoundary() throws {
        let unity = try outputRMS(tone, gain: 1)

        // A non-silent input: the RMS of a unity sine is sqrt(1/2).
        #expect(abs(unity - 0.5.squareRoot()) < 1e-3)

        let half = try outputRMS(tone, gain: 0.5)
        let silent = try outputRMS(tone, gain: 0)

        #expect(abs(half / unity - 0.5) < 1e-6)
        #expect(silent / unity < 1e-6)
    }

    /// Renders `samples` per channel through the callback body with the
    /// atomic gain set to `gain`: a planar input, as a tap delivers it, and
    /// an interleaved output, as the default output device takes it.
    private func outputRMS(_ samples: [Float], gain: Float) throws -> Double {
        let gainState = try #require(AVGainStateCreate(gain))
        defer { AVGainStateDestroy(gainState) }

        let inputList = GuardedBufferList(channelCounts: [1, 1], sampleCounts: [samples.count, samples.count], fill: 0)
        inputList.write(samples, to: 0)
        inputList.write(samples, to: 1)
        let outputList = GuardedBufferList(channelCounts: [2], sampleCounts: [samples.count * 2])

        CoreAudioProcessTapBackend.processBuffers(gainState: gainState, input: inputList.pointer, output: outputList.mutablePointer)

        let rendered = outputList.samples(0)
        let energy = rendered.reduce(0.0) { $0 + Double($1) * Double($1) }
        return (energy / Double(rendered.count)).squareRoot()
    }
}
