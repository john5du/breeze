import BreezeCore
import Foundation

extension ACMode {
    static let allChoices: [ACMode] = [.cooling, .heating, .dry, .fan, .auto]

    var displayName: String {
        switch self {
        case .auto: "自动"
        case .cooling: "制冷"
        case .dry: "除湿"
        case .heating: "制热"
        case .fan: "送风"
        }
    }

    var symbolName: String {
        switch self {
        case .auto: "a.circle"
        case .cooling: "snowflake"
        case .dry: "drop"
        case .heating: "sun.max"
        case .fan: "fan"
        }
    }
}

extension FanSpeed {
    /// 常规风速档位（`none` 由强力/静音联动自动置位，不作为单独档位按钮）。
    static let selectableChoices: [FanSpeed] = [.auto, .low, .medium, .high]

    var displayName: String {
        switch self {
        case .none: "无"
        case .high: "高风"
        case .medium: "中风"
        case .low: "低风"
        case .auto: "自动"
        }
    }
}

extension VerticalFixation {
    static let allChoices: [VerticalFixation] = [
        .swing, .auto, .top, .middle1, .middle2, .middle3, .bottom,
    ]

    var displayName: String {
        switch self {
        case .top: "最高"
        case .middle1: "偏上"
        case .middle2: "居中"
        case .middle3: "偏下"
        case .bottom: "最低"
        case .swing: "扫风"
        case .auto: "自动"
        }
    }
}

extension HorizontalFixation {
    static let allChoices: [HorizontalFixation] = [
        .leftRightFlap, .leftFlap, .leftFix, .rightFlap, .rightFix, .leftRightFix,
    ]

    var displayName: String {
        switch self {
        case .leftRightFlap: "左右扫风"
        case .leftFlap: "关闭 / 左侧摆风"
        case .leftFix: "固定左侧"
        case .rightFlap: "右侧摆风"
        case .rightFix: "固定右侧"
        case .leftRightFix: "固定左右"
        }
    }
}

enum BreezeErrorFormatter {
    static func describe(_ error: Error) -> String {
        guard let breezeError = error as? BreezeError else {
            return error.localizedDescription
        }
        switch breezeError {
        case .invalidKeySize:
            return "会话密钥长度无效"
        case .invalidIVSize:
            return "加密向量长度无效"
        case .invalidCiphertextLength:
            return "密文长度不是 16 字节倍数"
        case .cryptoFailed(let status):
            return "AES 加解密失败（CCCrypt 状态码 \(status)）"
        case .invalidMAC:
            return "MAC 地址格式无效，请输入 12 位十六进制字符"
        case .invalidDeviceID:
            return "设备 ID 长度无效"
        case .packetTooShort:
            return "响应报文长度不足"
        case .deviceError(let code):
            return String(format: "设备返回错误码 0x%04X", code)
        case .authenticationFailed:
            return "设备认证失败（0x65）"
        case .invalidStatusPacket:
            return "状态报文校验或格式无效"
        case .invalidInfoPacket:
            return "室温报文格式无效"
        case .invalidOffTimerDelay:
            return "请选择半小时一档的关机时长"
        case .offTimerRequiresPower:
            return "请在空调开机时设置或取消延时关机"
        case .offTimerNotConfirmed:
            return "空调未确认这次延时关机操作"
        case .timeout:
            return "UDP 请求超时，请确认设备在同一局域网且 IP/MAC 正确"
        case .emptyResponse:
            return "设备返回空响应"
        }
    }
}

extension Data {
    var spacedHexString: String {
        map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
