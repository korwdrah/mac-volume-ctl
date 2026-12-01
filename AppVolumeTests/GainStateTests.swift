import Dispatch
import Testing
import GainStateC

@Suite struct GainStateTests {
    @Test func testInitialGainAndStore() throws {
        let state = try #require(AVGainStateCreate(1))
        defer { AVGainStateDestroy(state) }
        #expect(AVGainStateLoad(state) == 1)
        AVGainStateStore(state, 0.5)
        #expect(AVGainStateLoad(state) == 0.5)
    }

    @Test func testCreateHonoursRequestedGain() throws {
        for gain: Float in [0, 0.25, 1] {
            let state = try #require(AVGainStateCreate(gain))
            #expect(AVGainStateLoad(state) == gain)
            AVGainStateDestroy(state)
        }
    }

    @Test func testInvalidGainFollowsGainProcessorConvention() throws {
        let state = try #require(AVGainStateCreate(1))
        defer { AVGainStateDestroy(state) }
        for gain in [Float.nan, .infinity, -.infinity] {
            AVGainStateStore(state, gain)
            #expect(AVGainStateLoad(state) == 0)
        }
        AVGainStateStore(state, -0.5)
        #expect(AVGainStateLoad(state) == 0)
        AVGainStateStore(state, 1.5)
        #expect(AVGainStateLoad(state) == 1)
    }

    @Test func testConcurrentUpdatesReadFiniteUnitGain() throws {
        // The state is the object under test: its atomics are what make the
        // pointer safe to share between these queues.
        nonisolated(unsafe) let state = try #require(AVGainStateCreate(1))
        let valid: Set<Float> = [0, 0.5, 1]

        let writers = DispatchGroup()
        for value in [Float(0), 0.5, 1] {
            DispatchQueue.global().async(group: writers) {
                for _ in 0..<1_000_000 { AVGainStateStore(state, value) }
            }
        }

        final class Observations: @unchecked Sendable {
            var seen = Set<Float>()
            var invalid: [Float] = []
        }
        let readers = (0..<3).map { _ in Observations() }
        DispatchQueue.concurrentPerform(iterations: readers.count) { index in
            var seen = Set<Float>()
            var invalid: [Float] = []
            for _ in 0..<400_000 {
                let value = AVGainStateLoad(state)
                if valid.contains(value) {
                    seen.insert(value)
                } else {
                    invalid.append(value)
                }
            }
            readers[index].seen = seen
            readers[index].invalid = invalid
        }
        writers.wait()

        #expect(readers.allSatisfy { $0.invalid.isEmpty })
        let observed = readers.reduce(into: Set<Float>()) { $0.formUnion($1.seen) }
        #expect(observed == valid)
        AVGainStateDestroy(state)
    }
}
