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
    case invalidOffTimerDelay
    case offTimerRequiresPower(observedState: ACState)
    case offTimerNotConfirmed(observedState: ACState)
    case timeout
    case emptyResponse

    /// State read from the device even though it could not complete the requested operation.
    public var observedState: ACState? {
        switch self {
        case .offTimerRequiresPower(let state), .offTimerNotConfirmed(let state):
            return state
        default:
            return nil
        }
    }
}
