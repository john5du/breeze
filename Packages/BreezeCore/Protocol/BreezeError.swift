import Foundation

public enum BreezeError: Error, Equatable, Sendable {
    case invalidKeySize
    case invalidIVSize
    case invalidCiphertextLength
    /// `CCCrypt` status. `options = 0`，失败时不重试填充。
    case cryptoFailed(Int32)
    case invalidMAC
    case invalidDeviceID
    case packetTooShort
    /// 外层 `0x22–0x23`，uint16 小端。非 0 即该次失败。
    case deviceError(UInt16)
    case authenticationFailed
    case invalidStatusPacket
    case invalidInfoPacket
    case timeout
    case emptyResponse
}
