# AppVolume 开发指南

## 项目与需求入口

AppVolume 是一个简洁的 macOS 菜单栏应用，按应用独立调节播放音量。GitHub 仓库为 `korwdrah/mac-volume-ctl`。

项目架构、模块职责、文件布局和接口约定见下方文档。

@ARCHITECTURE.md

- 产品需求见 [PRD.md](PRD.md)。
- 开发阶段依赖、工作项权重、进度和验收编号统一维护在 [PROGRESS.md](PROGRESS.md)。
- 模块的详细 TDD 计划放在 `specs/plans/YYYY-MM-DD-主题.md`。
- M1 执行 [工程与音频原型计划](specs/plans/2026-11-30-m1-audio-prototype.md)。
- 开始工作前检查当前分支、工作区和上述文档，保留用户及其他 Agent 的未提交改动。

初始化时仓库已有需求和计划文档，应用源码、Package.swift 和构建脚本待建立。ARCHITECTURE 中的源码布局和下文构建命令是实施约定，执行前核实实际文件。

## 平台与开发环境

- 第一版仅支持 Apple Silicon，最低目标 macOS 14.2。
- 使用 Command Line Tools、SwiftPM、SwiftUI、AppKit 和 Core Audio。
- 当前已验证的工具链为 Swift 6.1.2、Command Line Tools 16.4 和 macOS 15.5 SDK。
- 用户希望节省磁盘空间，开发采用现有 Command Line Tools。环境问题优先通过检查 SDK、编译参数和 SwiftPM 配置解决，安装完整 Xcode 涉及用户环境选择。
- 测试使用 Swift Testing，具名 `@Suite struct` 内定义 `@Test`，断言使用 `#expect`。

## 构建与测试

建立 SwiftPM 包后，在仓库根目录执行以下命令。

```bash
swift build
swift test list
swift test
swift test --filter AppVolumeTests.GainProcessorTests
swift test --sanitize thread --filter AppVolumeTests.GainStateTests
scripts/build-app.sh
open build/AppVolume.app
```

- 按计划执行 Red → Green → Refactor，先确认目标测试因行为缺失失败，再实现和重构。
- 测试通过须同时满足退出码为 0、运行了预期测试、数量与当前定义一致且大于 0。
- `No matching test cases were run` 或 `0 tests passed` 视为验证失败。用 `swift test list` 核实发现结果与筛选名称。
- 增益、状态转换、进程归并和失败清理使用针对性测试。系统权限、真实音频、蓝牙、通话和安装流程使用实际应用包验收。
- 单元测试保持音频硬件调用可注入，测试进程启动时保持真实捕获未启动。
- 构建后核实 arm64 架构和 macOS 14.2 部署目标。最低系统兼容性另外记录目标系统上的实测结果。

## 进度与证据

- 开始工作、完成实现、通过验收时同步更新 PROGRESS 中对应工作项和计划勾选。
- 只有满足对应全部完成条件并附证据的工作项计入权重。
- M1 对应 T1，A01–A03 全部通过后计入 15 分。
- 记录构建标识、系统版本、机型、设备与应用版本、操作步骤、实际结果及失败复验。
- 未执行的硬件或系统场景如实标记未执行或阻塞，完成其余可独立推进的工作。

## Git 提交规范

- 格式为 `<type>(<scope>): <subject>`，可附 Body 和 Footer。
- type 限于 `feat`、`fix`、`docs`、`style`、`refactor`、`test`、`chore`。
- subject 少于 50 个字符，以小写现在时动词开头，结尾省略句号。
- Body 和 Footer 每行约 72 个字符，最长 100 个字符。
- Body 说明修改动机及前后行为，使用现在时。
- Footer 仅用于 `BREAKING CHANGE:` 说明或 `Closes #123` 等议题引用。
- 回退提交使用 `revert: <original header>`，Body 包含原样一行 `This reverts commit <hash>.`。
- 无关修改分别提交，保证每个提交可独立审查和回退。
- 提交前检查暂存内容及 `git diff --cached --check`，按变更运行对应验证。
- 保持仓库配置中的 GitHub 身份，当前为 `korwdrah` 和 `90970566+korwdrah@users.noreply.github.com`。
- 生成产物、临时文件和签名私钥遵循 .gitignore，临时验证结束后清理本次创建的产物。
