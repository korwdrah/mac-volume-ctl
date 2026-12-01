import CoreAudio

/// Opaque identifier of an I/O proc registered with a device.
///
/// Core Audio declares the identifier with the callback's function pointer
/// type, which Swift can neither hash nor compare, so the session handles it
/// as an address-sized value and the real adapter converts at the boundary.
struct IOProcID: Hashable, Sendable {
    let rawValue: UInt

    init(rawValue: UInt) {
        self.rawValue = rawValue
    }
}

/// Core Audio resource operations for one tap session. The real adapter and
/// the test fake share this protocol.
protocol ProcessTapBackend: AnyObject {
    func createTap(processObjects: [AudioObjectID]) throws -> AudioObjectID
    func destroyTap(_ id: AudioObjectID) throws
    func createAggregate(tapID: AudioObjectID, outputDeviceID: AudioObjectID) throws -> AudioObjectID
    func destroyAggregate(_ id: AudioObjectID) throws
    func validateFormat(deviceID: AudioObjectID, tapID: AudioObjectID) throws
    func createIOProc(deviceID: AudioObjectID, gainState: OpaquePointer) throws -> IOProcID
    func destroyIOProc(deviceID: AudioObjectID, ioProcID: IOProcID) throws
    func startDevice(deviceID: AudioObjectID, ioProcID: IOProcID) throws
    func stopDevice(deviceID: AudioObjectID, ioProcID: IOProcID) throws
}
