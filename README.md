# Breeze

局域网直连的原生 iOS 空调应用。手机和 Broadlink 空调在同一局域网内，用 UDP 直接控制，不经过云，也不经过 MQTT。

典型设备类型是 `0x4E2A`。协议字节以 [docs/PROTOCOL.md](docs/PROTOCOL.md) 为准，产品行为以 [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) 为准。

## 能做什么

- 手动添加设备：名称、IP、MAC、UDP 端口（默认 80）。MAC 按设备标签上的顺序填写，不要反转。
- 控制开关、温度（0.5°C，16–32°C）、模式、风速、扫风和屏显等状态。
- 用 Siri 或「快捷指令」开关空调、设置温度、查询状态和室温。
- 用协议调试面板做认证、读状态和开关机。

第一版不做设备发现，也不做云端账号。

## Siri 与快捷指令

先在 iPhone 上打开 Breeze，添加设备，允许访问「本地网络」并确认能读到状态。建议给每台空调取不同的名称，例如「卧室空调」。手机仍需能通过局域网访问空调；Siri 的语音处理可能需要互联网。

在「快捷指令」里搜索 Breeze 可以看到五个动作。使用简体中文 Siri 时，可尝试：

| 口令 | 行为 |
| --- | --- |
| 用 Breeze 打开卧室空调 | 开机；把「打开」换成「关闭」即可关机 |
| 用 Breeze 把空调调到 26.5 度 | 只改设定温度，不自动开机 |
| 用 Breeze 调节卧室空调温度 | Siri 追问目标温度 |
| 用 Breeze 查询卧室空调状态 | 返回开关状态；开机时还包括模式和设定温度 |
| 用 Breeze 查询室温 | 返回空调测得的摄氏度数，可作为后续动作的输入 |

省略设备名时，只有一台有效设备就直接使用，有多台时需要选择。内置口令一次只能带一个动态参数。想用一句「卧室二十六度」完成开机并调温，可以新建个人快捷指令，依次添加 Breeze 的「打开空调」和「设置空调温度」，为两个动作选好同一台设备并填入 26 度，然后以这句话命名。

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

这一步只验证协议栈，不代表模拟器或真机已经联通。在 Xcode 的 `Breeze` scheme 下选择 iOS 模拟器并按 `⌘U`，可运行设备选择、温度档位、写入和轮询协调的 App 测试。Siri 语音识别、锁屏及局域网控制需在真机上验证。

## 目录

| 路径 | 内容 |
| --- | --- |
| `Packages/BreezeCore` | 加密、组帧、UDP 会话 |
| `BreezeApp` | SwiftUI 界面和 App Intents。组帧只调用 `BreezeCore` |
| `BreezeAppTests` | 模拟器上的 App 测试 |
| `docs/PROTOCOL.md` | 帧格式、校验和、测试向量 |
| `docs/REQUIREMENTS.md` | 产品需求 |
| `project.yml` | XcodeGen 工程描述 |
