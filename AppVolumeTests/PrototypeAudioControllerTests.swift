import CoreAudio
import GainStateC
import Testing
@testable import AppVolume

@MainActor
@Suite struct PrototypeAudioControllerTests {
    private let process: AudioObjectID = 156
    private let output: AudioObjectID = 75
    private let ioProc = IOProcID(rawValue: 3001)
    private let tonePID: pid_t = 29454

    private func makeController(
        backend: FakeProcessTapBackend = FakeProcessTapBackend(),
        resolveProcess: @escaping (pid_t) throws -> AudioObjectID = { _ in 156 },
        defaultOutput: @escaping () throws -> AudioObjectID = { 75 },
        permission: @escaping () -> PrototypeAudioController.AudioCapturePermission = { .unknown }
    ) -> (controller: PrototypeAudioController, backend: FakeProcessTapBackend) {
        let session = ProcessTapSession(backend: backend)
        let controller = PrototypeAudioController(
            session: session, resolveProcess: resolveProcess, defaultOutput: defaultOutput,
            audioCapturePermission: permission)
        return (controller, backend)
    }

    @Test(arguments: [
        (UInt64(0), PrototypeAudioController.AudioCapturePermission.denied),
        (UInt64(1), .unknown),
        (UInt64(2), .allowed),
        (UInt64(3), .unknown),
        (UInt64(99), .unknown),
    ])
    func testMapsTCCAuthValueToPermission(raw: UInt64, expected: PrototypeAudioController.AudioCapturePermission) {
        #expect(PrototypeAudioController.permission(rawValue: raw) == expected)
    }

    @Test func testUnavailablePreflightIsUndecided() {
        // Older systems than the one the private call was verified on, or a
        // missing symbol: start proceeds and lets the system prompt.
        #expect(PrototypeAudioController.audioCapturePermission(authValue: nil) == .unknown)
        #expect(PrototypeAudioController.audioCapturePermission(authValue: 0) == .denied)
    }

    @Test func testDeniedPermissionFailsBeforeCreatingResources() {
        // Measured on macOS 15.8: Core Audio reports no error when the
        // permission is denied, so the controller has to ask before starting.
        let (controller, backend) = makeController(permission: { .denied })

        #expect(throws: PrototypeAudioController.ControllerError.audioCaptureDenied) {
            try controller.start(pid: tonePID)
        }

