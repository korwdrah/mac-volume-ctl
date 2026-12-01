import CoreAudio
import GainStateC
import Testing
@testable import AppVolume

/// The I/O proc ID the fake hands out first.
private let ioProc = IOProcID(rawValue: 3001)

@Suite struct ProcessTapSessionTests {
    private let process: AudioObjectID = 42
    private let output: AudioObjectID = 7

    private static let startEvents: [FakeProcessTapBackend.Event] = [
        .createTap(processObjects: [42]),
        .createAggregate(tap: 1001, output: 7),
        .validateFormat(device: 2001, tap: 1001),
        .createIOProc(device: 2001, ioProc: ioProc),
        .startDevice(device: 2001, ioProc: ioProc),
    ]

    private static let stopEvents: [FakeProcessTapBackend.Event] = [
        .stopDevice(device: 2001, ioProc: ioProc),
        .destroyIOProc(device: 2001, ioProc: ioProc),
        .destroyAggregate(2001),
        .destroyTap(1001),
    ]

    @Test func testStartsSessionInResourceOrder() throws {
        let backend = FakeProcessTapBackend()
        let session = ProcessTapSession(backend: backend)

        try session.start(processObjects: [process], outputDeviceID: output, gain: 1)

        #expect(backend.events == Self.startEvents)
        #expect(session.isRunning)
    }

    @Test(arguments: FakeProcessTapBackend.creationSteps)
    func testPartialSessionFailureReleasesResources(step: FakeProcessTapBackend.Step) throws {
        let backend = FakeProcessTapBackend()
        backend.fail(step)
        let session = ProcessTapSession(backend: backend)

        #expect(throws: (any Error).self) {
            try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        }

