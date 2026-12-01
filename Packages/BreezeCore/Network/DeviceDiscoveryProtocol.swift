import Foundation

public struct DiscoveredDevice: Sendable, Equatable {
    public var host: String
    public var port: UInt16
    /// 已按发现字段 `0x3A–0x3F` 反转，与配置 MAC、外层帧线上顺序一致。
    public var mac: Data
    public var name: String
    public var deviceType: UInt16
    public var cloud: Bool

    public init(
        host: String,
        port: UInt16,
        mac: Data,
        name: String,
        deviceType: UInt16,
        cloud: Bool
    ) {
        self.host = host
        self.port = port
        self.mac = mac
        self.name = name
        self.deviceType = deviceType
        self.cloud = cloud
    }
}

/// MVP 只声明接口，不发 UDP 广播，也不申请 multicast entitlement。
/// 发现字节见 `PROTOCOL.md` 附录 A，不要在这里另写一套。
public protocol DeviceDiscoveryProtocol: Sendable {
    func discover(timeout: Duration) async throws -> [DiscoveredDevice]
}
