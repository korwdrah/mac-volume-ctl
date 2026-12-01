# AppVolume 模块开发计划与进度

更新日期 2026-12-01 · 需求基线 [PRD.md](PRD.md)

公开仓库 [korwdrah/mac-volume-ctl](https://github.com/korwdrah/mac-volume-ctl)，开发主分支 `main`，已关联 `origin/main`。

## 进度计算

总进度 **10 / 100，10%**。需求与跟踪文档已完成。功能开发及发布为 **0 / 90**。

每项工作使用“待开始、进行中、阻塞、待验收、已完成”状态。只有满足本项完成条件且记录证据后，才计入该项全部权重。其他状态计 0 分。总进度为已完成项权重之和，范围 0–100%。

验收使用“未执行、通过、失败、阻塞”状态。每次更新同步修改工作项、验收表、证据记录及总分。需求改变时同步更新 PRD 和对应验收要求，并记录权重变化。

## 开发方案

**架构方案** — 使用 Swift 实现原生 macOS 应用，SwiftUI 承载菜单栏面板，AppKit 提供应用身份和图标。Core Audio process taps 负责逐应用音频处理，串行控制流程管理音频资源生命周期，界面通过主线程模型读取控制状态。先运行音频原型，再确认并固化实际音频管线。

**技术栈** — Swift、SwiftUI、AppKit、Core Audio、ServiceManagement、SwiftPM 应用与测试 target（Command Line Tools）、Swift Testing、本地设置存储、DMG 打包工具。

## 全局约束

- 仅支持 Apple Silicon，最低目标 macOS 14.2。
- 音量范围 0–100%，100% 为单位增益，50% 为 0.5 倍样本增益，0% 为静音。
- 保持系统总音量原值，同一应用跨输出设备共用设置。
- 音频只在本机内存中处理。
- 默认关闭登录启动，跟随系统语言和浅深色外观。
- 应用首次识别后显示，暂停保留，退出移除，同一浏览器归并一行。
- 控制失败时恢复正常输出、禁用对应滑块并自动重试。
- 以实际验收证据更新进度，原型、构建和完整验收分别记录结果。

## 重点审查场景

| 场景 | 预期行为 | 归属 |
| --- | --- | --- |
| 部分音频资源创建后失败 | 清理已创建资源，原应用仍能出声 | M1、M4 |
| Chrome 音频子进程重启 | 应用保持同一行，新进程继承保存的音量 | M2 |
| 持久化文件字段缺失或数值越界 | 缺失字段使用默认值，音量归一到 0–1，应用可启动 | M3 |
| 连续切换设备时旧恢复任务返回 | 采用最新默认输出，旧任务释放资源并停止覆盖新状态 | M4 |
| 静音应用在权限撤销或故障时回退 | 状态明确标为不可控制，按 PRD 恢复正常输出，恢复控制后重新应用静音 | M4 |

## 模块与依赖

| 模块 | 内容 | 前置依赖 | 工作项 | 权重 |
| --- | --- | --- | --- | --- |
| M1 | 工程与音频原型 | D1、D2 | T1 | 15 |
| M2 | 应用发现与进程归并 | M1 | T2 | 10 |
| M3 | 菜单栏控制与设置 | M1、M2 | U1、U2 | 20 |
| M4 | 设备路由与故障恢复 | M1、M2 | R1、R2 | 20 |
| M5 | 兼容性与完整验收 | M3、M4 | A1 | 10 |
| M6 | setup、DMG 与安装验证 | M5；开发 setup 从 M1 开始积累 | P1、P2 | 10 |
| M7 | GitHub 预览发布 | M5、M6 | P3 | 5 |

```mermaid
flowchart TD
    D[已确认需求与验收清单] --> M1[M1 工程与音频原型]
    M1 --> M2[M2 应用发现与归并]
    M2 --> M3[M3 菜单栏控制与设置]
    M2 --> M4[M4 设备路由与故障恢复]
    M3 --> M5[M5 兼容性与完整验收]
    M4 --> M5
    M5 --> M6[M6 setup 与 DMG 安装]
    M6 --> M7[M7 GitHub 预览发布]
```

默认按 M1 → M2 → M3 → M4 → M5 → M6 → M7 顺序开发。M3 和 M4 在接口稳定后具备并行条件。每个模块可包含多个可独立审查的提交，完成条件以对应工作项为准。

## 文件与接口安排

以下为拟创建结构，实施时依据 M1 的实际验证调整，并同步本计划。

| 路径 | 职责 |
| --- | --- |
| `Package.swift` | macOS 应用、C 增益状态与测试 target，arm64、部署版本和构建配置 |
| `AppVolume/AppVolumeApp.swift` | 应用入口、菜单栏、启动和退出衔接 |
| `AppVolume/Info.plist` | 应用身份、菜单栏应用配置、音频权限说明 |
| `AppVolume/Audio/AudioController.swift` | 单应用音频会话集合，增益更新、停止与失败清理 |
| `AppVolume/Audio/ProcessTapSession.swift` | 单组进程的 tap、聚合设备、音频输入输出资源 |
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

## M1 工程与音频原型

详细 TDD 步骤见 [M1 工程与音频原型开发计划](specs/plans/2026-11-30-m1-audio-prototype.md)。

**文件** — 工程配置、应用入口、Info.plist、AudioController、ProcessTapSession、GainProcessor、增益与资源回归测试、初始 SETUP。

**输入** — 指定的音频进程、默认输出设备、0–1 增益。**输出** — 可启动授权的实际应用包及上述音频控制接口。

- [ ] 核实本机 SDK 与 Command Line Tools，建立 arm64 / macOS 14.2 的 SwiftPM 应用与测试 target，在 SETUP 记录复现命令。
- [ ] 增加 `testGainAtZeroHalfAndUnity`，验证固定样本在 0、0.5、1 增益下的结果，随后实现 GainProcessor。
- [ ] 通过实际应用包验证系统音频权限，记录允许与拒绝后的实际 API 行为。
- [ ] 指定一个真实发声进程，建立捕获、原声静音、增益和输出管线，验证单位增益和停止恢复。
- [ ] 增加 `testPartialSessionFailureReleasesResources`，在各资源创建步骤失败时验证已创建资源均被释放，再通过真实错误路径复核正常出声。
- [ ] 运行构建与针对性测试，完成 A01–A03 的音源测量和听音记录，更新 T1 状态。

**验收关卡** — 真实声音可以调节，系统总音量保持原值，输出无重复播放。若基础方案失败，先诊断和修正管线，再开展依赖它的集成。

## M2 应用发现与进程归并

**文件** — AudioApplication、ApplicationRegistry、归并回归测试。

**输入** — 当前音频进程及所属应用信息。**输出** — `refresh()` 和稳定的 ApplicationID，供 M3、M4 消费。

- [ ] 枚举音频进程，解析所属应用及图标，按稳定身份归并，PID 变化时更新现有会话进程集合。
- [ ] 实现暂停保留、退出移除和重新识别，保持名称排序稳定。
- [ ] 增加 `testBrowserAudioProcessReplacementKeepsIdentity` 和 `testPausedApplicationStaysUntilExit`，验证同一应用子进程替换、暂停与退出。
- [ ] 实测 Chrome 多标签页和子进程重建，完成 A04、A05 并更新 T2。

## M3 菜单栏控制与设置

**文件** — VolumePanelModel、VolumePanel、设置存储、登录启动控制、字符串资源、应用入口及状态回归测试。

**输入** — M2 应用集合及 M1 音频控制接口。**输出** — 可操作的菜单栏应用、可恢复设置及登录启动控制。

- [ ] 实现 VolumeSettings 的默认值、加载和保存，按 ApplicationID 存储，记录格式版本。
- [ ] 增加 `testMissingAndInvalidStoredValuesUseSafeDefaults` 和 `testSettingsSurviveReload`，覆盖字段缺失、非法数值、损坏数据与重新加载。保存失败时保留可操作的内存状态并显示简短状态。
- [ ] 实现音量和静音转换，增加 `testMuteRestoresFortyPercent`、`testPositiveSliderUnmutes`、`testZeroRemembersPreviousGain`，对照 PRD 的精确行为验证。
- [ ] 接入菜单栏面板及两个同时播放的真实应用，显示百分比、空状态、不可控制状态和固定排序。
- [ ] 接入登录启动、简体中文与英文、浅深色外观，并衔接退出入口。`Package.swift` 声明 `defaultLocalization: "en"`，在 AppVolume target 配置 `.process("Resources")`，本地化使用 en.lproj 和 zh-Hans.lproj 中的 Localizable.strings。
- [ ] 构建脚本用 `swift build --show-bin-path` 定位当前配置的产物，将 AppVolume_AppVolume.bundle 复制到 `build/AppVolume.app/Contents/Resources/`，核实两种语言资源齐全后签名。Localization 从 `Bundle.main` 定位该嵌套 bundle，Foundation 和 SwiftUI 文案显式使用该 bundle。SwiftPM 测试中的资源定位另行注入实际生成的资源 bundle，避免依赖测试进程的 Bundle.main。
- [ ] 先编写本地化资源加载测试，分别断言英文和简体中文键值符合预期，移除一种语言资源时测试失败，再完成资源复制与读取逻辑。在打包的 .app 中分别验证系统中英文显示，并将包移到构建目录外复测资源加载，记录到 A11。
- [ ] 执行 A06–A11，包含真实应用和电脑重启、登录启动验证，更新 U1、U2。

## M4 设备路由与故障恢复

**文件** — OutputDeviceMonitor、AudioController、ProcessTapSession、VolumePanelModel、恢复回归测试。

**输入** — M1 音频会话、M2 最新进程集合、M3 的保存设置。**输出** — 默认设备跟随、串行恢复、清晰故障状态和资源清理。

M4 可先以 VolumeSettings 接口和测试数据开发。用户可见的完整恢复验收使用 M3 成品。

- [ ] 注册默认输出及格式变化监听，串行重建会话，重建前释放原资源，成功后应用保存设置。
- [ ] 使用恢复代次淘汰过时结果，增加 `testLatestDeviceChangeWins`，验证连续设备切换后只保留最新路由。
- [ ] 对暂时失败实施单个受控重试任务，采用 1、2、4、8 秒递增并封顶 8 秒，成功、应用退出和工具退出时取消重试。记录该初始策略及实际恢复耗时。
- [ ] 增加 `testMutedSessionRecoversAfterPermissionFailure` 和 `testStopCancelsPendingRecovery`，验证失败回退、重新静音及退出后停止恢复。
- [ ] 实测正常退出、强制终止、权限拒绝与撤销、耳机断开重连、默认设备切换及微信通话。
- [ ] 完成 A12–A17，记录故障时的响度变化、断音和恢复耗时，分别更新 R1、R2。

## M5 兼容性与完整验收

**文件** — `docs/acceptance/` 实测记录及必要修复，PROGRESS.md。

**输入** — M3、M4 集成版本。**输出** — 目标应用与系统兼容性证据。

- [ ] 按 A18 建立 Chrome、网易云音乐、夸克网盘、微信的实际应用版本矩阵，逐个执行播放、调节、静音和恢复。
- [ ] 按 A19 准备 macOS 14.2 和 15.8 的 Apple Silicon 验收环境，记录机型、蓝牙耳机型号、系统版本和构建标识。
- [ ] 复核并记录重复播放、杂音、断音和视听同步情况，修复后重跑受影响验收项。
- [ ] 记录 A18、A19 结果并更新 A1，缺少系统或设备环境时明确标记阻塞和缺失证据。

## M6 setup、DMG 与安装验证

**文件** — 构建与打包脚本、README.md、docs/SETUP.md、安装验收记录。

**输入** — M5 验收版本和 M1 起积累的环境记录。**输出** — 可复现构建说明、Apple Silicon DMG、实际下载安装说明。

- [ ] 固化 Release 构建、应用包组装与预览签名流程，执行 `scripts/build-app.sh`，核实应用身份、架构和部署版本。
- [ ] 执行 `scripts/package-dmg.sh` 生成 DMG，检查可挂载及拖拽安装流程。
- [ ] 从干净检出按 SETUP 完成构建，补全依赖、授权、打包、仓库与发布步骤，完成 A20 并更新 P1。
- [ ] 使用实际下载来源的候选包验证 Gatekeeper、手动放行、权限和更新后表现，完成 A21 并更新 P2。候选包内容须与最终公开版本一致，记录获取方式和校验值。

## M7 GitHub 预览发布

**文件** — 仓库元信息、最终确定的许可证、README 和实际 Release 说明。

**输入** — M5 验收结果、M6 安装包和 setup。**输出** — 可访问的公开仓库与预览 Release。

- [ ] 核实用户 GitHub 身份与仓库可用性，完成应用名冲突检查和许可证选择，必要的用户决定保留为发布前置项。
- [ ] 检查版本号、源码、setup、安装包校验值及已知限制，准备完整发布内容。
- [ ] 建立或使用公开仓库，推送对应版本，创建预览 Release 并上传同一验收包。
- [ ] 从 Release 下载复核安装包及源码对应关系，记录实际链接，完成 A22 并更新 P3。

## 执行与验证约定

- 构建与测试使用 SwiftPM，`swift build` 构建，`swift test` 测试，`scripts/build-app.sh` 组装并签名 AppVolume.app，测试框架为 Swift Testing。每组使用具名 `@Suite struct`，单组按 `--filter AppVolumeTests.Suite名` 筛选，用 `swift test list` 核对发现结果。通过要求退出码为 0、执行预期测试且数量与该组定义一致并大于 0，零测试匹配视为失败。M1 验证这些命令并把最终命令写入 SETUP。
- 仅为增益正确性、状态转换、进程归并和资源恢复等具体回归风险增加针对性测试。真实授权、蓝牙、通话和安装体验使用实际应用包验收。
- 小任务完成后检查 diff 和验证结果，再按项目提交规范形成独立提交。例如 `feat(audio): add process tap playback`，发布相关文档使用 `docs(setup): document local builds`。
- 每个模块启动时将对应工作项改为进行中，实现完成后改为待验收，满足全部对应要求并附证据后改为已完成。模块内工作项可分别完成和计分。
- 当前仅完成计划拆解，总进度保持 10%。后续默认从 M1 开始，实际开发时再勾选步骤。

## 工作项

| 编号 | 工作项 | 权重 | 状态 | 完成条件与证据 |
| --- | --- | --- | --- | --- |
| D1 | 需求基线 | 5 | 已完成 | 已确认需求整理为 PRD.md，补充约定单独列明 |
| D2 | 量化跟踪与验收清单 | 5 | 已完成 | 本文件包含权重、验收要求、证据格式 |
| T1 | 音频原型与权限 | 15 | 待开始 | A01、A02、A03 通过，记录真实音频调节结果 |
| T2 | 应用发现与归并 | 10 | 待开始 | A04、A05 通过 |
| U1 | 菜单栏界面与独立控制 | 10 | 待开始 | A06、A07、A08 通过 |
| U2 | 设置持久化与登录启动 | 10 | 待开始 | A09、A10、A11 通过 |
| R1 | 设备切换与微信通话 | 10 | 待开始 | A12、A13、A14 通过 |
| R2 | 退出与故障恢复 | 10 | 待开始 | A15、A16、A17 通过 |
| A1 | 目标应用与系统兼容验收 | 10 | 待开始 | A18、A19 通过，列明实际系统、设备和版本 |
| P1 | 开发与发布 setup | 5 | 待开始 | A20 通过，按文档从干净检出完成构建 |
| P2 | DMG 与安装验证 | 5 | 待开始 | A21 通过，记录预览包首次打开体验 |
| P3 | GitHub 公开发布 | 5 | 进行中 | 公开仓库已创建并推送，Release 与安装包待交付，A22 待通过 |
| 合计 | | 100 | | 已完成权重 10 |

## 验收要求

| 编号 | 验收要求 | 状态 | 证据 |
| --- | --- | --- | --- |
| A01 | Apple Silicon 上可构建、启动真实应用包，获得系统音频授权并处理目标进程声音 | 未执行 | — |
| A02 | 使用可重复音源验证 100% 单位增益、50% 的 0.5 倍样本增益、0% 静音，记录测量方法、结果及误差 | 未执行 | — |
| A03 | 调应用滑块时系统总音量保持原值，调系统总音量时应用滑块保持原值，无原声与处理后声音重复播放 | 未执行 | — |
| A04 | 应用被识别到音频进程后出现，暂停后保留，退出后移除，重启后再次识别 | 未执行 | — |
| A05 | Chrome 多个标签页和音频子进程归并为一行，共用音量控制 | 未执行 | — |
| A06 | 菜单栏图标可打开面板，每行显示图标、名称、静音、滑块和百分比，名称排序稳定，空列表有状态提示 | 未执行 | — |
| A07 | 至少两个应用同时播放，调节其中一个时另一个音量设置与输出保持稳定，滑块操作可即时听辨 | 未执行 | — |
| A08 | 一键静音及恢复符合 PRD，拖至 0% 与静音中拖动滑块的行为一致 | 未执行 | — |
| A09 | 新应用默认 100%，应用、工具及电脑重启后分别恢复已保存的音量、静音状态和静音前音量 | 未执行 | — |
| A10 | 登录启动默认关闭，开启后下次登录自动启动，关闭后下次登录保持关闭 | 未执行 | — |
| A11 | 简体中文与英文随系统语言切换，浅深色外观正常，名称及百分比可读、控件可操作 | 未执行 | — |
| A12 | 蓝牙耳机断开、重连，以及与内置扬声器切换后，跟随默认输出恢复控制，应用设置保持一致 | 未执行 | — |
| A13 | 微信语音和视频通话分别验证接通、挂断、耳机麦克风启用，滑块可调接收声音，记录断音、杂音和延迟观察 | 未执行 | — |
| A14 | 微信通话期间断开、重连蓝牙耳机，输出恢复，控制状态符合实际，记录恢复耗时及异常 | 未执行 | — |
| A15 | 正常退出后原应用正常出声，再启动恢复设置，重复启停后保持正常 | 未执行 | — |
| A16 | 强制终止工具后原应用声音恢复，重新启动可恢复控制，记录恢复耗时与静音应用的实际行为 | 未执行 | — |
| A17 | 拒绝、撤销及重新授予权限流程可操作，控制失败时状态明确、滑块禁用、正常出声，自动重试成功后恢复保存设置 | 未执行 | — |
| A18 | Chrome、网易云音乐、夸克网盘、微信各完成播放、调节、静音及恢复验收，记录每个应用版本 | 未执行 | — |
| A19 | 在 macOS 14.2 及开发使用的 macOS 15.8 上验证启动、授权和核心控制，记录 Apple Silicon 机型及音频设备，其他系统的验证情况如实列明 | 未执行 | — |
| A20 | setup 覆盖依赖安装、首次授权、本地构建、DMG 打包、GitHub 仓库与 Release 发布，并从干净检出走通构建步骤 | 未执行 | — |
| A21 | DMG 可打开并拖入应用程序目录，使用实际下载包验证首次打开、系统放行、音频授权、重新启动与更新后权限表现，安装说明与实测一致 | 未执行 | — |
| A22 | 名称冲突检查和开源许可证选择已记录，公开仓库含源码与 setup，GitHub 预览 Release 提供可下载安装的 Apple Silicon DMG 和已知限制 | 未执行 | — |

音频体验验收须记录是否出现可听辨的重复播放、持续杂音、断音和视听不同步。出现影响正常使用的问题时标记失败，并记录复现步骤。尚无数值门槛的延迟、恢复耗时与资源占用在原型阶段测量，若需要新增发布门槛，先更新需求基线。

## 验收记录格式

每次验收至少记录以下信息，证据可链接到项目内记录、日志、截图、录屏或 GitHub 构建产物。

- 验收编号、日期、执行人、提交哈希或构建版本。
- macOS 版本、Mac 机型、输出设备型号、目标应用版本。
- 操作步骤、预期结果、实际结果、通过或失败结论。
- 失败时的复现条件、关联问题、修复后的复验结果。

## 当前风险与待验证事项

- Core Audio taps API 已查证，完整增益处理链尚未运行验证。
- 本机无完整 Xcode，开发依赖 Command Line Tools，XCTest 与 Instruments 不可用。手动签名应用的音频授权行为、真实设备上的音频管线尚未实测。
- 蓝牙设备切换、微信通话模式变化、多进程归并和强制终止恢复尚未验证。
- macOS 14.2 验收环境尚未准备，最低系统版本兼容性尚未验证。
- 预览包的 Gatekeeper 提示、手动放行与更新后授权行为尚未验证。
- GitHub 公开仓库已创建并完成首次推送，应用名称冲突、开源许可证和预览 Release 在发布阶段落实。

## 更新记录

| 日期 | 变化 | 总进度 |
| --- | --- | --- |
| 2026-11-30 | 根据已确认需求建立 PRD、工作项及验收清单，代码和运行验收待开始 | 10% |
| 2026-11-30 | 增加七个开发模块、依赖关系及实施计划，开发与验收待开始 | 10% |
| 2026-11-30 | 将模块开发计划、依赖、接口和步骤统一合并到 PROGRESS.md | 10% |
| 2026-11-30 | 创建公开仓库并推送 main，提交身份改为 GitHub 用户名与隐私邮箱，P3 开始，A22 待验收 | 10% |
| 2026-11-30 | 在 specs/plans 增加 M1 TDD 计划，关联 A01–A03，T1 待开始 | 10% |
| 2026-12-01 | M1 构建基线改为 SwiftPM 与 Command Line Tools，测试框架改为 Swift Testing，不依赖完整 Xcode | 10% |
| 2026-12-01 | 补齐具名 suite 与测试数量检查、本地化资源打包和读取约定，自签证书授权效果待验证 | 10% |
