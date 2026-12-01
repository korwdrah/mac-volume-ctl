import SwiftUI

/// M1 verification panel: target PID, start/stop, 0–100% gain and the
/// session state.
struct PrototypePanel: View {
    @ObservedObject var controller: PrototypeAudioController
    @State private var pidText = ""
    @State private var gainPercent: Double

    init(controller: PrototypeAudioController) {
        self.controller = controller
        _gainPercent = State(initialValue: Double(controller.gain) * 100)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AppVolume 原型").font(.headline)

            HStack {
                TextField("正在播放的进程 PID", text: $pidText)
                    .textFieldStyle(.roundedBorder)
                    .disabled(controller.state == .running || controller.state == .starting)
                if !pidText.isEmpty && parsedPID == nil {
                    Text("PID 无效").font(.caption).foregroundStyle(.red)
                }
            }

            HStack {
                Button("开始", action: start)
                    .disabled(parsedPID == nil || controller.state == .running || controller.state == .starting)
                // Stays enabled while resources are pending so the user can retry a failed cleanup.
                Button("停止") { controller.stop() }
                    .disabled(controller.state != .running && !controller.hasPendingResources)
                Spacer()
                Text(stateText)
                    .foregroundStyle(controller.state == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
            }

            HStack {
                Slider(value: $gainPercent, in: 0...100)
                    .onChange(of: gainPercent) { _, value in
                        controller.setGain(Float(value / 100))
                    }
                Text("\(Int(gainPercent.rounded())) %").monospacedDigit().frame(width: 48)
            }

            if let errorMessage = controller.errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                if controller.permissionSettingsNeeded {
                    Button("打开系统设置…") { openPermissionSettings() }
                }
            }

            Text("首次开始时系统会请求音频录制权限。目标进程必须正在播放声音。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(width: 360)
    }

    private var parsedPID: pid_t? {
        guard let pid = pid_t(pidText.trimmingCharacters(in: .whitespaces)), pid > 0 else { return nil }
        return pid
    }

    private var stateText: String {
        switch controller.state {
        case .idle: "未运行"
        case .starting: "启动中…"
        case .running: "运行中"
        case .failed: "失败"
        }
    }

    /// The System Settings pane that lists apps allowed to record the screen
    /// and system audio.
    static let permissionSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    private func openPermissionSettings() {
        NSWorkspace.shared.open(Self.permissionSettingsURL)
    }

    private func start() {
        guard let pid = parsedPID else { return }
        // The controller publishes the failure itself.
        _ = try? controller.start(pid: pid)
    }
}
