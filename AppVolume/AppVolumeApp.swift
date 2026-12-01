import AppKit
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
    let controller = PrototypeAudioController(
        session: ProcessTapSession(backend: CoreAudioProcessTapBackend()),
        resolveProcess: PrototypeAudioController.resolveProcessObject,
        defaultOutput: PrototypeAudioController.defaultOutputDevice,
        audioCapturePermission: PrototypeAudioController.audioCapturePermission)

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let options = VerificationOptions.parse(ProcessInfo.processInfo.arguments) else { return }
        controller.setGain(options.gain)
        _ = try? controller.start(pid: options.pid)
        if let stopAfter = options.stopAfter {
            DispatchQueue.main.asyncAfter(deadline: .now() + stopAfter) { [controller] in
                controller.stop()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Releases the tap so the tapped app returns to normal output.
        controller.stop()
    }
}
