import CoreAudio
import Darwin

/// Per-sample gain processing for Float32 audio.
enum GainProcessor {
    /// Writes `input` scaled by `gain` into `output`.
    ///
    /// Both buffers must have the same length. The same base address may be
    /// used for `input` and `output`.
    static func apply(input: UnsafeBufferPointer<Float>, output: UnsafeMutableBufferPointer<Float>, gain: Float) {
        precondition(input.count == output.count, "input and output must have the same length")
        guard !input.isEmpty else { return }
        let effectiveGain = Self.effectiveGain(for: gain)
        for index in 0..<input.count {
            output[index] = input[index] * effectiveGain
        }
    }

    /// Clamps a finite gain to 0...1. Non-finite gains produce silence.
    static func effectiveGain(for gain: Float) -> Float {
        guard gain.isFinite else { return 0 }
        return min(max(gain, 0), 1)
    }

    /// Writes the samples of `input` scaled by `gain` into `output`.
    ///
    /// Buffer `i` of both lists must carry the same Float32 channel layout.
    /// Output memory that no input sample fills is set to silence.
    static func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>, gain: Float) {
        let inputCount = Int(input.pointee.mNumberBuffers)
        let outputBuffers = UnsafeMutableAudioBufferListPointer(output)

        for index in 0..<outputBuffers.count {
            let outputBuffer = outputBuffers[index]
            guard let outputData = outputBuffer.mData else { continue }
            let outputBytes = Int(outputBuffer.mDataByteSize)
            let outputSamples = outputBytes / MemoryLayout<Float>.size

            // Silence whatever the input does not fill.
            memset(outputData, 0, outputBytes)

            guard index < inputCount else { continue }
            let inputBuffer = inputBuffer(at: index, in: input)
            guard let inputData = inputBuffer.mData else { continue }
            let inputSamples = Int(inputBuffer.mDataByteSize) / MemoryLayout<Float>.size
            let shared = min(inputSamples, outputSamples)
            guard shared > 0 else { continue }

            apply(
                input: UnsafeBufferPointer(start: inputData.assumingMemoryBound(to: Float.self), count: shared),
                output: UnsafeMutableBufferPointer(start: outputData.assumingMemoryBound(to: Float.self), count: shared),
                gain: gain)
        }
    }

    /// Reads buffer `index` of a constant list, whose buffers follow the
    /// single `mBuffers` field contiguously.
    private static func inputBuffer(at index: Int, in list: UnsafePointer<AudioBufferList>) -> AudioBuffer {
        let buffers = UnsafeRawPointer(list)
            .advanced(by: MemoryLayout<AudioBufferList>.offset(of: \.mBuffers)!)
            .assumingMemoryBound(to: AudioBuffer.self)
        return buffers[index]
    }
}
