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
}
