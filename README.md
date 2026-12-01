# Breeze

局域网直连的原生 iOS 空调应用。手机和 Broadlink 空调在同一局域网内，用 UDP 直接控制，不经过云，也不经过 MQTT。

典型设备类型是 `0x4E2A`。协议字节以 [docs/PROTOCOL.md](docs/PROTOCOL.md) 为准，产品行为以 [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) 为准。

## 能做什么

- 手动添加设备：名称、IP、MAC、UDP 端口（默认 80）。MAC 按设备标签上的顺序填写，不要反转。
- 控制开关、温度（0.5°C，16–32°C）、模式、风速、扫风和屏显等状态。
- 用协议调试面板做认证、读状态和开关机。

第一版不做设备发现，也不做云端账号。

## 环境

- Xcode，iOS 17+
- Swift 5.9+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## 运行

在仓库根目录生成工程，再用 Xcode 打开 scheme `Breeze`：

```bash
xcodegen generate --spec project.yml
open Breeze.xcodeproj
```

改 `project.yml` 或增删 `BreezeApp` 下的 Swift 文件后，重新执行上面的 `xcodegen` 命令。不要手改 `Breeze.xcodeproj/project.pbxproj`。

## 测试

协议栈在 `Packages/BreezeCore`，不依赖第三方库。

```bash
swift test --package-path Packages/BreezeCore
```

只跑一项：

```bash
swift test --package-path Packages/BreezeCore --filter TestName
```

这一步只验证协议栈，不代表模拟器或真机已经联通。

## 目录

| 路径 | 内容 |
| --- | --- |
| `Packages/BreezeCore` | 加密、组帧、UDP 会话 |
| `BreezeApp` | SwiftUI 界面。组帧只调用 `BreezeCore` |
| `docs/PROTOCOL.md` | 帧格式、校验和、测试向量 |
| `docs/REQUIREMENTS.md` | 产品需求 |
| `project.yml` | XcodeGen 工程描述 |
