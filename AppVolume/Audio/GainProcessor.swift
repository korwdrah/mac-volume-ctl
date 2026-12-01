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

    /// Writes the channels of `input` scaled by `gain` into `output`.
    ///
    /// Input and output channels are paired in order, so planar and
    /// interleaved buffers may be mixed. Output frames or channels that no
    /// input sample fills are set to silence. Access stays within each
    /// buffer's `mDataByteSize`. `input` and `output` must not overlap: the
    /// output is silenced before it is filled.
    ///
    /// Runs on the audio I/O thread and allocates nothing.
    static func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>, gain: Float) {
        let inputCount = Int(input.pointee.mNumberBuffers)
        let inputBuffers = UnsafeRawPointer(input)
            .advanced(by: MemoryLayout<AudioBufferList>.offset(of: \.mBuffers)!)
            .assumingMemoryBound(to: AudioBuffer.self)
        let outputBuffers = UnsafeMutableAudioBufferListPointer(output)
        let sampleSize = MemoryLayout<Float>.size
        let effectiveGain = Self.effectiveGain(for: gain)

        // Silence whatever the input does not fill.
        for index in 0..<outputBuffers.count {
            let buffer = outputBuffers[index]
            if let data = buffer.mData {
                memset(data, 0, Int(buffer.mDataByteSize))
            }
        }

        // Walk the input channels with a cursor so each output channel pairs
        // up with the input channel of the same position. An input buffer
        // without data still occupies its channel positions.
        var inputIndex = 0
        var inputChannel = 0

        outputLoop: for outputIndex in 0..<outputBuffers.count {
            let outputBuffer = outputBuffers[outputIndex]
            let outputChannels = Int(outputBuffer.mNumberChannels)
            var outputFrames = 0
            if outputChannels > 0, outputBuffer.mData != nil {
                outputFrames = Int(outputBuffer.mDataByteSize) / (sampleSize * outputChannels)
            }

            for channel in 0..<outputChannels {
                while inputIndex < inputCount, inputChannel >= Int(inputBuffers[inputIndex].mNumberChannels) {
                    inputIndex += 1
                    inputChannel = 0
                }
                guard inputIndex < inputCount else { break outputLoop }
                let inputBuffer = inputBuffers[inputIndex]
                let inputChannels = Int(inputBuffer.mNumberChannels)

                if let inputData = inputBuffer.mData, let outputData = outputBuffer.mData {
                    let inputFrames = Int(inputBuffer.mDataByteSize) / (sampleSize * inputChannels)
                    let frames = min(inputFrames, outputFrames)
                    if frames > 0 {
                        let inputBase = inputData.assumingMemoryBound(to: Float.self) + inputChannel
                        let outputBase = outputData.assumingMemoryBound(to: Float.self) + channel
                        if inputChannels == 1 && outputChannels == 1 {
                            apply(
                                input: UnsafeBufferPointer(start: inputBase, count: frames),
                                output: UnsafeMutableBufferPointer(start: outputBase, count: frames),
                                gain: effectiveGain)
                        } else {
                            for frame in 0..<frames {
                                outputBase[frame * outputChannels] = inputBase[frame * inputChannels] * effectiveGain
                            }
                        }
                    }
                }
                inputChannel += 1
            }
        }
    }
}
