import Foundation

public enum MACAddress {
    /// 配置文件里的 MAC 已是线上顺序，不要反转。
    /// 发现报文 `0x3A–0x3F` 才需要先反转，反转后与这里的顺序一致。
    public static func parse(_ text: String) throws -> Data {
        let hex = text.filter(\.isHexDigit)
        guard hex.count == 12, let data = Data(hex: hex), data.count == 6 else {
            throw BreezeError.invalidMAC
        }
        return data
    }
}
