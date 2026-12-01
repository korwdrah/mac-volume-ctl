# AppVolume 项目架构

本文件维护技术方案、模块职责、文件布局和接口约定。产品需求见 [PRD.md](PRD.md)，开发阶段依赖、进度及验收见 [PROGRESS.md](PROGRESS.md)，详细 TDD 计划放在 `specs/plans/`。

M1 已于 2026-12-01 完成并经真实设备验证（见 [M1 验收记录](docs/acceptance/m1-audio-prototype.md)），其接口与实测事实见下文“M1 已验证的接口与实测事实”；其余模块仍为实施基线，实施中的接口调整同步更新本文件和对应计划。

## 开发方案

**架构方案** — 使用 Swift 实现原生 macOS 应用，SwiftUI 承载菜单栏面板，AppKit 提供应用身份和图标。Core Audio process taps 负责逐应用音频处理，串行控制流程管理音频资源生命周期，界面通过主线程模型读取控制状态。先运行音频原型，再确认并固化实际音频管线。

**技术栈** — Swift、SwiftUI、AppKit、Core Audio、ServiceManagement、SwiftPM 应用与测试 target（Command Line Tools）、Swift Testing、C11 原子变量、本地设置存储、DMG 打包工具。

C11 原子增益状态放入独立 SwiftPM C target `GainStateC`，Swift 通过模块导入调用。

## 模块职责与协作

| 模块 | 责任 | 协作方式 |
| --- | --- | --- |
| Audio | process tap、增益、会话资源和输出设备 | 接收应用音频进程及有效增益，发布控制状态 |
| Applications | 音频进程发现、应用身份和子进程归并 | 向控制流程提供稳定应用身份与当前进程集合 |
| Settings | 音量、静音、静音前音量和登录启动 | 按应用身份保存设置，供启动、恢复及界面操作使用 |
| UI | 菜单栏、主线程模型和本地化入口 | 将操作交给模型，由模型协调设置与音频控制 |
| Prototype | M1 的指定 PID 验证界面 | 连接单会话控制器，后续整合到正式菜单栏 |
| Tests | 增益、状态和生命周期回归验证 | 使用 Swift Testing 及可注入系统调用边界 |
| Scripts | .app 构建签名和 DMG 打包 | 组装 SwiftPM 产物、Info.plist 与资源后签名 |

界面通过主线程模型读取和修改状态。应用发现提供音频进程集合，设置存储提供保存值，音频控制流程负责会话创建、增益更新和资源释放。实时回调读取原子增益并处理音频 buffer，状态变化回到控制流程后再发布到界面。

M1 先使用指定 PID 验证单会话，PrototypeAudioController 与正式 AudioController 的衔接见 [M1 计划](specs/plans/2026-11-30-m1-audio-prototype.md)。M2 接入应用发现，M3 接入菜单栏与设置，M4 完成设备及故障恢复，M5–M7 负责兼容性验收和发布。各阶段的依赖及完成条件在 PROGRESS 中维护。

## 文件与接口安排

以下为结构安排，M1 范围内已按实际实现更新，其余为拟创建结构，实施时依据实际验证调整并同步本文件。

| 路径 | 职责 |
| --- | --- |
| `Package.swift` | macOS 应用、C 增益状态与测试 target，arm64、部署版本和构建配置 |
| `AppVolume/AppVolumeApp.swift` | 应用入口、菜单栏、启动和退出衔接 |
| `AppVolume/Info.plist` | 应用身份、菜单栏应用配置、音频权限说明 |
| `AppVolume/Audio/AudioController.swift` | 单应用音频会话集合，增益更新、停止与失败清理 |
| `AppVolume/Audio/ProcessTapSession.swift` | 单组进程的 tap、聚合设备、音频输入输出资源 |
| `AppVolume/Audio/ProcessTapBackend.swift` | 会话依赖的 Core Audio 资源操作协议与 `IOProcID`，真实实现与测试实现共用 |
| `AppVolume/Audio/CoreAudioProcessTapBackend.swift` | 私有 stereo mixdown tap、私有聚合设备、格式校验、C 回调注册与启停的真实适配，失败时报告阶段与 OSStatus |
| `AppVolume/Audio/GainState.h`、`GainState.c` | C target `GainStateC`：C11 lock-free 原子 Float32 增益，控制线程写入、回调读取 |
| `AppVolume/PrototypeAudioController.swift` | M1 指定 PID 的控制器：PID 转换、权限预检、默认输出、状态与错误消息 |
| `AppVolume/Prototype/PrototypePanel.swift`、`VerificationOptions.swift` | M1 验证面板与脚本化验证的启动参数 |
| `AppVolume/Audio/GainProcessor.swift` | 0–1 增益及静音处理 |
| `AppVolume/Applications/ApplicationRegistry.swift` | 音频进程发现、可见应用归并、应用退出处理 |
| `AppVolume/Applications/AudioApplication.swift` | 应用稳定身份、显示信息及当前音频进程集合 |
| `AppVolume/Settings/VolumeSettingsStore.swift` | 音量、静音、静音前音量的持久化和恢复 |
| `AppVolume/Settings/LoginItemController.swift` | 登录启动状态读取与变更 |
| `AppVolume/UI/VolumePanelModel.swift` | 主线程状态，用户意图到音频和设置的协调 |
| `AppVolume/UI/VolumePanel.swift` | 列表、音量、静音、状态及设置入口 |
| `AppVolume/Audio/OutputDeviceMonitor.swift` | 系统默认输出、设备可用性及格式变化 |
| `AppVolume/Resources/en.lproj/Localizable.strings`、`AppVolume/Resources/zh-Hans.lproj/Localizable.strings` | 简体中文和英文文案，由 SwiftPM 处理并随应用打包 |
| `AppVolume/UI/Localization.swift` | 定位应用内的本地化资源 bundle，为界面与错误文案提供一致读取入口 |
| `AppVolumeTests/` | 增益、状态转换、应用归并及资源失败回归测试 |
| `scripts/build-app.sh`、`scripts/package-dmg.sh` | 可复现构建与打包，build-app.sh 组装并签名 AppVolume.app |
| `README.md`、`docs/SETUP.md` | 使用入口、开发、安装、授权及发布步骤 |
| `docs/acceptance/` | 实际执行后产生的验收记录 |

