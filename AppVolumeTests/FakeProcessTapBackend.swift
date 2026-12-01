import CoreAudio
@testable import AppVolume

/// Records every backend call, hands out deterministic object IDs and can
/// fail any step a fixed number of times.
final class FakeProcessTapBackend: ProcessTapBackend {
    enum Step: CaseIterable {
        case createTap, createAggregate, validateFormat, createIOProc, startDevice
        case stopDevice, destroyIOProc, destroyAggregate, destroyTap
    }

    enum Event: Hashable {
        case createTap(processObjects: [AudioObjectID])
        case createAggregate(tap: AudioObjectID, output: AudioObjectID)
        case validateFormat(device: AudioObjectID, tap: AudioObjectID)
        case createIOProc(device: AudioObjectID, ioProc: IOProcID)
        case startDevice(device: AudioObjectID, ioProc: IOProcID)
        case stopDevice(device: AudioObjectID, ioProc: IOProcID)
        case destroyIOProc(device: AudioObjectID, ioProc: IOProcID)
        case destroyAggregate(AudioObjectID)
        case destroyTap(AudioObjectID)
    }

    struct InjectedError: Error, Equatable {
        let step: Step
        let status: OSStatus
    }

    static let creationSteps: [Step] = [.createTap, .createAggregate, .validateFormat, .createIOProc, .startDevice]
    static let cleanupSteps: [Step] = [.stopDevice, .destroyIOProc, .destroyAggregate, .destroyTap]

    private(set) var events: [Event] = []
    /// Gain state handed to the I/O proc, by I/O proc ID.
    private(set) var ioProcGainStates: [IOProcID: OpaquePointer] = [:]
    private(set) var liveTaps: Set<AudioObjectID> = []
    private(set) var liveAggregates: Set<AudioObjectID> = []
    private(set) var liveIOProcs: Set<IOProcID> = []
    private(set) var startedIOProcs: Set<IOProcID> = []

    /// Called synchronously after every recorded event.
    var onEvent: ((Event) -> Void)?

    private var remainingFailures: [Step: Int] = [:]
    private var failureErrors: [Step: Error] = [:]
    private var nextTap: AudioObjectID = 1001
    private var nextAggregate: AudioObjectID = 2001
    private var nextIOProc: UInt = 3001

    func fail(_ step: Step, times: Int = 1, error: Error? = nil) {
        remainingFailures[step, default: 0] += times
        if let error { failureErrors[step] = error }
    }

    var isFullyReleased: Bool {
        liveTaps.isEmpty && liveAggregates.isEmpty && liveIOProcs.isEmpty && startedIOProcs.isEmpty
    }

    func createTap(processObjects: [AudioObjectID]) throws -> AudioObjectID {
        record(.createTap(processObjects: processObjects))
        try throwIfFailing(.createTap)
        let id = nextTap
        nextTap += 1
        liveTaps.insert(id)
        return id
    }

    func destroyTap(_ id: AudioObjectID) throws {
        record(.destroyTap(id))
        try throwIfFailing(.destroyTap)
        try require(liveTaps.remove(id) != nil, .destroyTap)
    }

    func createAggregate(tapID: AudioObjectID, outputDeviceID: AudioObjectID) throws -> AudioObjectID {
        record(.createAggregate(tap: tapID, output: outputDeviceID))
        try throwIfFailing(.createAggregate)
        let id = nextAggregate
        nextAggregate += 1
        liveAggregates.insert(id)
        return id
    }

    func destroyAggregate(_ id: AudioObjectID) throws {
        record(.destroyAggregate(id))
        try throwIfFailing(.destroyAggregate)
        try require(liveAggregates.remove(id) != nil, .destroyAggregate)
        // Destroying the device tears down the I/O procs registered on it.
        liveIOProcs.removeAll()
        startedIOProcs.removeAll()
        ioProcGainStates.removeAll()
    }

    func validateFormat(deviceID: AudioObjectID, tapID: AudioObjectID) throws {
        record(.validateFormat(device: deviceID, tap: tapID))
        try throwIfFailing(.validateFormat)
    }

    func createIOProc(deviceID: AudioObjectID, gainState: OpaquePointer) throws -> IOProcID {
        record(.createIOProc(device: deviceID, ioProc: IOProcID(rawValue: nextIOProc)))
        try throwIfFailing(.createIOProc)
        let id = IOProcID(rawValue: nextIOProc)
        nextIOProc += 1
        liveIOProcs.insert(id)
        ioProcGainStates[id] = gainState
        return id
    }

    func destroyIOProc(deviceID: AudioObjectID, ioProcID: IOProcID) throws {
        record(.destroyIOProc(device: deviceID, ioProc: ioProcID))
        try throwIfFailing(.destroyIOProc)
        try require(liveIOProcs.remove(ioProcID) != nil, .destroyIOProc)
        startedIOProcs.remove(ioProcID)
        ioProcGainStates.removeValue(forKey: ioProcID)
    }

    func startDevice(deviceID: AudioObjectID, ioProcID: IOProcID) throws {
        record(.startDevice(device: deviceID, ioProc: ioProcID))
        try throwIfFailing(.startDevice)
        try require(liveIOProcs.contains(ioProcID), .startDevice)
        startedIOProcs.insert(ioProcID)
    }

    func stopDevice(deviceID: AudioObjectID, ioProcID: IOProcID) throws {
        record(.stopDevice(device: deviceID, ioProc: ioProcID))
        try throwIfFailing(.stopDevice)
        try require(liveIOProcs.contains(ioProcID), .stopDevice)
        startedIOProcs.remove(ioProcID)
    }

    private func record(_ event: Event) {
        events.append(event)
        onEvent?(event)
    }

    private func throwIfFailing(_ step: Step) throws {
        guard let count = remainingFailures[step], count > 0 else { return }
        remainingFailures[step] = count - 1
        throw failureErrors[step] ?? InjectedError(step: step, status: fourCharCode("fake"))
    }

    private func require(_ condition: Bool, _ step: Step) throws {
        guard condition else { throw InjectedError(step: step, status: fourCharCode("what")) }
    }
}

private func fourCharCode(_ code: String) -> OSStatus {
    code.utf8.reduce(0) { $0 << 8 | OSStatus($1) }
}
