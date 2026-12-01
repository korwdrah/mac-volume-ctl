<div align="center">

# AppVolume

**在 Mac 菜单栏里，调好每个应用的音量。**

Apple Silicon · macOS 14.2+ · Swift

[快速开始](#快速开始) · [当前能力](#当前能力) · [开发路线](#开发路线) · [项目文档](#项目文档)

</div>

---

AppVolume 是一个轻量的 macOS 菜单栏音量工具，目标是让每个应用拥有独立的音量滑块。听音乐、看视频、接收消息时，可以分别控制它们的声音。

滑块范围为 **0–100%**，在系统总音量基础上调节应用增益。例如，应用设为 50% 时，音频样本乘以 0.5，系统总音量保持原值。音频处理在本机内存中完成。

## 当前能力

项目处于 **M1 音频原型阶段**，源码位于 `feat/m1-audio-prototype` 分支。

| 能力 | 当前状态 |
| --- | --- |
| 菜单栏原型面板 | 可输入正在播放声音的进程 PID |
| 0–100% 增益 | 支持实时调节，0% 静音 |
| 系统音频授权 | 提供状态提示与系统设置入口 |
| 会话启停 | 正常停止后恢复原进程输出 |
| 自动化测试 | 72 条测试通过，原子增益的 4 条测试通过 Thread Sanitizer |
| 真实音频验证 | macOS 15.8，内置扬声器与 WH-1000XM3 蓝牙耳机已有验收记录 |

自动应用列表、子进程归并、设置记忆和完整设备恢复按后续模块推进。最新权限修复已通过回归测试，修改后的真实授权弹窗与听音仍待复验。[开发进度](PROGRESS.md)、[M1 验收记录](docs/acceptance/m1-audio-prototype.md)

## 快速开始

准备一台 Apple Silicon Mac 和 Command Line Tools。当前验证工具链为 CLT 16.4、Swift 6.1.2、macOS 15.5 SDK。

### 1. 获取源码

```bash
git clone --branch feat/m1-audio-prototype https://github.com/korwdrah/mac-volume-ctl.git
cd mac-volume-ctl
```

### 2. 构建应用

```bash
scripts/build-app.sh
open build/AppVolume.app
```

脚本通过 SwiftPM 构建 arm64 可执行文件，组装 `build/AppVolume.app` 并进行 ad-hoc 签名。Release 构建使用 `scripts/build-app.sh -c release`。

### 3. 调节声音

1. 让目标进程播放声音，取得它的 PID。
2. 点击菜单栏里的扬声器图标，输入 PID，点击“开始”。
3. 按系统提示授予音频录制权限，再拖动滑块调节。
4. 点击“停止”，恢复该进程的正常输出。

以系统播放器验证时，可在两个终端中分别执行下列命令。将音频路径替换为本机文件。

```bash
# 终端 A
afplay /absolute/path/to/audio.wav

# 终端 B
pgrep -x afplay
```

浏览器等多进程应用需要定位实际音频进程。M1 可先用 `afplay` 验证基础链路，更多操作和固定测试音的生成步骤见开发说明。[本地开发与授权](docs/SETUP.md)

## 测试

```bash
swift test list
swift test
swift test --filter AppVolumeTests.GainProcessorTests
swift test --sanitize thread --filter AppVolumeTests.GainStateTests
```

单组测试按具名 suite 筛选。运行后核对预期测试及数量，零条匹配按失败处理。

## 兼容性与原型边界

- **部署目标为 macOS 14.2+**，当前实机验收覆盖 macOS 15.8。最低系统版本的实际运行仍待验证。
- 原型会话使用启动时的系统默认输出设备，运行期间的切换、断连及通话场景在 M4 验收。
- 音频授权预检在 macOS 15+ 使用动态加载的私有 TCC 符号，其签名仅在 macOS 15.8 核实。符号不可用或系统较早时回退为未知状态，实际授权与捕获行为需要实测。
- ad-hoc 签名在重新构建后可能再次触发授权。签名、权限及安装体验的实测说明见 SETUP。

## 开发路线

| 阶段 | 交付目标 | 进度 |
| --- | --- | --- |
| M1 | 工程、音频管线与权限原型 | 已完成基础验收，review 修复待真实场景复验 |
| M2 | 应用发现、音频子进程归并 | 待开发 |
| M3 | 正式菜单栏、静音、设置记忆 | 待开发 |
| M4 | 默认设备跟随、蓝牙与故障恢复 | 待开发 |
| M5 | 目标应用和系统兼容性验收 | 待执行 |
| M6 | setup、DMG 与安装验证 | 待交付 |
| M7 | GitHub 预览 Release | 仓库已建立，Release 待交付 |

验收重点覆盖 Chrome、网易云音乐、夸克网盘和微信，蓝牙耳机为主要输出场景。各项完成条件与证据在进度文档中维护。[完整验收清单](PROGRESS.md)

## 项目文档

| 文档 | 内容 |
| --- | --- |
| [PRD](PRD.md) | 产品目标、交互行为和发布要求 |
| [ARCHITECTURE](ARCHITECTURE.md) | 模块职责、音频管线和接口约定 |
| [PROGRESS](PROGRESS.md) | 工作项权重、依赖与验收状态 |
| [SETUP](docs/SETUP.md) | 环境、构建、运行、权限与诊断 |
| [M1 TDD 计划](specs/plans/2026-11-30-m1-audio-prototype.md) | 实施步骤与测试要求 |
| [M1 验收记录](docs/acceptance/m1-audio-prototype.md) | 实测环境、结果与已知限制 |

开源许可证待发布前确定。