        #expect(controller.state == .failed)
        #expect(controller.errorMessage?.contains("系统设置") == true)
        #expect(controller.permissionSettingsNeeded)
        #expect(backend.events.isEmpty)
    }

    @Test func testPermissionDeniedDuringIORegistrationRollsBack() {
        var permission = PrototypeAudioController.AudioCapturePermission.unknown
        let (controller, backend) = makeController(permission: { permission })
        backend.onEvent = { event in
            if case .createIOProc = event { permission = .denied }
        }

        #expect(throws: PrototypeAudioController.ControllerError.audioCaptureDenied) {
            try controller.start(pid: tonePID)
        }
        #expect(controller.state == .failed)
        #expect(controller.permissionSettingsNeeded)
        #expect(backend.isFullyReleased)
        #expect(backend.events.map(\.stepName).suffix(4) == ["stopDevice", "destroyIOProc", "destroyAggregate", "destroyTap"])
    }

    @Test(arguments: [PrototypeAudioController.AudioCapturePermission.unknown, .allowed])
    func testUndecidedOrAllowedPermissionStarts(permission: PrototypeAudioController.AudioCapturePermission) throws {
        let (controller, backend) = makeController(permission: { permission })

        try controller.start(pid: tonePID)

        #expect(controller.state == .running)
        #expect(!controller.permissionSettingsNeeded)
        #expect(backend.events.count == 5)
    }

    @Test(arguments: [pid_t(0), -1])
    func testRejectsInvalidPIDWithoutStartingSession(pid: pid_t) {
        let (controller, backend) = makeController()

        #expect(throws: PrototypeAudioController.ControllerError.invalidPID(pid)) {
            try controller.start(pid: pid)
        }

        #expect(controller.state == .failed)
        #expect(controller.errorMessage != nil)
        #expect(backend.events.isEmpty)
    }

    @Test func testReportsProcessWithoutAudioObject() {
        let (controller, backend) = makeController(resolveProcess: { pid in
            throw PrototypeAudioController.ControllerError.processHasNoAudioObject(pid: pid)
        })

        #expect(throws: PrototypeAudioController.ControllerError.processHasNoAudioObject(pid: 29454)) {
            try controller.start(pid: tonePID)
        }

        #expect(controller.state == .failed)
        #expect(controller.errorMessage?.contains("29454") == true)
        #expect(backend.events.isEmpty)
    }

    @Test func testReportsMissingDefaultOutput() {
        let (controller, backend) = makeController(defaultOutput: {
            throw PrototypeAudioController.ControllerError.noDefaultOutputDevice
        })

        #expect(throws: PrototypeAudioController.ControllerError.noDefaultOutputDevice) {
            try controller.start(pid: tonePID)
        }

        #expect(controller.state == .failed)
        #expect(controller.errorMessage != nil)
        #expect(backend.events.isEmpty)
    }

    @Test func testStartFailureReturnsFailedAndCleansUpSession() {
        let (controller, backend) = makeController()
        backend.fail(.createAggregate)

        #expect(throws: (any Error).self) {
            try controller.start(pid: tonePID)
        }

        #expect(controller.state == .failed)
        #expect(controller.errorMessage?.contains("createAggregate") == true)
        #expect(backend.isFullyReleased)
    }

    @Test func testTapFailureMentionsPermissionSettings() {
        let (controller, backend) = makeController()
        // What the real adapter reports when the system refuses the tap.
        backend.fail(.createTap, error: CoreAudioError(stage: .createTap, status: OSStatus(0x7065726D)))

        #expect(throws: (any Error).self) {
            try controller.start(pid: tonePID)
        }

        #expect(controller.state == .failed)
        #expect(controller.errorMessage?.contains("createTap") == true)
        #expect(controller.errorMessage?.contains("'perm'") == true)
        #expect(controller.errorMessage?.contains("系统设置") == true)
        #expect(backend.isFullyReleased)
    }

    @Test func testIOProcFailureMentionsPermissionSettings() {
        // Measured on macOS 15.8: the system gates tap playback where the
        // I/O proc is registered, not where the tap is created.
        let (controller, backend) = makeController()
        backend.fail(.createIOProc, error: CoreAudioError(stage: .createIOProc, status: OSStatus(0x7065726D)))

        #expect(throws: (any Error).self) {
            try controller.start(pid: tonePID)
        }

        #expect(controller.state == .failed)
        #expect(controller.errorMessage?.contains("createIOProc") == true)
        #expect(controller.errorMessage?.contains("'perm'") == true)
        #expect(controller.errorMessage?.contains("系统设置") == true)
        #expect(backend.isFullyReleased)
    }

    @Test func testSuccessfulStartAfterFailureClearsLastError() throws {
        var permission = PrototypeAudioController.AudioCapturePermission.denied
        let (controller, _) = makeController(permission: { permission })
        #expect(throws: (any Error).self) {
            try controller.start(pid: tonePID)
        }
        #expect(controller.permissionSettingsNeeded)

        // The user grants the permission in System Settings and starts again.
        permission = .allowed
        try controller.start(pid: tonePID)

        #expect(controller.state == .running)
        #expect(controller.errorMessage == nil)
        #expect(controller.lastError == nil)
        #expect(!controller.permissionSettingsNeeded)
    }

    @Test func testExposesPendingResourcesAfterFailedCleanup() throws {
        let (controller, backend) = makeController()
        try controller.start(pid: tonePID)
        backend.fail(.destroyTap)

        controller.stop()

        #expect(controller.state == .failed)
        // The panel keeps Stop enabled so the user can do what the message asks.
        #expect(controller.hasPendingResources)

        controller.stop()

        #expect(controller.state == .idle)
        #expect(!controller.hasPendingResources)
    }

    @Test func testCleanupIncompleteTellsTheUserToRestart() throws {
        let (controller, backend) = makeController()
        try controller.start(pid: tonePID)
        // Neither the device stop nor the I/O proc destruction succeeds, so
        // retrying can never release the retained gain state.
        backend.fail(.stopDevice)
        backend.fail(.destroyIOProc)

        controller.stop()
        #expect(controller.state == .failed)

        // The retry reports what the user actually has to do.
        controller.stop()

        #expect(controller.state == .failed)
        #expect(controller.errorMessage?.contains("重启") == true)
        #expect(controller.errorMessage?.contains("再次停止") == false)
    }

    @Test func testStopReturnsToIdle() throws {
        let (controller, backend) = makeController()
        try controller.start(pid: tonePID)
        #expect(controller.state == .running)
        #expect(backend.events.map(\.stepName) == ["createTap", "createAggregate", "validateFormat", "createIOProc", "startDevice"])

        controller.stop()

        #expect(controller.state == .idle)
        #expect(controller.errorMessage == nil)
        #expect(backend.isFullyReleased)
    }

    @Test func testSetGainUsesExistingSession() throws {
        let (controller, backend) = makeController()
        try controller.start(pid: tonePID)
        let eventsAfterStart = backend.events

        controller.setGain(0.5)

        #expect(backend.events == eventsAfterStart)
        let gainState = try #require(backend.ioProcGainStates[ioProc])
        #expect(AVGainStateLoad(gainState) == 0.5)
    }

    @Test func testGainSetBeforeStartIsAppliedOnStart() throws {
        let (controller, backend) = makeController()

        controller.setGain(0.25)
        try controller.start(pid: tonePID)

        let gainState = try #require(backend.ioProcGainStates[ioProc])
        #expect(AVGainStateLoad(gainState) == 0.25)
    }

    @Test func testStopReportsCleanupFailure() throws {
        let (controller, backend) = makeController()
        try controller.start(pid: tonePID)
        backend.fail(.destroyTap)

        controller.stop()

        #expect(controller.state == .failed)
        #expect(controller.errorMessage?.contains("destroyTap") == true)
        controller.stop()
        #expect(controller.state == .idle)
        #expect(backend.isFullyReleased)
    }

    @Test func testStartWhileRunningIsIgnored() throws {
        let (controller, backend) = makeController()
        try controller.start(pid: tonePID)
        let eventsAfterStart = backend.events

        try controller.start(pid: tonePID)

        #expect(controller.state == .running)
        #expect(backend.events == eventsAfterStart)
    }
}

private extension FakeProcessTapBackend.Event {
    var stepName: String {
        switch self {
        case .createTap: "createTap"
        case .createAggregate: "createAggregate"
        case .validateFormat: "validateFormat"
        case .createIOProc: "createIOProc"
        case .startDevice: "startDevice"
        case .stopDevice: "stopDevice"
        case .destroyIOProc: "destroyIOProc"
        case .destroyAggregate: "destroyAggregate"
        case .destroyTap: "destroyTap"
        }
    }
}
