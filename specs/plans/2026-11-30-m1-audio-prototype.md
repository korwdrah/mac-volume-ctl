# M1 工程与音频原型 TDD 开发计划

> **For agentic workers:** Implement this plan task-by-task using the user-authorized execution approach. Steps use checkbox (`- [ ]`) syntax for tracking.

**目标** — 建立 Apple Silicon 应用和测试工程，针对一个真实音频进程完成捕获、增益、输出和停止恢复，通过 PROGRESS 中 T1 对应的 A01–A03。

**架构** — Swift 原生应用通过 Core Audio process tap 读取指定进程音频，条件静音原始输出，在私有聚合设备的 I/O 回调中将处理后的声音送往启动时的系统默认输出。音频资源由串行控制流程创建和清理，回调读取预分配的原子增益状态。系统调用适配器提供故障注入边界，真实设备行为通过应用包验证。

**技术栈** — Swift 6.1.2、Swift Testing、SwiftUI、Core Audio、C11 原子变量、SwiftPM 可执行 target、C target 与测试 target（Command Line Tools）。

**需求依据** — [PRD.md](../../PRD.md) 的 F03、F07、F08 与技术验证基线，[PROGRESS.md](../../PROGRESS.md) 的 M1、T1、A01–A03。

## 全局约束

- 仅支持 Apple Silicon，部署目标 macOS 14.2。
- 0%、50%、100% 分别为 0、0.5、1 倍样本增益，保持系统总音量原值。
- 音频只在本机内存中处理，开始处理和结束处理都须避免原声与处理声叠加。
- 正常停止与初始化失败均释放资源并恢复原应用出声。
- M1 使用指定 PID 和音频进程对象验证，后续 M2 接入应用发现与归并。
- M1 获取启动时的默认输出，设备切换、自动重试、微信通话和完整菜单栏由后续模块推进。
- T1 权重为 15，仅 A01、A02、A03 全部通过后计入，总进度届时为 25%。

## 当前环境与前置依赖

2026-11-30 核实环境，2026-12-01 完成命令实测：本机未安装完整 Xcode（`/Applications`、`~/Applications` 及 Spotlight 均无），`xcodebuild` 不可用。M1 不依赖 Xcode，使用 Command Line Tools 16.4、Swift 6.1.2 和 macOS 15.5 SDK。SDK 头文件包含 process taps、`CATapMutedWhenTapped`、聚合设备 tap 列表及 PID 到音频进程对象的转换声明。

在临时目录用同构的 SwiftPM 包实测，以下结论是本计划命令的依据：

- `platforms: [.macOS("14.2")]` 将产物部署目标定为 14.2，`otool` 显示 `minos 14.2`、arm64，构建无警告。
- XCTest 在此环境不可用（`no such module 'XCTest'`），测试统一使用 Swift Testing（`import Testing`、`@Test`、`#expect`）。
- 测试放在具名 `@Suite struct` 中，`swift test --filter <测试 target>.<suite 名>` 可筛选对应 suite。2026-12-01 复核发现顶层 `@Test` 使用 suite 筛选时可能执行零条测试并返回 0，验收必须同时确认实际执行的测试名称、数量及退出码。测试不执行应用入口 `@main`。
- `swift test --sanitize thread` 可用，人为制造的非原子竞争被报告且退出码为 1。
- 手动组装的 `.app` 经 `codesign --force --sign -` 签名后通过 `codesign --verify --deep --strict`。
- 当前 CLT 缺少 `xcstringstool`。SwiftPM 的 `.process` 在本机仅复制 `.xcstrings` 原文件，后续本地化采用 `en.lproj/Localizable.strings`、`zh-Hans.lproj/Localizable.strings`，资源打包与读取约定见 PROGRESS 的 M3。

尚未实测、在对应任务验证：ad-hoc 签名下的音频权限行为（任务 5），真实设备上的 Core Audio 管线（任务 4、6）。Instruments（`xctrace`）不可用，需要性能分析时再安装 Xcode。

