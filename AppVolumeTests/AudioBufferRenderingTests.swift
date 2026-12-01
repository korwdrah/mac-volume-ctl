import CoreAudio
import Testing
@testable import AppVolume

@Suite struct AudioBufferRenderingTests {
    private let input: [Float] = [1, -1, 0.5, -0.5, 0.25, -0.25]
    private let halved: [Float] = [0.5, -0.5, 0.25, -0.25, 0.125, -0.125]

    @Test func testRendersInterleavedStereo() {
        let inputList = GuardedBufferList(channelCounts: [2], sampleCounts: [6], fill: 0)
        inputList.write(self.input, to: 0)
        let outputList = GuardedBufferList(channelCounts: [2], sampleCounts: [6])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == halved)
        #expect(inputList.samples(0) == input)
        inputList.assertGuardsIntact()
        outputList.assertGuardsIntact()
    }

    @Test func testRendersPlanarStereo() {
        let inputList = GuardedBufferList(channelCounts: [1, 1], sampleCounts: [3, 3], fill: 0)
        inputList.write([1, 0.5, 0.25], to: 0)
        inputList.write([-1, -0.5, -0.25], to: 1)
        let outputList = GuardedBufferList(channelCounts: [1, 1], sampleCounts: [3, 3])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == [0.5, 0.25, 0.125])
        #expect(outputList.samples(1) == [-0.5, -0.25, -0.125])
        outputList.assertGuardsIntact()
    }

    @Test func testEmptyInputSilencesOutput() {
        let inputList = GuardedBufferList(channelCounts: [], sampleCounts: [])
        let outputList = GuardedBufferList(channelCounts: [1, 1], sampleCounts: [3, 2])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == [0, 0, 0])
        #expect(outputList.samples(1) == [0, 0])
        outputList.assertGuardsIntact()
    }

    @Test func testBuffersWithoutInputDataAreSilent() {
        let inputList = GuardedBufferList(channelCounts: [1, 1, 1], sampleCounts: [3, 3, 3], fill: 1)
        inputList.list[0].mData = nil
        inputList.list[1].mDataByteSize = 0
        let outputList = GuardedBufferList(channelCounts: [1, 1, 1], sampleCounts: [3, 3, 3])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == [0, 0, 0])
        #expect(outputList.samples(1) == [0, 0, 0])
        #expect(outputList.samples(2) == [0.5, 0.5, 0.5])
        inputList.assertGuardsIntact()
        outputList.assertGuardsIntact()
    }

    @Test func testExtraOutputBuffersAreSilent() {
        let inputList = GuardedBufferList(channelCounts: [1], sampleCounts: [3], fill: 1)
        let outputList = GuardedBufferList(channelCounts: [1, 1, 1], sampleCounts: [3, 3, 3])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == [0.5, 0.5, 0.5])
        #expect(outputList.samples(1) == [0, 0, 0])
        #expect(outputList.samples(2) == [0, 0, 0])
        outputList.assertGuardsIntact()
    }

    @Test func testExtraInputBuffersAreIgnored() {
        let inputList = GuardedBufferList(channelCounts: [1, 1, 1], sampleCounts: [3, 3, 3], fill: 1)
        let outputList = GuardedBufferList(channelCounts: [1, 1], sampleCounts: [3, 3])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == [0.5, 0.5, 0.5])
        #expect(outputList.samples(1) == [0.5, 0.5, 0.5])
        inputList.assertGuardsIntact()
    }

    @Test func testLargerOutputCapacityZeroesRemainder() {
        let inputList = GuardedBufferList(channelCounts: [1], sampleCounts: [4], fill: 1)
        let outputList = GuardedBufferList(channelCounts: [1], sampleCounts: [8])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == [0.5, 0.5, 0.5, 0.5, 0, 0, 0, 0])
        outputList.assertGuardsIntact()
    }

    @Test func testConvertsPlanarInputToInterleavedOutput() {
        // A stereo mixdown tap feeding a device stream that carries both
        // channels in one buffer.
        let inputList = GuardedBufferList(channelCounts: [1, 1], sampleCounts: [3, 3], fill: 0)
        inputList.write([1, 0.5, 0.25], to: 0)
        inputList.write([-1, -0.5, -0.25], to: 1)
        let outputList = GuardedBufferList(channelCounts: [2], sampleCounts: [6])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == halved)
        outputList.assertGuardsIntact()
    }

    @Test func testConvertsInterleavedInputToPlanarOutput() {
        let inputList = GuardedBufferList(channelCounts: [2], sampleCounts: [6], fill: 0)
        inputList.write(input, to: 0)
        let outputList = GuardedBufferList(channelCounts: [1, 1], sampleCounts: [3, 3])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == [0.5, 0.25, 0.125])
        #expect(outputList.samples(1) == [-0.5, -0.25, -0.125])
        outputList.assertGuardsIntact()
    }

    @Test func testKeepsChannelPositionsWhenPlanarInputChannelIsMissing() {
        // Only the right channel arrives; it must land on the right output
        // channel rather than shift into the left one.
        let inputList = GuardedBufferList(channelCounts: [1, 1], sampleCounts: [2, 2], fill: 0)
        inputList.list[0].mData = nil
        inputList.write([-1, -0.5], to: 1)
        let outputList = GuardedBufferList(channelCounts: [2], sampleCounts: [4])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == [0, -0.5, 0, -0.25])
        outputList.assertGuardsIntact()
    }

    @Test func testExtraOutputChannelsAreSilent() {
        let inputList = GuardedBufferList(channelCounts: [1], sampleCounts: [3], fill: 1)
        let outputList = GuardedBufferList(channelCounts: [2], sampleCounts: [6])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(0) == [0.5, 0, 0.5, 0, 0.5, 0])
        outputList.assertGuardsIntact()
    }

    @Test func testPartialSampleBytesAreIgnored() {
        // 10 input bytes are two whole samples and two leftover bytes.
        let inputList = GuardedBufferList(channelCounts: [1], sampleCounts: [3], fill: 1)
        inputList.list[0].mDataByteSize = 10
        let outputList = GuardedBufferList(channelCounts: [1], sampleCounts: [3])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(Array(outputList.samples(0).prefix(2)) == [0.5, 0.5])
        inputList.assertGuardsIntact()
        outputList.assertGuardsIntact()
    }

    @Test func testBuffersWithoutChannelsOccupyNoChannel() {
        // A zero-channel input buffer is skipped, so the right channel pairs
        // with the next buffer that does carry a channel.
        let inputList = GuardedBufferList(channelCounts: [0, 1], sampleCounts: [2, 2], fill: 0)
        inputList.write([-1, -0.5], to: 1)
        let outputList = GuardedBufferList(channelCounts: [0, 1, 1], sampleCounts: [2, 2, 2])

        GainProcessor.render(input: inputList.pointer, output: outputList.mutablePointer, gain: 0.5)

        #expect(outputList.samples(1) == [-0.5, -0.25])
        #expect(outputList.samples(2) == [0, 0])
        inputList.assertGuardsIntact()
        outputList.assertGuardsIntact()
    }
}

