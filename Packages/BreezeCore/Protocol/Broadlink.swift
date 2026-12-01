import Foundation

public enum Broadlink {
    /// 认证前的 AES-128 key。认证响应也用这把 key 解密。
    public static let initKey = Data(hex: "097628343fe99e23765c1513accf8b02")!
    /// 会话期间固定，不随报文推进。
    public static let iv = Data(hex: "562e17996d093d28ddb3ba695a2e6f58")!

    /// 认证。
    public static let commandAuth: UInt8 = 0x65
    /// 室温、状态、控制共用。
    public static let commandAC: UInt8 = 0x6A

    public static let deviceType: UInt16 = 0x4E2A
    public static let defaultPort: UInt16 = 80

    /// `get_ac_info`。必须整包发送，不要按控制帧的长度规则重写。
    public static let getACInfo = Data(hex: "0C00BB0006800000020021011B7E0000")!
    /// `get_ac_states`。
    public static let getACStates = Data(hex: "0C00BB0006800000020011012B7E0000")!
}
