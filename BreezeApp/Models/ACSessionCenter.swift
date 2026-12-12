import BreezeCore
import Foundation

/// 同一台设备（host、端口、MAC）进程内只保留一个 actor。
/// 控制页和调试页如果各建一个会话，后一次 `0x65` 会把前一次的 key 踢掉。
@MainActor
final class ACSessionCenter {
    static let shared = ACSessionCenter()

    private var coordinators: [String: ACWriteCoordinator] = [:]

    func coordinator(for device: ACDeviceConfig) throws -> ACWriteCoordinator {
        guard let mac = device.macData else { throw BreezeError.invalidMAC }
        return try coordinator(name: device.name, host: device.host, mac: mac, port: device.port)
    }

    func session(name: String, host: String, mac: Data, port: UInt16) throws -> BroadlinkACSession {
        try coordinator(name: name, host: host, mac: mac, port: port).session
    }

    private func coordinator(name: String, host: String, mac: Data, port: UInt16) throws -> ACWriteCoordinator {
        let key = Self.cacheKey(host: host, port: port, mac: mac)
        if let existing = coordinators[key] {
            return existing
        }
        let session = try BroadlinkACSession(
            name: name,
            host: host.trimmingCharacters(in: .whitespacesAndNewlines),
            mac: mac,
            port: port
        )
        let created = ACWriteCoordinator(session: session)
        coordinators[key] = created
        return created
    }

    private static func cacheKey(host: String, port: UInt16, mac: Data) -> String {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let macHex = mac.map { String(format: "%02x", $0) }.joined()
        return "\(host)|\(port)|\(macHex)"
    }
}