执行前确认 `xcode-select -p` 为 `/Library/Developer/CommandLineTools`。在其他环境中如需指定，`DEVELOPER_DIR` 仅作用于当前任务命令环境。

## 重点审查场景

| 场景 | 必须满足的行为 | 验证任务 |
| --- | --- | --- |
| 权限拒绝或目标进程退出 | 返回可理解的错误，已创建资源全部释放 | 任务 3、5 |
| 聚合设备、I/O 注册或启动中途失败 | 按逆序回滚，重复停止安全 | 任务 3 |
| 音频 buffer 为空、帧数或布局变化 | 清零未写输出，避免越界及旧数据残留 | 任务 2、4 |
| 增益修改与回调并发 | 每个音频块读取一次有效增益，状态释放前停止并销毁回调 | 任务 2、3 |
| 100% 时同时听到原声与处理声 | 原始流条件静音，停止后原声恢复，处理时无双路叠加 | 任务 4、6 |

## 文件责任

| 创建路径 | 职责 |
| --- | --- |
| `Package.swift` | arm64、macOS 14.2、SwiftPM 可执行 target、C target 与测试 target |
| `scripts/build-app.sh` | 将 SwiftPM 产物组装为 `build/AppVolume.app` 并签名 |
| `AppVolume/AppVolumeApp.swift` | 应用入口及 M1 验证入口 |
| `AppVolume/Info.plist` | 固定 bundle ID、LSUIElement、音频权限说明 |
| `AppVolume/Audio/GainState.h`、`GainState.c` | 控制线程写入、回调线程读取的原子 Float32 状态，作为 C target `GainStateC` 供 Swift 导入 |
| `AppVolume/Audio/GainProcessor.swift` | Float32 平面及交错样本的增益和输出清零 |
| `AppVolume/Audio/ProcessTapBackend.swift` | 可注入的 Core Audio 资源操作契约 |
| `AppVolume/Audio/CoreAudioProcessTapBackend.swift` | tap、聚合设备、格式检查、I/O 注册与启停的真实适配 |
| `AppVolume/Audio/ProcessTapSession.swift` | 单组进程会话生命周期与逆序清理 |
| `AppVolume/Audio/PrototypeAudioController.swift` | PID 转换、会话启动、增益更新和错误状态 |
| `AppVolume/Prototype/PrototypePanel.swift` | 验证 PID、开始、停止、0–100% 增益和状态的临时面板 |
| `AppVolumeTests/` | 增益、buffer、资源失败及原型控制测试（Swift Testing） |
| `docs/SETUP.md` | 环境、构建、测试、启动和授权步骤 |
| `docs/acceptance/m1-audio-prototype.md` | 实测环境、命令、测量结果及 A01–A03 证据 |

M1 的 PrototypeAudioController 和临时面板在后续模块接入正式应用身份与菜单栏时整合。[ARCHITECTURE.md](../../ARCHITECTURE.md) 中面向完整应用的 AudioController 接口在 M2/M3 接入，M1 先保持单会话边界。

## TDD 执行规则

每个任务使用 Red → Green → Refactor。Red 需观察到目标行为缺失导致的失败，工程配置和测试发现错误先修复后重跑。Green 实现使目标测试通过，Refactor 保持测试通过，再形成独立提交。任务 6 的真实权限和听音使用先写预期、再执行、记录偏差、修复后复验的流程。

共享命令如下，首个任务建立包后在仓库根目录执行。

```bash
swift build
swift test
scripts/build-app.sh
```

每个测试文件建立同名 `@Suite struct`，例如 GainProcessorTests.swift 内定义 `@Suite struct GainProcessorTests`，该组 `@Test` 都放在 suite 中。单组命令为 `swift test --filter AppVolumeTests.GainProcessorTests`，其他组替换 suite 名。

