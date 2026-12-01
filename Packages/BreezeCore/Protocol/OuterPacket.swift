import Foundation

public struct OuterResponse: Sendable, Equatable {
    /// 外层 `0x22–0x23`，uint16 小端。0 才解密。
    public var errorCode: UInt16
    /// 外层 `0x38` 起。长度与明文相同。
    public var ciphertext: Data

    public init(errorCode: UInt16, ciphertext: Data) {
        self.errorCode = errorCode
        self.ciphertext = ciphertext
    }
}

public enum OuterPacket {
    public static let headerLength = 0x38

    /// 魔数 `0x00–0x07`。
    public static let magic = Data(hex: "5AA5AA555AA5AA55")!

    /// 组一帧。调用方负责在发送前增加 `packetCount`。
    /// 顺序：明文校验和写入 `0x34` → 加密追加到 `0x38` → 此时 `0x20–0x21` 仍为 0，再算整包校验和。
    public static func build(
        command: UInt8,
        plaintext: Data,
        packetCount: UInt16,
        mac: Data,
        deviceID: Data,
        key: Data,
        iv: Data
    ) throws -> Data {
        guard mac.count == 6 else { throw BreezeError.invalidMAC }
        guard deviceID.count == 4 else { throw BreezeError.invalidDeviceID }

        var packet = Data(count: headerLength)
        packet.replaceSubrange(0x00..<0x08, with: magic)
        // `0x08–0x23` 保持 0。其中 `0x20–0x21` 是整包校验和，`0x22–0x23` 是错误码。
        packet[0x24] = 0x2A // 设备类型低字节，小端 0x4E2A
        packet[0x25] = 0x4E // 设备类型高字节
        packet[0x26] = command
        // `0x27` 保持 0
        packet[0x28] = UInt8(truncatingIfNeeded: packetCount) // packet count 低字节
        packet[0x29] = UInt8(truncatingIfNeeded: packetCount >> 8) // packet count 高字节
        packet.replaceSubrange(0x2A..<0x30, with: mac) // MAC，线上顺序
        packet.replaceSubrange(0x30..<0x34, with: deviceID) // 设备 ID。认证前为 0

        let payloadSum = OuterChecksum.sum(plaintext)
        packet[0x34] = UInt8(truncatingIfNeeded: payloadSum) // 明文载荷校验和低字节
        packet[0x35] = UInt8(truncatingIfNeeded: payloadSum >> 8)
        // `0x36–0x37` 保持 0

        let ciphertext = try AES128CBC.encrypt(plaintext, key: key, iv: iv)
        packet.append(ciphertext)

        let packetSum = OuterChecksum.sum(packet)
        packet[0x20] = UInt8(truncatingIfNeeded: packetSum) // 整包校验和低字节
        packet[0x21] = UInt8(truncatingIfNeeded: packetSum >> 8)
        return packet
    }

    public static func parse(_ datagram: Data) throws -> OuterResponse {
        guard datagram.count >= headerLength else { throw BreezeError.packetTooShort }
        let errorCode = UInt16(datagram[0x22]) | (UInt16(datagram[0x23]) << 8)
        let ciphertext = datagram.count == headerLength
            ? Data()
            : datagram.subdata(in: headerLength..<datagram.count)
        return OuterResponse(errorCode: errorCode, ciphertext: ciphertext)
    }

    /// 复核整包校验和。先把 `0x20–0x21` 清零再求和。参考实现收包时不检查，调试可以用。
    public static func checksumValid(_ datagram: Data) -> Bool {
        guard datagram.count >= headerLength else { return false }
        var cleared = datagram
        cleared[0x20] = 0
        cleared[0x21] = 0
        let actual = OuterChecksum.sum(cleared)
        let stored = UInt16(datagram[0x20]) | (UInt16(datagram[0x21]) << 8)
        return actual == stored
    }
}
