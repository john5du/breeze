import Foundation

/// 一台设备一条单播通道。超时必须抛 `BreezeError.timeout`，会话才会按次数重试。
public protocol UDPTransport: Sendable {
    func send(_ datagram: Data, timeout: Duration) async throws -> Data
}