通过必须同时满足退出码为 0、日志包含预期 suite 和测试名称、实际执行数量与当前该组定义的测试数量一致且大于 0。`No matching test cases were run` 或 `0 tests passed` 均视为验证失败。首次运行先检查 `swift test list` 的发现结果，后续新增测试时同步核对数量。Thread Sanitizer 使用 `swift test --sanitize thread`，同样核对筛选结果和实际执行数量，并检查竞争报告。

真实运行先执行构建脚本，再 `open build/AppVolume.app`，保持 bundle ID `com.korwdrah.AppVolume` 和应用路径稳定。构建脚本在 M1 组装可执行文件及 Info.plist，M3 接入资源后须同步复制资源 bundle 并在全部内容就位后签名。

## 任务 1 — 工程与增益计算

**文件** — `Package.swift`、`scripts/build-app.sh`、入口、Info.plist、GainProcessor.swift、`AppVolumeTests/GainProcessorTests.swift`、SETUP。

**接口** — `GainProcessor.apply(input: UnsafeBufferPointer<Float>, output: UnsafeMutableBufferPointer<Float>, gain: Float)` 处理等长样本，有限增益限定在 0–1，非有限增益返回静音值。相同输入输出地址支持原地计算。

- [x] **准备** — 核实 Command Line Tools、SDK 和编译目标，建立 SwiftPM 可执行 target 与测试 target，确认测试可被发现。部署版本 `14.2`、arm64，固定 bundle ID，启用 Swift 6 语言模式，可执行 target 排除 Info.plist。单元测试不执行应用入口，不发起真实音频请求。
- [x] **Red** — 先创建以下测试，对尚无实际增益行为的 GainProcessor 执行，记录预期失败。

```swift
import Testing
@testable import AppVolume

@Suite struct GainProcessorTests {
    @Test func testGainAtZeroHalfAndUnity() {
        let input: [Float] = [-1, -0.5, 0, 0.5, 1]
        #expect(render(input, gain: 0) == [0, 0, 0, 0, 0])
        #expect(render(input, gain: 0.5) == [-0.5, -0.25, 0, 0.25, 0.5])
        #expect(render(input, gain: 1) == input)
    }
}
```

测试辅助函数 `render(_:gain:) -> [Float]` 在测试文件中分配等长输出，并调用上述 `apply`。同组增加 `testEmptyInput`、`testInPlaceProcessing` 和 `testInvalidGainProducesSilence`，初始共 4 条测试，非法输入包含 NaN、正负无穷，有限越界值分别限制到 0 和 1。

- [x] **Green** — 实现 apply，以等长 buffer 为调用前置条件，完成逐样本增益、有限值范围限制和空输入处理。
- [x] **验证** — 用 `swift test list` 确认该 suite 中的 4 条测试，再运行 `swift test --filter AppVolumeTests.GainProcessorTests`，核对执行名称和数量为 4。全部通过后执行 `swift build` 和 `scripts/build-app.sh`，记录实际命令和 Swift、Command Line Tools 版本。
- [x] **Refactor / 提交** — 清理测试辅助逻辑，重跑同组测试，提交 `feat(audio): add tested gain processing`。

## 任务 2 — 原子增益与音频块处理

**文件** — GainState.h/.c（SwiftPM C target `GainStateC`）、GainProcessor.swift、`AppVolumeTests/GainStateTests.swift`、`AudioBufferRenderingTests.swift`。

**接口** — C 声明 `AVGainState *AVGainStateCreate(float gain)`、`void AVGainStateStore(AVGainState *, float gain)`、`float AVGainStateLoad(const AVGainState *)`、`void AVGainStateDestroy(AVGainState *)`，创建失败可返回空指针。Swift 增加 `GainProcessor.render(input: UnsafePointer<AudioBufferList>, output: UnsafeMutablePointer<AudioBufferList>, gain: Float)`。

