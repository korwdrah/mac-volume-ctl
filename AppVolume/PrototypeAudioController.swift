import Combine
import CoreAudio
import Foundation
import os

/// Drives one `ProcessTapSession` for the M1 prototype: resolves a PID, finds
/// the default output and publishes the control state for the panel.
@MainActor
final class PrototypeAudioController: ObservableObject {
    enum State: Equatable {
        case idle, starting, running, failed
    }

    /// Whether the system lets this app capture system audio.
    enum AudioCapturePermission { case unknown, denied, allowed }

    enum ControllerError: Error, Equatable {
        /// The user denied system audio capture; Core Audio itself reports no
        /// error and simply delivers silence.
        case audioCaptureDenied
        /// The PID is not a positive process identifier.
        case invalidPID(pid_t)
        /// Core Audio has no process object for the PID; the process is not
        /// an audio client (or has already exited).
        case processHasNoAudioObject(pid: pid_t)
        /// The system reports no default output device.
        case noDefaultOutputDevice
    }

    @Published private(set) var state: State = .idle
    /// The last failure, described for the user. Nil while nothing failed.
    @Published private(set) var errorMessage: String?
    private(set) var lastError: Error?

    private let session: ProcessTapSession
    private let resolveProcess: (pid_t) throws -> AudioObjectID
    private let defaultOutput: () throws -> AudioObjectID
    /// The gain a session starts with, 1 until the user moves the slider.
    private(set) var gain: Float = 1

    private let audioCapturePermission: () -> AudioCapturePermission

    /// Whether the session still holds resources a repeated `stop` can
    /// release.
    var hasPendingResources: Bool {
        session.hasPendingResources
    }

    /// True when the last failure means the user has to review the system
    /// audio capture permission.
    var permissionSettingsNeeded: Bool {
        guard let lastError else { return false }
        if lastError as? ControllerError == .audioCaptureDenied { return true }
        if let error = lastError as? CoreAudioError {
            return error.stage == .createTap || error.stage == .createIOProc
        }
        return false
    }

    init(
        session: ProcessTapSession,
        resolveProcess: @escaping (pid_t) throws -> AudioObjectID,
        defaultOutput: @escaping () throws -> AudioObjectID,
        audioCapturePermission: @escaping () -> AudioCapturePermission = { .unknown }
    ) {
        self.session = session
        self.resolveProcess = resolveProcess
        self.defaultOutput = defaultOutput
        self.audioCapturePermission = audioCapturePermission
    }

    /// Starts the session for `pid` at the current gain.
    ///
    /// On failure the state becomes `failed`, `errorMessage` says why, the
    /// session is cleaned up and the error is rethrown.
    func start(pid: pid_t) throws {
        guard state != .running, state != .starting else { return }
        state = .starting
        lastError = nil
        errorMessage = nil
        do {
            guard pid > 0 else { throw ControllerError.invalidPID(pid) }
            if audioCapturePermission() == .denied { throw ControllerError.audioCaptureDenied }
            let processObject = try resolveProcess(pid)
            let outputDevice = try defaultOutput()
            try session.start(processObjects: [processObject], outputDeviceID: outputDevice, gain: gain)
            if audioCapturePermission() == .denied { throw ControllerError.audioCaptureDenied }
            state = .running
        } catch {
            // The session rolls itself back; stop() retries whatever is left.
            _ = session.stop()
            state = .failed
            lastError = error
            errorMessage = Self.message(for: error)
            throw error
        }
    }

    /// Stores the gain and applies it to a running session without
    /// recreating its resources.
    func setGain(_ gain: Float) {
        self.gain = gain
        guard session.isRunning else { return }
        session.setGain(gain)
    }

    /// Stops the session. Returns to `idle`, or `failed` with a message when
    /// resources could not be released.
    func stop() {
        guard let error = session.stop() else {
            state = .idle
            lastError = nil
            errorMessage = nil
            return
        }
        state = .failed
        lastError = error
        errorMessage = Self.message(for: error)
    }

    // MARK: Messages

