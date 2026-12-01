import Foundation

public enum AmbientTemperature: Sendable, Equatable {
    /// 丢掉 2 字节头之后剩余长度小于 40。
    case invalid
    /// 内层偏移 15 的低 5 位是 0，不更新已保存室温。
    case unchanged
    case value(UInt8)
}

public enum ACInfo {
    /// 室温在丢掉前 2 字节之后的内层偏移 15，低 5 位。无比例、无偏移。
    /// 参考实现还会打印内层偏移 31，那个值不写入状态。
    public static func ambient(in decrypted: Data) -> AmbientTemperature {
        guard decrypted.count >= 2 else { return .invalid }
        let innerCount = decrypted.count - 2
        guard innerCount >= 40 else { return .invalid }
        let raw = decrypted[2 + 15] & 0x1F // 内层偏移 15，低 5 位
        if raw == 0 { return .unchanged }
        return .value(raw)
    }
}