- [x] **Red** — GainStateTests 先断言创建后为 1，写入 0.5 后读取为 0.5，非法值遵循任务 1 的约定。并发测试 `testConcurrentUpdatesReadFiniteUnitGain` 在独立队列写入 0、0.5、1，读取值始终在集合内，结束并同步所有读取后销毁状态。
- [x] **Green** — 使用 C11 lock-free 原子变量保存 Float32 位表示，创建时验证原子操作为 lock-free，不满足时返回初始化错误。音频块内读取一次增益，创建与销毁发生在控制线程。`Package.swift` 增加 C target `GainStateC`，显式列出 `GainState.c` 并以所在目录为公开头文件路径；可执行 target 排除两个 C 文件，Swift 侧通过 `import GainStateC` 调用。
- [x] **Red** — AudioBufferRenderingTests 覆盖交错立体声、双 buffer 平面立体声、空输入、空数据指针、不同 buffer 数量以及输出容量大于输入。断言各声道分别乘以 0.5，未填充的输出范围为零，前后哨兵值保持原值。
- [x] **Green** — 实现 render，先清零有效输出内存，在已验证为匹配 Float32 布局的范围内处理样本，按实际字节容量约束访问。
- [x] **Refactor / 验证 / 提交** — 运行 GainStateTests、AudioBufferRenderingTests、GainProcessorTests，使用 `swift test --sanitize thread --filter AppVolumeTests.GainStateTests` 复核增益并发测试，全部通过后提交 `feat(audio): render buffers with atomic gain`。真实音频性能验收使用常规 Debug 构建。

## 任务 3 — 资源生命周期及失败回滚

**文件** — ProcessTapBackend.swift、ProcessTapSession.swift、`AppVolumeTests/FakeProcessTapBackend.swift`、`ProcessTapSessionTests.swift`。

**接口** — `ProcessTapSession.init(backend: any ProcessTapBackend)`，`start(processObjects: [AudioObjectID], outputDeviceID: AudioObjectID, gain: Float) throws`、`setGain(_ gain: Float)`、`stop()`，以及只读 `isRunning: Bool`。同一会话重复启动返回 `alreadyStarted` 错误，stop 可重复调用。

ProcessTapBackend 契约包括下列操作，真实实现和测试实现使用同一协议。

- `createTap(processObjects: [AudioObjectID]) throws -> AudioObjectID`、`destroyTap(_ id: AudioObjectID) throws`。
- `createAggregate(tapID: AudioObjectID, outputDeviceID: AudioObjectID) throws -> AudioObjectID`、`destroyAggregate(_ id: AudioObjectID) throws`。
- `validateFormat(deviceID: AudioObjectID, tapID: AudioObjectID) throws`。
- `createIOProc(deviceID: AudioObjectID, gainState: OpaquePointer) throws -> AudioDeviceIOProcID`、`destroyIOProc(deviceID: AudioObjectID, ioProcID: AudioDeviceIOProcID) throws`。
- `startDevice(deviceID: AudioObjectID, ioProcID: AudioDeviceIOProcID) throws`、`stopDevice(deviceID: AudioObjectID, ioProcID: AudioDeviceIOProcID) throws`。

- [x] **Red** — 编写下表中的参数化用例，FakeProcessTapBackend 为每次调用记事件，可在指定步骤抛出 OSStatus 错误，先验证空实现不满足要求。

| 测试 | 精确断言 |
| --- | --- |
| `testStartsSessionInResourceOrder` | createTap → createAggregate → validateFormat → createIOProc → startDevice |
| `testPartialSessionFailureReleasesResources` | 分别在上述每一步注入失败，之后已成功创建的资源按逆序销毁，无活跃资源 |
| `testFailedDeviceStartDestroysCallback` | 尝试停止已尝试启动的设备，然后销毁 I/O、聚合设备和 tap，最后释放 gain state |
| `testStopIsIdempotent` | 成功启动后调用两次 stop，清理事件仅出现一组，isRunning 为 false |
| `testRepeatedStartKeepsExistingSession` | 再次 start 返回 alreadyStarted，原会话资源与增益保持原值 |
| `testCleanupContinuesAfterFailure` | 停止或销毁操作失败后继续尝试其余可安全释放资源，并保留错误；仍有回调引用的 gain state 保留至安全释放 |
| `testGainChangeDoesNotRecreateResources` | 增益从 1 改为 0.5 后，资源创建和销毁调用计数保持原值 |