        #expect(!session.isRunning)
        #expect(backend.isFullyReleased)
        #expect(session.gainState == nil)
        let failedAt = FakeProcessTapBackend.creationSteps.firstIndex(of: step)!
        #expect(backend.events == Array(Self.startEvents[...failedAt]) + Self.rollback(after: step))
    }

    @Test func testFailedDeviceStartDestroysCallback() throws {
        let backend = FakeProcessTapBackend()
        backend.fail(.startDevice)
        let session = ProcessTapSession(backend: backend)
        var gainStateAliveAt: [FakeProcessTapBackend.Event: Bool] = [:]
        backend.onEvent = { gainStateAliveAt[$0] = session.gainState != nil }

        #expect(throws: (any Error).self) {
            try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        }

        #expect(backend.events == Self.startEvents + Self.stopEvents)
        for event in Self.stopEvents {
            #expect(gainStateAliveAt[event] == true, "gain state must outlive \(event)")
        }
        #expect(session.gainState == nil)
    }

    @Test func testStopIsIdempotent() throws {
        let backend = FakeProcessTapBackend()
        let session = ProcessTapSession(backend: backend)
        try session.start(processObjects: [process], outputDeviceID: output, gain: 1)

        let firstError = session.stop()
        let secondError = session.stop()

        #expect(backend.events == Self.startEvents + Self.stopEvents)
        #expect(firstError == nil)
        #expect(secondError == nil)
        #expect(!session.isRunning)
        #expect(backend.isFullyReleased)
        #expect(session.gainState == nil)
    }

    @Test func testRepeatedStartKeepsExistingSession() throws {
        let backend = FakeProcessTapBackend()
        let session = ProcessTapSession(backend: backend)
        try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        session.setGain(0.5)

        #expect(throws: ProcessTapSession.SessionError.alreadyStarted) {
            try session.start(processObjects: [99], outputDeviceID: 8, gain: 0.25)
        }

        #expect(backend.events == Self.startEvents)
        #expect(session.isRunning)
        #expect(backend.liveTaps == [1001])
        #expect(backend.liveIOProcs == [ioProc])
        let gainState = try #require(backend.ioProcGainStates[ioProc])
        #expect(AVGainStateLoad(gainState) == 0.5)
    }

    @Test(arguments: FakeProcessTapBackend.cleanupSteps)
    func testCleanupContinuesAfterFailure(step: FakeProcessTapBackend.Step) throws {
        let backend = FakeProcessTapBackend()
        let session = ProcessTapSession(backend: backend)
        try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        backend.fail(step)

        let firstError = session.stop()

        // Every step is attempted despite the failure.
        #expect(backend.events == Self.startEvents + Self.stopEvents)
        #expect(!session.isRunning)
        let error = try #require(firstError as? FakeProcessTapBackend.InjectedError)
        #expect(error.step == step)
        let failedIndex = FakeProcessTapBackend.cleanupSteps.firstIndex(of: step)!
        for laterStep in FakeProcessTapBackend.cleanupSteps[(failedIndex + 1)...] {
            #expect(backend.isReleased(laterStep), "\(laterStep) should have been released")
        }
        #expect(session.gainState == nil)

        let secondError = session.stop()

        #expect(secondError == nil)
        #expect(backend.isFullyReleased)
        #expect(session.gainState == nil)
    }

    @Test func testGainStateOutlivesLiveCallback() throws {
        let backend = FakeProcessTapBackend()
        let session = ProcessTapSession(backend: backend)
        try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        backend.fail(.destroyIOProc)
        backend.fail(.destroyAggregate)

        let firstError = session.stop()

        #expect(backend.events == Self.startEvents + Self.stopEvents)
        #expect(firstError is FakeProcessTapBackend.InjectedError)
        // The I/O proc and its device survive, so the callback can still run.
        #expect(backend.liveIOProcs == [ioProc])
        #expect(backend.liveAggregates == [2001])
        #expect(session.gainState != nil)

        let secondError = session.stop()

        #expect(secondError == nil)
        #expect(backend.events == Self.startEvents + Self.stopEvents + [
            .destroyIOProc(device: 2001, ioProc: ioProc), .destroyAggregate(2001),
        ])
        #expect(backend.isFullyReleased)
        #expect(session.gainState == nil)
    }

    @Test func testGainStateRetainedWhileDeviceMayStillRun() throws {
        let backend = FakeProcessTapBackend()
        let session = ProcessTapSession(backend: backend)
        try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        // The device neither stops nor gives up its I/O proc, and destroying
        // it only schedules asynchronous teardown.
        backend.fail(.stopDevice)
        backend.fail(.destroyIOProc)

        let firstError = session.stop()

        #expect(firstError is FakeProcessTapBackend.InjectedError)
        #expect(backend.liveAggregates.isEmpty)
        #expect(backend.liveTaps.isEmpty)
        #expect(session.gainState != nil, "the callback may still run")
        #expect(session.hasPendingResources)
        #expect(session.stop() as? ProcessTapSession.SessionError == .cleanupIncomplete)
        #expect(throws: ProcessTapSession.SessionError.cleanupPending) {
            try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        }
    }

    @Test func testGainChangeDoesNotRecreateResources() throws {
        let backend = FakeProcessTapBackend()
        let session = ProcessTapSession(backend: backend)
        try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        let eventsAfterStart = backend.events

        session.setGain(0.5)

        #expect(backend.events == eventsAfterStart)
        let gainState = try #require(backend.ioProcGainStates[ioProc])
        #expect(AVGainStateLoad(gainState) == 0.5)
    }

    @Test func testStartWithoutProcessesIsRejected() {
        let backend = FakeProcessTapBackend()
        let session = ProcessTapSession(backend: backend)

        #expect(throws: ProcessTapSession.SessionError.noProcessObjects) {
            try session.start(processObjects: [], outputDeviceID: output, gain: 1)
        }

        #expect(backend.events.isEmpty)
        #expect(session.gainState == nil)
    }

    @Test func testStartWhileCleanupPendingIsRejected() throws {
        let backend = FakeProcessTapBackend()
        let session = ProcessTapSession(backend: backend)
        try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        backend.fail(.destroyTap)
        #expect(session.stop() != nil)
        #expect(session.hasPendingResources)

        #expect(throws: ProcessTapSession.SessionError.cleanupPending) {
            try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        }
        #expect(backend.events == Self.startEvents + Self.stopEvents)

        #expect(session.stop() == nil)
        try session.start(processObjects: [process], outputDeviceID: output, gain: 1)
        #expect(session.isRunning)
        #expect(backend.events == Self.startEvents + Self.stopEvents + [
            .destroyTap(1001),
            .createTap(processObjects: [42]),
            .createAggregate(tap: 1002, output: 7),
            .validateFormat(device: 2002, tap: 1002),
            .createIOProc(device: 2002, ioProc: IOProcID(rawValue: 3002)),
            .startDevice(device: 2002, ioProc: IOProcID(rawValue: 3002)),
        ])
    }

    /// The reverse-order releases a failed `step` must produce.
    private static func rollback(after step: FakeProcessTapBackend.Step) -> [FakeProcessTapBackend.Event] {
        guard step != .startDevice else { return Self.stopEvents }
        let failedAt = FakeProcessTapBackend.creationSteps.firstIndex(of: step)!
        return Self.startEvents[..<failedAt].reversed().compactMap { event in
            switch event {
            case .createTap: return .destroyTap(1001)
            case .createAggregate: return .destroyAggregate(2001)
            case .createIOProc: return .destroyIOProc(device: 2001, ioProc: ioProc)
            default: return nil
            }
        }
    }
}

private extension FakeProcessTapBackend {
    /// Whether the resources touched by a cleanup step are all gone.
    func isReleased(_ step: Step) -> Bool {
        switch step {
        case .stopDevice: return startedIOProcs.isEmpty
        case .destroyIOProc: return liveIOProcs.isEmpty
        case .destroyAggregate: return liveAggregates.isEmpty
        case .destroyTap: return liveTaps.isEmpty
        case .createTap, .createAggregate, .validateFormat, .createIOProc, .startDevice:
            return true
        }
    }
}
