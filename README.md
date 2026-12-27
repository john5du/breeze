# Breeze

局域网直连的原生 iOS 空调应用。手机和 Broadlink 空调在同一局域网内，用 UDP 直接控制，不经过云，也不经过 MQTT。

典型设备类型是 `0x4E2A`。协议字节以 [docs/PROTOCOL.md](docs/PROTOCOL.md) 为准，产品行为以 [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) 为准。

## 界面预览

| 设备列表 | 空调控制 | 延时关机 |
| :---: | :---: | :---: |
| ![查看多台空调的运行状态、室温和设定温度](docs/screenshots/devices.png) | ![调节客厅空调的温度、模式和风速](docs/screenshots/control.png) | ![用转盘设置 1 小时 30 分钟后关机](docs/screenshots/off-timer.png) |

<details>
<summary>查看 iPad 横屏下的深色模式</summary>

![iPad 双栏控制面板，左侧调温和风速，右侧设置扫风和其他功能](docs/screenshots/ipad-dark.png)

</details>

截图来自 iPhone 和 iPad 模拟器，设备状态使用示例数据。

## 能做什么

- 手动添加设备：名称、IP、MAC、UDP 端口（默认 80）。MAC 按设备标签上的顺序填写，不要反转。
- 控制开关、温度（0.5°C，16–32°C）、模式、风速、扫风和屏显等状态。
- 用 Siri 或「快捷指令」开关空调、调温、切换模式和风速、设置延时关机、控制睡眠/静音/强力，以及查询状态和室温。
- 用协议调试面板做认证、读状态和开关机。

第一版不做设备发现，也不做云端账号。

## Siri 与快捷指令

先在 iPhone 上打开 Breeze，添加设备，允许访问「本地网络」并确认能读到状态。建议给每台空调取不同的名称，例如「卧室空调」。手机仍需能通过局域网访问空调；Siri 的语音处理可能需要互联网。

在「快捷指令」里搜索 Breeze 可以看到 10 个动作。使用简体中文 Siri 时，可尝试：

| 口令 | 行为 |
| --- | --- |
| 用 Breeze 打开卧室空调 | 开机；把「打开」换成「关闭」即可关机 |
| 用 Breeze 把空调调到 26.5 度 | 只改设定温度，不自动开机 |
| 用 Breeze 调节卧室空调温度 | Siri 追问目标温度 |
| 用 Breeze 把空调切换到制冷模式 | 可选制冷、制热、除湿、送风、自动 |
| 用 Breeze 把空调风速调到低风 | 可选自动、低风、中风、高风；会退出静音和强力 |
| 用 Breeze 让空调 1 小时 30 分钟后关机 | 在空调上设置延时关机；可选 30 分钟至 23 小时 30 分钟，每半小时一档 |
| 用 Breeze 设置卧室空调的延时关机 | Siri 追问时长 |
| 用 Breeze 取消卧室空调的延时关机 | 只取消定时，不关机 |
| 用 Breeze 让空调开启睡眠模式 | 同一动作还能说「关闭睡眠模式」「开启静音」「关闭静音」「开启强力模式」「关闭强力模式」 |
| 用 Breeze 查询卧室空调状态 | 返回开关状态；开机时还包括模式和设定温度 |
| 用 Breeze 查询室温 | 返回空调测得的摄氏度数，可作为后续动作的输入 |

设置或取消延时关机时，空调必须已经开机。Breeze 会读回定时状态，确认后才报告成功。播报的时长是设定值，不是剩余时间。静音与强力互斥，开启或关闭其中一项都会清除另一项和常规风速。

省略设备名时，只有一台有效设备就直接使用，有多台时需要选择。内置口令一次只能带一个动态参数。如果先说「用 Breeze 设置卧室空调的模式」，Siri 会追问模式。

也可以新建个人快捷指令，例如「卧室睡前空调」：依次添加「打开空调」「设置空调温度」「设置空调睡眠、静音或强力」「设置空调延时关机」，都选卧室空调，分别填好 26 度、开启睡眠模式和 2 小时。最后设置定时，之后直接说这个快捷指令的名字即可。

### 让快捷指令朗读操作结果

每个控制动作都会读回空调状态。确认设置生效后，Breeze 把同一句话作为 Siri 回应和快捷指令的文本输出。例如「已为你打开卧室空调，制冷模式，设定温度为 26 摄氏度。」模式和温度来自设备，不是固定文案。读回不符、设备无响应或网络超时会报错，不会输出成功文案。

如果希望自己的「打开空调」快捷指令明确朗读结果：

1. 保留 Breeze 的「打开空调」动作，设备选「卧室空调」。
2. 在下方添加系统的「朗读文本」动作，把文本设为上一步「打开空调」的输出变量，不要手填成功文案。

无需再添加「查询空调状态」。Siri 是否自动出声取决于系统设置和调用方式；如果已经听到 Siri 的回应，就不必再加「朗读文本」，以免重复。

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

这一步只验证协议栈，不代表模拟器或真机已经联通。在 Xcode 的 `Breeze` scheme 下选择 iOS 模拟器并按 `⌘U`，可运行设备选择、快捷指令参数、定时失败反馈、写入和轮询协调的 App 测试。Siri 语音识别、锁屏及局域网控制需在真机上验证。

## 目录

| 路径 | 内容 |
| --- | --- |
| `Packages/BreezeCore` | 加密、组帧、UDP 会话 |
| `BreezeApp` | SwiftUI 界面和 App Intents。组帧只调用 `BreezeCore` |
| `BreezeAppTests` | 模拟器上的 App 测试 |
| `docs/PROTOCOL.md` | 帧格式、校验和、测试向量 |
| `docs/REQUIREMENTS.md` | 产品需求 |
| `project.yml` | XcodeGen 工程描述 |