/// An AudioBufferList whose buffers point into memory bracketed by sentinels,
/// so writes outside a buffer's `mDataByteSize` are observable.
final class GuardedBufferList {
    private static let guardValue: Float = 99
    private static let guardWidth = 4

    private let raw: UnsafeMutableRawPointer
    private let listPointer: UnsafeMutablePointer<AudioBufferList>
    let list: UnsafeMutableAudioBufferListPointer
    private let blocks: [UnsafeMutablePointer<Float>]
    private let counts: [Int]

    init(channelCounts: [UInt32], sampleCounts: [Int], fill: Float = 7) {
        let headerSize = MemoryLayout<AudioBufferList>.offset(of: \.mBuffers)!
        raw = UnsafeMutableRawPointer.allocate(
            byteCount: headerSize + channelCounts.count * MemoryLayout<AudioBuffer>.stride,
            alignment: MemoryLayout<AudioBufferList>.alignment)
        listPointer = raw.assumingMemoryBound(to: AudioBufferList.self)
        listPointer.pointee.mNumberBuffers = UInt32(channelCounts.count)
        list = UnsafeMutableAudioBufferListPointer(listPointer)

        var blocks: [UnsafeMutablePointer<Float>] = []
        for (index, channels) in channelCounts.enumerated() {
            let count = sampleCounts[index]
            let block = UnsafeMutablePointer<Float>.allocate(capacity: count + 2 * Self.guardWidth)
            block.update(repeating: Self.guardValue, count: count + 2 * Self.guardWidth)
            block.advanced(by: Self.guardWidth).update(repeating: fill, count: count)
            blocks.append(block)

            var buffer = AudioBuffer()
            buffer.mNumberChannels = channels
            buffer.mDataByteSize = UInt32(count * MemoryLayout<Float>.size)
            buffer.mData = UnsafeMutableRawPointer(block + Self.guardWidth)
            list[index] = buffer
        }
        self.blocks = blocks
        self.counts = sampleCounts
    }

    deinit {
        raw.deallocate()
        blocks.forEach { $0.deallocate() }
    }

    var pointer: UnsafePointer<AudioBufferList> { UnsafePointer(listPointer) }
    var mutablePointer: UnsafeMutablePointer<AudioBufferList> { listPointer }

    func write(_ samples: [Float], to index: Int) {
        blocks[index].advanced(by: Self.guardWidth).update(from: samples, count: samples.count)
    }

    func samples(_ index: Int) -> [Float] {
        Array(UnsafeBufferPointer(start: blocks[index] + Self.guardWidth, count: counts[index]))
    }

    func assertGuardsIntact() {
        let intact = zip(blocks, counts).allSatisfy { block, count in
            let lower = UnsafeBufferPointer(start: block, count: Self.guardWidth)
            let upper = UnsafeBufferPointer(start: block + Self.guardWidth + count, count: Self.guardWidth)
            return lower.allSatisfy { $0 == Self.guardValue } && upper.allSatisfy { $0 == Self.guardValue }
        }
        #expect(intact)
    }
}
