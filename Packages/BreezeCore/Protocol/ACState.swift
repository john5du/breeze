import Foundation

public enum ACMode: UInt8, Sendable, Equatable {
    case auto = 0
    case cooling = 1
    case dry = 2
    case heating = 4
    case fan = 6
}

public enum FanSpeed: UInt8, Sendable, Equatable {
    case none = 0
    case high = 1
    case medium = 2
    case low = 3
    /// `0b101`，不是 4。
    case auto = 5
}

public enum VerticalFixation: UInt8, Sendable, Equatable {
    case top = 1
    case middle1 = 2
    case middle2 = 3
    case middle3 = 4
    case bottom = 5
    case swing = 6
    case auto = 7
}

public enum HorizontalFixation: UInt8, Sendable, Equatable {
    /// 参考源码里的 `ON` 也是 0。
    case leftRightFlap = 0
    /// 参考源码里的 `OFF` 也是 1。
    case leftFlap = 1
    case leftFix = 2
    case rightFlap = 5
    case rightFix = 6
    case leftRightFix = 7
}

public struct ACOffTimer: Sendable, Equatable {
    public static let supportedDelays = Array(stride(from: 30, through: 23 * 60 + 30, by: 30))

    let hours: UInt8
    let minutes: UInt8
    public internal(set) var isEnabled: Bool

    public var durationMinutes: Int { Int(hours) * 60 + Int(minutes) }

    init(hours: UInt8 = 0, minutes: UInt8 = 0, isEnabled: Bool = false) {
        self.hours = hours
        self.minutes = minutes
        self.isEnabled = isEnabled
    }

    init(delayMinutes: Int) throws {
        guard Self.supportedDelays.contains(delayMinutes) else {
            throw BreezeError.invalidOffTimerDelay
        }
        self.init(hours: UInt8(delayMinutes / 60), minutes: UInt8(delayMinutes % 60), isEnabled: true)
    }
}

/// 23 字节状态块。未命名的 3 位值用 `UInt8` 原样保留，避免读改写时丢掉设备当前值。
public struct ACState: Sendable, Equatable {
    public static let temperatureMin = 16.0
    public static let temperatureMax = 32.0

    public var temperature: Double
    /// 内层 byte 10，bit2–bit0。
    public var vertical: UInt8
    /// 内层 byte 11，bit7–bit5。不要读 byte 10。
    public var horizontal: UInt8
    /// 内层 byte 13，bit7–bit5。
    public var fanSpeed: UInt8
    /// 内层 byte 15，bit7–bit5。
    public var mode: UInt8
    /// 内层 byte 18，bit5。
    public var power: Bool
    public internal(set) var offTimer = ACOffTimer()
    /// 内层 byte 15，bit2。
    public var sleep: Bool
    /// 内层 byte 20，bit4。
    public var display: Bool
    /// 内层 byte 18，bit1。
    public var health: Bool
    /// 内层 byte 18，bit2。
    public var clean: Bool
    /// 内层 byte 14，bit6。
    public var turbo: Bool
    /// 内层 byte 14，bit7。
    public var mute: Bool
    /// 内层 byte 20，bit3。
    public var mildew: Bool
    /// 内层 byte 15，bit3。只解码；编码保持 0。
    public var ifeel: Bool

    public init(
        temperature: Double,
        vertical: UInt8,
        horizontal: UInt8,
        fanSpeed: UInt8,
        mode: UInt8,
        power: Bool,
        sleep: Bool,
        display: Bool,
        health: Bool,
        clean: Bool,
        turbo: Bool,
        mute: Bool,
        mildew: Bool,
        ifeel: Bool
    ) {
        self.temperature = temperature
        self.vertical = vertical
        self.horizontal = horizontal
        self.fanSpeed = fanSpeed
        self.mode = mode
        self.power = power
        self.sleep = sleep
        self.display = display
        self.health = health
        self.clean = clean
        self.turbo = turbo
        self.mute = mute
        self.mildew = mildew
        self.ifeel = ifeel
    }

    /// `inner` 是丢掉前 2 字节之后的载荷。
    public init(inner: Data) throws {
        guard inner.count > 20 else { throw BreezeError.invalidStatusPacket }
        let byte10 = inner[10]
        let byte12 = inner[12]
        let byte14 = inner[14]
        let byte15 = inner[15]
        let byte18 = inner[18]
        let byte20 = inner[20]
        let half = (byte12 >> 7) & 0x01 // 半度
        temperature = 8 + Double(byte10 >> 3) + 0.5 * Double(half)
        vertical = byte10 & 0x07 // 垂直扫风 bit2–0
        horizontal = (inner[11] >> 5) & 0x07 // 水平扫风 bit7–5
        fanSpeed = (inner[13] >> 5) & 0x07 // 风速 bit7–5
        turbo = (byte14 >> 6) & 0x01 == 1 // turbo bit6
        mute = (byte14 >> 7) & 0x01 == 1 // mute bit7
        mode = (byte15 >> 5) & 0x0F // mode bit7–5
        sleep = (byte15 >> 2) & 0x01 == 1 // sleep bit2
        ifeel = (byte15 >> 3) & 0x01 == 1 // ifeel bit3，仅解码
        power = (byte18 >> 5) & 0x01 == 1 // power bit5
        offTimer = ACOffTimer(
            hours: inner[13] & 0x1F, // 定时小时 bit4–0
            minutes: byte14 & 0x1F, // 定时分钟 bit4–0
            isEnabled: byte18 & 0x40 != 0 // 定时启用 bit6
        )
        clean = (byte18 >> 2) & 0x01 == 1 // clean bit2
        health = (byte18 >> 1) & 0x01 == 1 // health bit1
        display = (byte20 >> 4) & 0x01 == 1 // display bit4
        mildew = (byte20 >> 3) & 0x01 == 1 // mildew bit3
    }

