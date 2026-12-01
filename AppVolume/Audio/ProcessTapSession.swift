import CoreAudio
import Foundation
import GainStateC

/// One process tap and the aggregate device that plays it with a gain.
///
/// All methods run on the control thread. `start` creates the resources in
/// order and rolls back in reverse when a step fails. `stop` releases them in
/// reverse order and keeps whatever it could not release for the next call.
final class ProcessTapSession {
    enum SessionError: Error, Equatable {
        /// `start` was called while the session already owns resources.
        case alreadyStarted
        /// Resources from an earlier `stop` are still waiting to be released.
        case cleanupPending
        /// `start` was called with no process to tap.
        case noProcessObjects
        /// The atomic gain state could not be created.
        case gainStateUnavailable
        /// `stop` released nothing and resources still remain.
        case cleanupIncomplete
    }

    private let backend: any ProcessTapBackend

    private var tapID: AudioObjectID?
    private var aggregateID: AudioObjectID?
    private var ioProcID: IOProcID?
    /// True while the audio callback may still run: from the moment the
    /// device start is attempted until the device stops or its I/O proc is
    /// destroyed. Destroying the device is asynchronous and does not count.
    private var callbackMayRun = false

    /// The atomic gain state shared with the audio callback. It is created
    /// first and stays alive as long as a callback may read it.
    private(set) var gainState: OpaquePointer?
    private(set) var isRunning = false

    /// True while resources from a previous session have not been released.
    var hasPendingResources: Bool {
        tapID != nil || aggregateID != nil || ioProcID != nil || gainState != nil
    }

    init(backend: any ProcessTapBackend) {
        self.backend = backend
    }

    /// Creates the tap, aggregate device and I/O proc for `processObjects`,
    /// then starts playback. A failure releases every resource already
    /// created before the error propagates.
    func start(processObjects: [AudioObjectID], outputDeviceID: AudioObjectID, gain: Float) throws {
        guard !isRunning else { throw SessionError.alreadyStarted }
        guard !hasPendingResources else { throw SessionError.cleanupPending }
        guard !processObjects.isEmpty else { throw SessionError.noProcessObjects }
        guard let state = AVGainStateCreate(gain) else { throw SessionError.gainStateUnavailable }
        gainState = state

        do {
            let tap = try backend.createTap(processObjects: processObjects)
            tapID = tap

            let device = try backend.createAggregate(tapID: tap, outputDeviceID: outputDeviceID)
            aggregateID = device

            try backend.validateFormat(deviceID: device, tapID: tap)

            let ioProc = try backend.createIOProc(deviceID: device, gainState: state)
            ioProcID = ioProc

            callbackMayRun = true
            try backend.startDevice(deviceID: device, ioProcID: ioProc)
            isRunning = true
        } catch {
            // The original error propagates; anything the rollback could not
            // release stays pending for the next `stop`.
            _ = releaseResources()
            throw error
        }
    }

    /// Stores the gain the audio callback reads. Does nothing while the
    /// session owns no resources.
    func setGain(_ gain: Float) {
        guard let gainState else { return }
        AVGainStateStore(gainState, gain)
    }

    /// Stops playback and releases the resources in reverse order. A step
    /// that fails does not stop the others. Resources that could not be
    /// released stay recorded for the next call, which returns the first
    /// error met or nil when nothing is left.
    @discardableResult
    func stop() -> Error? {
        isRunning = false
        return releaseResources()
    }

    private func releaseResources() -> Error? {
        var firstError: Error?

        if callbackMayRun, let ioProcID, let aggregateID {
            do {
                try backend.stopDevice(deviceID: aggregateID, ioProcID: ioProcID)
                callbackMayRun = false
            } catch {
                firstError = error
            }
        }

        if let ioProcID, let aggregateID {
            do {
                try backend.destroyIOProc(deviceID: aggregateID, ioProcID: ioProcID)
                self.ioProcID = nil
                callbackMayRun = false
            } catch {
                firstError = firstError ?? error
            }
        }

        if let aggregateID {
            do {
                try backend.destroyAggregate(aggregateID)
                self.aggregateID = nil
                // Nothing is left to destroy the I/O proc on. Its callback
                // is only known to be gone once the device stop is confirmed.
                self.ioProcID = nil
            } catch {
                firstError = firstError ?? error
            }
        }

        if let tapID {
            do {
                try backend.destroyTap(tapID)
                self.tapID = nil
            } catch {
                firstError = firstError ?? error
            }
        }

        if !callbackMayRun, ioProcID == nil, let state = gainState {
            AVGainStateDestroy(state)
            gainState = nil
        }

        if firstError == nil, hasPendingResources {
            firstError = SessionError.cleanupIncomplete
        }
        return firstError
    }
}