- [x] **Green** — 记录每项已创建资源，串行 start/setGain/stop，初始化失败立即回滚。清理顺序为 stopDevice、destroyIOProc、destroyAggregate、destroyTap，确认回调已结束后释放 gain state。清理失败保留可重试状态并报告错误。
- [x] **验证** — 执行 ProcessTapSessionTests 及已有增益测试，确认每个注入点的资源计数与期望事件匹配。stop 返回前保证成功清理路径的回调不再访问增益状态。
- [x] **Refactor / 提交** — 合并重复清理路径，重跑上述测试，提交 `feat(audio): roll back partial tap sessions`。

## 任务 4 — Core Audio 真实适配与回调

**文件** — CoreAudioProcessTapBackend.swift、`AppVolumeTests/AudioFormatValidationTests.swift`、SETUP 中的原型运行准备。

**接口** — CoreAudioProcessTapBackend 实现任务 3 的协议。内部 `validateAudioFormats(input: AudioStreamBasicDescription, output: AudioStreamBasicDescription) throws` 仅接受当前管线可正确处理的 Float32 PCM 格式，检查采样率、声道及平面/交错布局是否匹配，其他格式返回明确错误。

- [x] **Red** — AudioFormatValidationTests 覆盖匹配的平面和交错 Float32、Int16、采样率不匹配、声道不匹配，先断言接受及拒绝行为；unsupported format 必须在开始 I/O 前失败。
- [x] **Green** — 实现格式检查，再实现私有 stereo mixdown tap，指定目标音频进程对象，采用 `CATapMutedWhenTapped`，避免在尚未读取时永久静音原始流。
- [x] **Green** — 创建包含 tap 和默认输出子设备的私有聚合设备，设置 tap 自动启动及所需时钟同步参数，读取实际输入输出流格式。若实际布局无法直接处理，依据本任务失败用例完成匹配或转换后再继续验收，并同步接口及测试。
- [x] **Green** — I/O 回调一次读取原子增益并调用 render。回调路径只访问预分配内存，错误状态在控制流程发布。记录具体 Core Audio API 的 OSStatus 和失败阶段。
- [x] **验证** — 运行格式、buffer、资源测试及 build。真实 API 的 Swift 导入签名以当前 SDK 编译结果为准，尤其核实 tap 初始化、设备字典和 I/O 回调生命周期。
- [x] **Refactor / 提交** — 清理适配器内部重复错误处理，保持协议边界，提交 `feat(audio): connect core audio tap playback`。

## 任务 5 — 原型控制入口与权限

**文件** — PrototypeAudioController.swift、PrototypePanel.swift、入口、Info.plist、`AppVolumeTests/PrototypeAudioControllerTests.swift`、SETUP。

**接口** — `@MainActor PrototypeAudioController` 暴露 `start(pid: pid_t) throws`、`setGain(_ gain: Float)`、`stop()`，以及只读 `state` 和 `errorMessage`。状态为 idle、starting、running、failed。初始化接口为 `init(session: ProcessTapSession, resolveProcess: @escaping (pid_t) throws -> AudioObjectID, defaultOutput: @escaping () throws -> AudioObjectID)`，测试注入闭包，生产闭包调用 Core Audio 属性查询。

