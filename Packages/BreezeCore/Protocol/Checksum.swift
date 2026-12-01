import Foundation

/// 外层校验：初始值 `0xBEAF`，逐字节相加，保留 16 位。线上小端。
public enum OuterChecksum {
    public static func sum(_ data: Data) -> UInt16 {
        var sum = 0xBEAF
        for byte in data {
            sum = (sum + Int(byte)) & 0xFFFF
        }
        return UInt16(sum)
    }
}

/// 内层校验。源码函数名 `checksum_func`，注释写 CRC，实际是 Internet checksum。
/// 大端 16 位字、只折叠一次、按位取反。线上高字节在前。
public enum InternetChecksum {
    public static func compute(_ data: Data) -> UInt16 {
        var bytes = [UInt8](data)
        // 奇数长度补一个 0x00，不改调用方的 payload。
        if bytes.count % 2 == 1 {
            bytes.append(0x00)
        }
        var sum = 0
        var index = 0
        while index < bytes.count {
            let word = (Int(bytes[index]) << 8) | Int(bytes[index + 1])
            sum += word
            index += 2
        }
        // 只折叠一次。不要写成 while，否则与参考报文不一致。
        sum = (sum >> 16) + (sum & 0xFFFF)
        return UInt16(truncatingIfNeeded: ~sum)
    }
}
