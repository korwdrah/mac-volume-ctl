import AppKit
import os
import SwiftUI

@main
struct AppVolumeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("AppVolume", systemImage: "speaker.wave.2") {
            PrototypePanel(controller: appDelegate.controller)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Owns the prototype controller, runs the scripted verification requested
/// through launch arguments and stops the session when the app quits.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let logger = Logger(subsystem: "com.korwdrah.AppVolume", category: "app")
    let controller = PrototypeAudioController(
        session: ProcessTapSession(backend: CoreAudioProcessTapBackend()),
        resolveProcess: PrototypeAudioController.resolveProcessObject,
        defaultOutput: PrototypeAudioController.defaultOutputDevice,
        audioCapturePermission: PrototypeAudioController.audioCapturePermission)

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let options = VerificationOptions.parse(ProcessInfo.processInfo.arguments) else { return }
        controller.setGain(options.gain)
        _ = try? controller.start(pid: options.pid)
        Self.logger.notice("verification start: pid \(options.pid), gain \(options.gain)")
        Self.logControllerState("after start", controller)
        if let stopAfter = options.stopAfter {
            DispatchQueue.main.asyncAfter(deadline: .now() + stopAfter) { [controller] in
                controller.stop()
                Self.logger.notice("verification stop after \(stopAfter, privacy: .public) s")
                Self.logControllerState("after stop", controller)
            }
        }
    }

    private static func logControllerState(_ moment: String, _ controller: PrototypeAudioController) {
        let state = String(describing: controller.state)
        let error = controller.errorMessage ?? "none"
        logger.notice("\(moment, privacy: .public): gain \(controller.gain), state \(state, privacy: .public), error \(error, privacy: .public)")
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Releases the tap so the tapped app returns to normal output.
        controller.stop()
    }
}