- [x] **Red** — 控制器测试断言 PID 无效或进程消失时不启动会话，默认输出不存在时报告错误；授权/启动错误返回 failed，并调用会话清理。成功后 stop 回到 idle，更新增益使用已有会话。
- [x] **Green** — 用 `kAudioHardwarePropertyTranslatePIDToProcessObject` 将指定 PID 转换为 AudioObjectID，查询当前默认输出，连接任务 3 的会话，显示可理解的错误和 OSStatus 诊断。
- [x] **Green** — 建立最小验证面板，提供 PID 输入、开始、停止、0–100% 增益和运行状态。App 的正常退出衔接 stop，单元测试不执行应用入口，不会自动捕获音频。
- [x] **Green** — Info.plist 添加 `NSAudioCaptureUsageDescription`，说明在本机调整应用声音的用途。界面提示用户根据系统实际权限页面重新授权，SETUP 记录经过实测的步骤。
- [x] **验证** — 运行 PrototypeAudioControllerTests 和全部测试，再执行 `scripts/build-app.sh` 并启动实际 `.app`，分别验证首次允许、拒绝和重新授权。真实授权结果单独写入验收记录。若重新构建后系统重复弹出授权，先记录签名身份、应用路径和重建前后的表现，再评估本地自签证书方案。自签证书对授权保留的效果标为待验证，验证有效后再将步骤写入 SETUP。
- [x] **Refactor / 提交** — 统一状态与失败消息，提交 `feat(audio): add permission aware prototype`。

## 任务 6 — 真实音频验收与 M1 完成

**文件** — `docs/acceptance/m1-audio-prototype.md`、docs/SETUP.md、PROGRESS.md，及验收失败所需的最小代码修复。

**输入** — 实际应用包、一个持续播放的可重复音源及其 PID、系统默认输出设备。**输出** — A01–A03 实测结论和可复现说明。

- [x] **先写预期** — 在验收记录列出构建标识、macOS、机型、输出设备、目标应用版本、PID 识别方法和下表的预期结果，结果初始均标为未执行。

| 编号 | 操作与观察 | 通过条件 |
| --- | --- | --- |
| A01 | 构建、打开 .app、授权、选择目标 PID、开始、正常停止 | 真实目标进程的声音经过处理，停止后原声恢复 |
| A02 | 在 render 的离线测试边界使用固定音源样本，记录 RMS；真实播放再依次切换 100%、50%、0% | 非静音输入下，RMS 比值为 1、0.5、0，浮点比较容差 1e-6；实际输出听音与设置一致 |
| A03 | 固定系统音量后调应用增益，再固定应用增益调系统音量 | 应用调节前后系统可读音量属性相同；系统调节后应用增益相同；处理期间无原声叠加 |

- [x] **执行并记录偏差** — 保持系统音量和音源稳定进行比较，保存可复现测试结果及听音结论。可读音量属性不存在的设备记录实际系统控制行为和验证方法。离线 RMS 测量与设备实测各自记录证据。
- [x] **修复并复验** — 失败时保留原始结果、复现步骤，补充能锁定原因的回归测试，观察 Red 后修复并重跑受影响验收项。检查目标进程在验证期间退出、拒绝权限、正常退出后出声恢复。
- [x] **完成判定** — 全部测试通过且 A01–A03 具备真实验收证据时，将 T1 标为已完成、记录 A01–A03 证据、勾选 M1 对应步骤，总进度更新为 25%。缺少授权或设备实测时按事实标为待验收或阻塞。
- [x] **提交** — 执行 `git diff --check`，提交 `docs(audio): record m1 acceptance results`，在记录中引用代码构建标识。

## 完成检查

- [x] 六个任务均按 Red → Green → Refactor 留下结果，资源失败和原子状态测试通过。
- [x] `Package.swift`、构建脚本、C target 与测试文件均纳入 Git，`.build/`、`build/` 等生成产物由 .gitignore 排除。
- [x] SETUP 可指导复现构建、测试、打开应用、选择 PID 和授权。
- [x] PROGRESS 中 T1、A01–A03 状态与证据一致，后续 M2 可复用已验证的会话和增益处理。

当前文档为 M1 的执行计划。计划编写完成时，T1 保持待开始，总进度为 10%。2026-12-01 执行完成：六个任务均留下 Red → Green → Refactor 结果，A01–A03 通过，T1 已完成，总进度 25%，实测证据见 [M1 验收记录](../../docs/acceptance/m1-audio-prototype.md)。
