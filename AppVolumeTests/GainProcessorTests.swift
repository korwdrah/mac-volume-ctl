import Testing
@testable import AppVolume

@Suite struct GainProcessorTests {
    @Test func testGainAtZeroHalfAndUnity() {
        let input: [Float] = [-1, -0.5, 0, 0.5, 1]
        #expect(render(input, gain: 0) == [0, 0, 0, 0, 0])
        #expect(render(input, gain: 0.5) == [-0.5, -0.25, 0, 0.25, 0.5])
        #expect(render(input, gain: 1) == input)
    }

    @Test func testEmptyInput() {
        #expect(render([], gain: 0.5).isEmpty)
    }

    @Test func testInPlaceProcessing() {
        var samples: [Float] = [-1, -0.5, 0, 0.5, 1]
        samples.withUnsafeMutableBufferPointer { buffer in
            GainProcessor.apply(input: UnsafeBufferPointer(buffer), output: buffer, gain: 0.5)
        }
        #expect(samples == [-0.5, -0.25, 0, 0.25, 0.5])
    }

    @Test func testInvalidGainProducesSilence() {
        let input: [Float] = [-1, -0.5, 0, 0.5, 1]
        let silent = [Float](repeating: 0, count: input.count)
        for gain in [Float.nan, .infinity, -.infinity] {
            #expect(render(input, gain: gain) == silent)
        }
        #expect(render(input, gain: -0.5) == silent)
        #expect(render(input, gain: 1.5) == input)
    }
}

/// Renders `input` through `GainProcessor.apply` into a fresh output buffer.
private func render(_ input: [Float], gain: Float) -> [Float] {
    // A non-zero sentinel makes an untouched output buffer observable.
    var output = [Float](repeating: 7, count: input.count)
    input.withUnsafeBufferPointer { inputBuffer in
        output.withUnsafeMutableBufferPointer { outputBuffer in
            GainProcessor.apply(input: inputBuffer, output: outputBuffer, gain: gain)
        }
    }
    return output
}