    /// 读状态响应。解密后、丢字节前：绝对偏移 0 必须是 `0x19`，绝对偏移 4 必须是 `0x07`。
    public static func decodeStatusResponse(_ decrypted: Data) throws -> ACState {
        guard decrypted.count > 20 else { throw BreezeError.invalidStatusPacket }
        guard decrypted[0] == 0x19 else { throw BreezeError.invalidStatusPacket }
        guard decrypted[4] == 0x07 else { throw BreezeError.invalidStatusPacket }
        return try ACState(inner: decrypted.subdata(in: 2..<decrypted.count))
    }

    /// 控制响应只要求绝对偏移 4 为 `0x07`，不检查长度字节 `0x19`。
    public static func validateControlResponse(_ decrypted: Data) throws {
        guard decrypted.count > 4, decrypted[4] == 0x07 else {
            throw BreezeError.invalidStatusPacket
        }
    }

    /// 按参考 `set_ac_status` 夹紧并量化。非有限值没有协议定义，收成 16.0，避免发出越界位。
    public mutating func quantizeTemperature() {
        temperature = TemperatureCodec.quantize(temperature).stored
    }

    /// 23 字节状态块。`ifeel` 不写。
    public func stateBlock() -> Data {
        let quantized = TemperatureCodec.quantize(temperature)
        var bytes = [UInt8](repeating: 0, count: 23)
        bytes[0] = 0xBB
        bytes[1] = 0x00
        bytes[2] = 0x06 // 发送。应答里对应绝对偏移 4 的 0x07
        bytes[3] = 0x80
        bytes[4] = 0x00
        bytes[5] = 0x00
        bytes[6] = 0x0F // set status
        bytes[7] = 0x00
        bytes[8] = 0x01
        bytes[9] = 0x01
        let code = UInt8(quantized.code)
        bytes[10] = (code << 3) | (vertical & 0x07) // 温度 bit7–3，垂直扫风 bit2–0
        bytes[11] = (horizontal & 0x07) << 5 // 水平扫风 bit7–5
        bytes[12] = 0x0F | (quantized.half ? 0x80 : 0) // 半度 bit7，低 4 位常量 0x0F
        bytes[13] = ((fanSpeed & 0x07) << 5) | (offTimer.hours & 0x1F) // 风速 bit7–5，定时小时 bit4–0
        bytes[14] = offTimer.minutes & 0x1F // 定时分钟 bit4–0
        if mute { bytes[14] |= 0x80 } // mute bit7
        if turbo { bytes[14] |= 0x40 } // turbo bit6
        bytes[15] = (mode & 0x07) << 5 // mode bit7–5
        if sleep { bytes[15] |= 0x04 } // sleep bit2。ifeel bit3 保持 0
        if power { bytes[18] |= 0x20 } // power bit5
        if offTimer.isEnabled { bytes[18] |= 0x40 } // 定时启用 bit6
        if clean { bytes[18] |= 0x04 } // clean bit2
        if health { bytes[18] |= 0x02 } // health bit1
        if display { bytes[20] |= 0x10 } // display bit4
        if mildew { bytes[20] |= 0x08 } // mildew bit3
        // byte 16、17、19、21、22 保持 0。byte 22 参与校验，不被校验和覆盖。
        return Data(bytes)
    }

    /// 32 字节控制明文。长度字节 `0x19` 在校验之前写入；校验和在偏移 25、26。
    public func controlPlaintext() -> Data {
        let block = stateBlock()
        var frame = Data(count: 32)
        frame[0] = 0x19 // 23 + 2
        frame[1] = 0x00
        frame.replaceSubrange(2..<25, with: block)
        let checksum = InternetChecksum.compute(block)
        frame[25] = UInt8(checksum >> 8) // 内层校验和高字节
        frame[26] = UInt8(truncatingIfNeeded: checksum) // 内层校验和低字节
        // `27–31` 保持 0，进入密文。
        return frame
    }
}

enum TemperatureCodec {
    struct Quantized {
        var code: Int
        var half: Bool
        var stored: Double
    }

    /// 低于 16 或高于 32：夹紧，半度位清 0。
    /// 区间内整数：`int(temp - 8)`，半度 0。
    /// 区间内非整数：向 0 截断 `int(temp - 8)`，半度 1。24.2 与 24.5 同一档。
    static func quantize(_ temp: Double) -> Quantized {
        guard temp.isFinite else {
            return Quantized(code: 8, half: false, stored: 16)
        }
        if temp < ACState.temperatureMin {
            return Quantized(code: 8, half: false, stored: 16)
        }
        if temp > ACState.temperatureMax {
            return Quantized(code: 24, half: false, stored: 32)
        }
        if temp == Double(Int(temp)) {
            return Quantized(code: Int(temp - 8), half: false, stored: temp)
        }
        let code = Int(temp - 8)
        return Quantized(code: code, half: true, stored: Double(code + 8) + 0.5)
    }
}