    /// Describes an error for the user, keeping the stage and status so a
    /// failure can be traced to the Core Audio call that raised it.
    static func message(for error: Error) -> String {
        switch error {
        case let error as ControllerError:
            switch error {
            case .audioCaptureDenied:
                return "系统音频录制权限已被拒绝，无法处理该应用的声音。请在 系统设置 › 隐私与安全性 › 屏幕与系统音频录制 中允许 AppVolume 后重试"
            case .invalidPID(let pid):
                return "PID 无效：\(pid)"
            case .processHasNoAudioObject(let pid):
                return "进程 \(pid) 没有音频对象，请确认它正在播放声音"
            case .noDefaultOutputDevice:
                return "未找到系统默认输出设备"
            }
        case let error as CoreAudioError:
            var text = "\(stageDescription(error.stage))失败 [\(error.stage.rawValue)]，状态 \(error.statusDescription)"
            // The system gates tap playback at the I/O proc registration.
            if error.stage == .createTap || error.stage == .createIOProc {
                text += "。如为权限问题，请在 系统设置 › 隐私与安全性 › 屏幕与系统音频录制 中允许 AppVolume 后重试"
            }
            return text
        case let error as AudioFormatError:
            return "音频布局不受支持：\(error)"
        case let error as ProcessTapSession.SessionError:
            switch error {
            case .alreadyStarted: return "会话已在运行"
            case .cleanupPending: return "上次的资源尚未释放，请先停止"
            case .noProcessObjects: return "没有可处理的进程"
            case .gainStateUnavailable: return "无法创建增益状态"
            case .cleanupIncomplete: return "部分资源未能确认释放，请重启 AppVolume 后再试"
            }
        default:
            return "未知错误：\(error)"
        }
    }

    private static func stageDescription(_ stage: CoreAudioError.Stage) -> String {
        switch stage {
        case .createTap: "创建进程 tap"
        case .destroyTap: "销毁 tap"
        case .createAggregate: "创建聚合设备"
        case .destroyAggregate: "销毁聚合设备"
        case .validateFormat: "校验音频格式"
        case .createIOProc: "注册音频回调"
        case .destroyIOProc: "注销音频回调"
        case .startDevice: "启动设备"
        case .stopDevice: "停止设备"
        case .readProperty: "读取音频属性"
        }
    }
}

extension PrototypeAudioController {
    /// Core Audio's process object for `pid`.
    ///
    /// Core Audio reports no error for a PID that is not one of its clients;
    /// it returns `kAudioObjectUnknown`, which becomes an error here.
    nonisolated static func resolveProcessObject(pid: pid_t) throws -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var processPID = pid
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafeMutablePointer(to: &object) { buffer in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject), &address,
                UInt32(MemoryLayout<pid_t>.size), &processPID, &size, buffer)
        }
        guard status == noErr else { throw CoreAudioError(stage: .readProperty, status: status) }
        guard object != kAudioObjectUnknown else { throw ControllerError.processHasNoAudioObject(pid: pid) }
        return object
    }

    /// Maps a TCC auth value to the permission it stands for: 0 is denied,
    /// 1 is undecided and 2 is allowed.
    nonisolated static func permission(rawValue: UInt64) -> AudioCapturePermission {
        switch rawValue {
        case 0: return .denied
        case 2: return .allowed
        default: return .unknown
        }
    }

    /// Asks TCC whether this app may capture system audio.
    ///
    /// Core Audio reports no error when the permission is denied: measured on
    /// macOS 15.8, the I/O proc registers and starts and the tap only
    /// delivers silence. The only way to show a clear state is to ask TCC
    /// directly, through the preflight call its own frameworks use. It is a
    /// private symbol; where it is unavailable the answer is `.unknown` and
    /// the session starts as before.
    nonisolated static func audioCapturePermission() -> AudioCapturePermission {
        audioCapturePermission(authValue: TapPermissionPreflight.audioCaptureAuthValue())
    }

    /// Maps an optional TCC auth value to the permission; nil means the
    /// preflight is unavailable.
    nonisolated static func audioCapturePermission(authValue: UInt64?) -> AudioCapturePermission {
        let description = authValue.map { String($0) } ?? "unavailable"
        Logger(subsystem: "com.korwdrah.AppVolume", category: "permission")
            .notice("audio capture preflight auth value \(description, privacy: .public)")
        guard let authValue else { return .unknown }
        return permission(rawValue: authValue)
    }

    /// The system's current default output device.
    nonisolated static func defaultOutputDevice() throws -> AudioObjectID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafeMutablePointer(to: &device) { buffer in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, buffer)
        }
        guard status == noErr else { throw CoreAudioError(stage: .readProperty, status: status) }
        guard device != kAudioObjectUnknown else { throw ControllerError.noDefaultOutputDevice }
        return device
    }
}

/// The private TCC preflight call, resolved once per process.
private enum TapPermissionPreflight {
    typealias Function = @convention(c) (CFString) -> UInt64

    /// Nil where the call is missing or its signature is unverified. The
    /// signature was read off the TCC framework of macOS 15.8, so earlier
    /// systems do not use it.
    static let function: Function? = {
        guard #available(macOS 15, *) else { return nil }
        guard
            let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_LAZY),
            let symbol = dlsym(handle, "tcc_authorization_preflight")
        else { return nil }
        // The framework stays loaded for the life of the process.
        return unsafeBitCast(symbol, to: Function.self)
    }()

    static func audioCaptureAuthValue() -> UInt64? {
        guard let function else { return nil }
        return function("kTCCServiceAudioCapture" as CFString)
    }
}
