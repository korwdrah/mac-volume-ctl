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
    /// buffer's `mDataByteSize`.
    static func render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>, gain: Float) {
        let inputCount = Int(input.pointee.mNumberBuffers)
        let inputs = (0..<inputCount).map { inputBuffer(at: $0, in: input) }
        let outputBuffers = UnsafeMutableAudioBufferListPointer(output)
        let outputs = (0..<outputBuffers.count).map { outputBuffers[$0] }

        // Silence whatever the input does not fill.
        for buffer in outputs {
            if let data = buffer.mData {
                memset(data, 0, Int(buffer.mDataByteSize))
            }
        }

        let effectiveGain = Self.effectiveGain(for: gain)
        for (inputChannel, outputChannel) in zip(channels(in: inputs), channels(in: outputs)) {
            guard let inputBase = inputChannel.base, let outputBase = outputChannel.base else { continue }
            let frames = min(inputChannel.frames, outputChannel.frames)
            guard frames > 0 else { continue }
            if inputChannel.stride == 1 && outputChannel.stride == 1 {
                apply(
                    input: UnsafeBufferPointer(start: inputBase, count: frames),
                    output: UnsafeMutableBufferPointer(start: outputBase, count: frames),
                    gain: effectiveGain)
            } else {
                for frame in 0..<frames {
                    outputBase[frame * outputChannel.stride] = inputBase[frame * inputChannel.stride] * effectiveGain
                }
            }
        }
    }

    /// One channel of a buffer: `stride` samples apart, `frames` long.
    private struct Channel {
        let base: UnsafeMutablePointer<Float>?
        let stride: Int
        let frames: Int
    }

    /// Lists the channels of `buffers` in buffer order. A buffer without
    /// data still occupies its channel positions with no frames.
    private static func channels(in buffers: [AudioBuffer]) -> [Channel] {
        var channels: [Channel] = []
        for buffer in buffers {
            let channelCount = Int(buffer.mNumberChannels)
            let sampleSize = MemoryLayout<Float>.size
            var frames = 0
            var base: UnsafeMutablePointer<Float>?
            if let data = buffer.mData {
                frames = Int(buffer.mDataByteSize) / (sampleSize * max(channelCount, 1))
                base = data.assumingMemoryBound(to: Float.self)
            }
            for offset in 0..<channelCount {
                channels.append(Channel(base: base?.advanced(by: offset), stride: channelCount, frames: frames))
            }
        }
        return channels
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
