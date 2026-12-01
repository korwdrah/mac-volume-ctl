# AppVolume 开发环境与本地运行

本文记录从干净检出到构建、测试和启动应用的实测步骤。验收结果见 [acceptance/](acceptance/)。

## 环境

- Apple Silicon Mac，macOS 14.2 及以上。
- Command Line Tools 16.4、Swift 6.1.2、macOS 15.5 SDK。构建和测试不需要完整 Xcode。
- XCTest 在仅安装 Command Line Tools 的环境不可用，测试统一使用 Swift Testing。

核实工具链：

```bash
xcode-select -p                                      # /Library/Developer/CommandLineTools
swift --version                                      # Apple Swift version 6.1.2
pkgutil --pkg-info=com.apple.pkg.CLTools_Executables # version: 16.4.0.0.1.1747106510
xcrun --show-sdk-version                             # 15.5
```

`xcode-select -p` 指向其他目录时，可对当前命令设置 `DEVELOPER_DIR=/Library/Developer/CommandLineTools`。

## 构建

```bash
swift build
scripts/build-app.sh
```

`scripts/build-app.sh` 以 arm64 构建 Debug 可执行文件，组装 `build/AppVolume.app` 并 ad-hoc 签名；`-c release` 切换配置。核实架构、部署目标和签名：

```bash
lipo -info build/AppVolume.app/Contents/MacOS/AppVolume
# Non-fat file: build/AppVolume.app/Contents/MacOS/AppVolume is architecture: arm64
vtool -show-build build/AppVolume.app/Contents/MacOS/AppVolume | grep -E 'platform|minos|sdk'
#  platform MACOS
#     minos 14.2
#       sdk 15.5
codesign --verify --deep --strict build/AppVolume.app
```

## 测试

每个测试文件定义同名 `@Suite struct`，用 `--filter AppVolumeTests.<Suite名>` 运行单组：

```bash
swift test list
swift test
swift test --filter AppVolumeTests.GainProcessorTests
```

通过须同时满足：退出码为 0，输出包含预期的 suite 和测试名称，实际执行数量与该组定义数量一致且大于 0。`No matching test cases were run` 或 `0 tests passed` 均视为验证失败。新增测试后先用 `swift test list` 核对发现结果。

增益状态的并发测试额外用 Thread Sanitizer 复核，输出中不得出现 `WARNING: ThreadSanitizer`：

```bash
swift test --sanitize thread --filter AppVolumeTests.GainStateTests
```

## 启动

先执行构建脚本，再打开稳定路径上的应用包：

```bash
scripts/build-app.sh
open build/AppVolume.app
```

## 原型运行准备

原型按 PID 指定目标进程，该进程必须是正在使用 Core Audio 的客户端；Core Audio 对没有音频对象的进程返回 `kAudioObjectUnknown` 而不报错，原型将其报告为“进程没有音频对象”。

生成一段 60 秒 440 Hz 的测试音并后台播放，用 `pgrep` 取得 PID：

```bash
python3 - <<'EOF'
import math, struct, wave
with wave.open("/tmp/av-tone.wav", "w") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000)
    w.writeframes(b"".join(struct.pack("<h", int(8000 * math.sin(2 * math.pi * 440 * i / 48000))) for i in range(48000 * 60)))
EOF
afplay /tmp/av-tone.wav &
pgrep -x afplay
```

脚本化验证入口：`open build/AppVolume.app --args --pid <PID> --gain <0–1> --stop-after <秒>`，启动即开始、到期自动停止。适配器通过统一日志记录格式、资源和失败阶段，查看方式见下方“系统音频授权”。

## 系统音频授权

以下为 2026-12-01 在 macOS 15.8 上使用 ad-hoc 签名应用包实测的行为。

- 权限闸门位于注册 I/O 回调（`AudioDeviceCreateIOProcID`）：创建 tap 和聚合设备不需要授权；注册回调时系统弹出“屏幕与系统音频录制”授权请求，调用线程阻塞到用户作出选择。
- 选择“允许”后授权记录在 TCC（服务 `kTCCServiceAudioCapture`，bundle `com.korwdrah.AppVolume`），管线随即启动。
- 选择“拒绝”后 Core Audio **不返回错误**，回调可照常注册、设备可照常启动，tap 只给出静音，原应用声音不受影响。应用在启动前和启动完成后检查授权状态，已拒绝时阻止创建资源，首次弹窗中拒绝时回滚已创建资源，并提供“打开系统设置…”入口。启动后检查的新增逻辑已通过回归测试，真实弹窗流程待复验。
- 重新授权：在 系统设置 › 隐私与安全性 › 屏幕与系统音频录制 中打开 AppVolume 后重新开始；或执行 `tccutil reset AudioCapture com.korwdrah.AppVolume` 后重新启动应用并允许。
- 每次重新构建后的 ad-hoc 签名都会被视为新应用，已有授权不再生效，系统重新弹窗。本地自签证书能否保留授权**尚未验证**。

查看授权与管线日志（`notice` 级默认落盘）：

```bash
/usr/bin/log show --last 10m --predicate 'subsystem == "com.korwdrah.AppVolume"'
sqlite3 -readonly ~/Library/Application\ Support/com.apple.TCC/TCC.db \
  "select service, auth_value, datetime(last_modified,'unixepoch','localtime') from access where client='com.korwdrah.AppVolume'"
```

`auth_value` 为 0 表示拒绝，2 表示允许。注意 zsh 的 `log` 是内建命令，需写全路径 `/usr/bin/log`。
