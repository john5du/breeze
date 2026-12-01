import Foundation

public enum AuthPayload {
    public struct SessionMaterial: Sendable, Equatable {
        /// 认证明文 `0x00–0x03`，之后原样放进外层 `0x30–0x33`。
        public var deviceID: Data
        /// 认证明文 `0x04–0x13`。
        public var key: Data

        public init(deviceID: Data, key: Data) {
            self.deviceID = deviceID
            self.key = key
        }
    }

    /// 80 字节认证请求。未列出的字节是 0。
    public static func plaintext() -> Data {
        var payload = Data(count: 0x50)
        for offset in 0x04...0x12 {
            payload[offset] = 0x31 // ASCII '1'
        }
        payload[0x1E] = 0x01
        payload[0x2D] = 0x01
        // "Test  1"：Test 与 1 之间两个空格。
        let label = Array("Test  1".utf8)
        for (index, byte) in label.enumerated() {
            payload[0x30 + index] = byte
        }
        return payload
    }

    /// 空明文，或 key 切片长度不是 16，都算认证失败。
    public static func parse(_ decrypted: Data) throws -> SessionMaterial {
        guard !decrypted.isEmpty, decrypted.count >= 0x14 else {
            throw BreezeError.authenticationFailed
        }
        let deviceID = decrypted.subdata(in: 0x00..<0x04)
        let key = decrypted.subdata(in: 0x04..<0x14)
        guard key.count == 16 else { throw BreezeError.authenticationFailed }
        return SessionMaterial(deviceID: deviceID, key: key)
    }
}
