import BreezeCore
import Foundation

/// 同一台设备（host、端口、MAC）进程内只保留一个 actor。
/// 控制页和调试页如果各建一个会话，后一次 `0x65` 会把前一次的 key 踢掉。
@MainActor
final class ACSessionCenter {
    static let shared = ACSessionCenter()

    private var sessions: [String: BroadlinkACSession] = [:]

    func session(name: String, host: String, mac: Data, port: UInt16) throws -> BroadlinkACSession {
        let key = Self.cacheKey(host: host, port: port, mac: mac)
        if let existing = sessions[key] {
            return existing
        }
        let created = try BroadlinkACSession(
            name: name,
            host: host.trimmingCharacters(in: .whitespacesAndNewlines),
            mac: mac,
            port: port
        )
        sessions[key] = created
        return created
    }

    private static func cacheKey(host: String, port: UInt16, mac: Data) -> String {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let macHex = mac.map { String(format: "%02x", $0) }.joined()
        return "\(host)|\(port)|\(macHex)"
    }
}