核心接口约定如下，音频回调与资源操作的实现细节在 M1 固化。

- `ApplicationID` 为 `Hashable`、`Codable` 的稳定身份，优先使用所属应用 bundle ID，无 bundle ID 时使用规范化可执行文件路径，PID 仅作为当前会话信息。
- `AudioApplication` 包含 `id: ApplicationID`、`name: String`、`icon: NSImage?`、`processIDs: [AudioObjectID]`。
- `ApplicationRegistry.refresh() throws -> [AudioApplication]` 返回归并后的当前应用，内部保留已发现且尚未退出的暂停应用。
- `VolumeSettings` 包含 `volume: Double`、`isMuted: Bool`、`previousAudibleVolume: Double`，音量使用 0–1 值。
- `VolumeSettingsStore.load(for: ApplicationID) -> VolumeSettings` 与 `save(_: VolumeSettings, for: ApplicationID) throws` 管理持久化。
- `AudioController.start(application: AudioApplication, settings: VolumeSettings) throws` 建立或更新会话，`setGain(_: Float, for: ApplicationID)` 更新有效增益，`stop(applicationID: ApplicationID)` 和 `stopAll()` 释放资源。
- `ControlStatus` 为 `starting`、`active`、`unavailable`、`stopped`，`AudioController` 通过 `onStatusChange: ((ApplicationID, ControlStatus) -> Void)?` 发布变化，UI 在主线程消费。
- `OutputDeviceMonitor.start(onChange: @escaping () -> Void) throws` 注册设备变化，`stop()` 撤销监听。变化触发后由音频控制器串行读取最新设备并重建会话。
- `VolumePanelModel.setVolume(_: Double, for: ApplicationID)`、`toggleMute(for: ApplicationID)` 统一更新设置及有效增益，避免 UI 直接操作音频资源。

### M1 已验证的接口与实测事实

- `ProcessTapSession` 是 `final class`，由控制线程串行调用。`start(processObjects:outputDeviceID:gain:) throws` 按 tap → 聚合设备 → 格式校验 → 回调 → 启动的顺序创建，任一步失败即逆序回滚；`stop() -> Error?` 幂等，清理顺序为停止设备 → 注销回调 → 销毁聚合设备 → 销毁 tap，失败后保留可重试状态。gain state 仅在设备确认停止或回调注销后释放，异步的设备销毁不作为依据。
- `ProcessTapBackend` 协议定义 9 个资源操作；`IOProcID` 是对 Core Audio 回调令牌的 `Hashable` 包装，因为 SDK 把该令牌声明为函数指针类型。
- `GainProcessor.render` 按声道顺序配对输入与输出，平面与交错布局可任意组合，在音频线程上零分配；`validateAudioFormats` 只接受小端 32 位 Float32 packed、采样率与声道数相同的格式。
- 权限闸门在注册 I/O 回调（`AudioDeviceCreateIOProcID`），该调用阻塞到用户作出选择；拒绝授权时 Core Audio 不报错，tap 只给出静音，原声不受影响。控制器在启动前用 `tcc_authorization_preflight`（私有符号，签名只在 macOS 15 上核实，仅在该版本及以上调用，否则视为未决定）预检，被拒时提示到系统设置。
- tap 使用 `CATapMutedWhenTapped`、私有、非独占的 stereo mixdown；聚合设备不设 `tapautostart`，它会使 `AudioDeviceStart` 阻塞到目标进程出声。实测 tap 与默认输出的格式均为交错立体声 Float32，采样率跟随输出设备。
- ad-hoc 签名的系统授权绑定 cdhash，重新构建后需要重新授权。

## 音频处理要求

- 音量 0–100% 对应 0–1 增益，50% 为样本乘以 0.5。修改应用增益时保持系统总音量原值。
- 同一应用及其音频子进程共用控制，浏览器标签页共用该浏览器的设置。
- 音频只在本机内存中处理。
- 实时回调使用预分配内存及 lock-free 增益读取，资源创建、释放和状态发布放在控制流程。
- 初始化中途失败时逆序清理已创建资源，确认回调结束后再释放其引用的状态。
- 开始处理时避免原声和处理声叠加，正常停止后恢复原应用输出。
- 权限拒绝、格式不支持、目标进程消失和设备变化须有明确错误或状态，按计划验证回退行为。
- ad-hoc 签名的完整性验证与系统音频授权行为分别验收，自签证书对授权保留的效果需要实测。

## 本地化与应用包

- 使用 `AppVolume/Resources/en.lproj/Localizable.strings` 和 `zh-Hans.lproj/Localizable.strings`。
- Package.swift 配置 `defaultLocalization: "en"` 和 `.process("Resources")`。
- 由构建脚本把生成的 `AppVolume_AppVolume.bundle` 放入 `.app/Contents/Resources/`，内容就位后签名。
- Localization 入口定位应用内资源 bundle，Foundation 和 SwiftUI 显式使用该 bundle。
- 在移出构建目录的实际 `.app` 中验收中英文资源加载。
- bundle ID 使用 `com.korwdrah.AppVolume`，开发运行路径为 `build/AppVolume.app`。
