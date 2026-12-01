import BreezeCore
import Foundation

struct ACDeviceConfig: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var name: String
    var host: String
    var macString: String
    var port: UInt16

    init(
        id: UUID = UUID(),
        name: String,
        host: String,
        macString: String,
        port: UInt16 = Broadlink.defaultPort
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.macString = Self.normalizeMAC(macString)
        self.port = port
    }

    var macData: Data? {
        try? MACAddress.parse(macString)
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && macData != nil
            && port > 0
    }

    /// 格式化为标准冒号分隔大写 MAC（保留线上字节序，不做反转）。
    static func normalizeMAC(_ raw: String) -> String {
        let hex = raw.filter(\.isHexDigit).uppercased()
        guard hex.count == 12 else {
            return raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var pairs: [String] = []
        pairs.reserveCapacity(6)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            pairs.append(String(hex[index..<next]))
            index = next
        }
        return pairs.joined(separator: ":")
    }
}
