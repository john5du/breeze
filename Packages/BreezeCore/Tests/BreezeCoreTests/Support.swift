import os
import XCTest
@testable import BreezeCore

func requireHex(_ hex: String, file: StaticString = #filePath, line: UInt = #line) -> Data {
    guard let data = Data(hex: hex) else {
        XCTFail("bad hex \(hex)", file: file, line: line)
        return Data()
    }
    return data
}

func XCTAssertHex(
    _ data: Data,
    _ hex: String,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    XCTAssertEqual(data, requireHex(hex), "got \(data.map { String(format: "%02x", $0) }.joined())", file: file, line: line)
}

func sampleState(
    temperature: Double = 24,
    vertical: UInt8 = VerticalFixation.auto.rawValue,
    horizontal: UInt8 = HorizontalFixation.leftRightFix.rawValue,
    fanSpeed: UInt8 = FanSpeed.auto.rawValue,
    mode: UInt8 = ACMode.cooling.rawValue,
    power: Bool = true,
    sleep: Bool = false,
    display: Bool = true,
    health: Bool = false,
    clean: Bool = false,
    turbo: Bool = false,
    mute: Bool = false,
    mildew: Bool = false,
    ifeel: Bool = false
) -> ACState {
    ACState(
        temperature: temperature,
        vertical: vertical,
        horizontal: horizontal,
        fanSpeed: fanSpeed,
        mode: mode,
        power: power,
        sleep: sleep,
        display: display,
        health: health,
        clean: clean,
        turbo: turbo,
        mute: mute,
        mildew: mildew,
        ifeel: ifeel
    )
}

func encryptedDatagram(plaintext: Data, key: Data, errorCode: UInt16 = 0) throws -> Data {
    var packet = Data(count: OuterPacket.headerLength)
    packet[0x22] = UInt8(truncatingIfNeeded: errorCode)
    packet[0x23] = UInt8(truncatingIfNeeded: errorCode >> 8)
    packet.append(try AES128CBC.encrypt(plaintext, key: key, iv: Broadlink.iv))
    return packet
}

final class ScriptedTransport: UDPTransport, @unchecked Sendable {
    private let packets = OSAllocatedUnfairLock(initialState: [Data]())
    let responder: @Sendable (Data) throws -> Data

    init(responder: @escaping @Sendable (Data) throws -> Data = { _ in throw BreezeError.timeout }) {
        self.responder = responder
    }

    func send(_ datagram: Data, timeout: Duration) async throws -> Data {
        packets.withLock { $0.append(datagram) }
        return try responder(datagram)
    }

    var sent: [Data] {
        packets.withLock { $0 }
    }
}

func commandByte(_ packet: Data) -> UInt8 { packet[0x26] }

func countByte(_ packet: Data) -> UInt16 {
    UInt16(packet[0x28]) | (UInt16(packet[0x29]) << 8)
}

func idBytes(_ packet: Data) -> Data {
    packet.subdata(in: 0x30..<0x34)
}

func decryptPayload(_ packet: Data, key: Data) throws -> Data {
    try AES128CBC.decrypt(packet.subdata(in: OuterPacket.headerLength..<packet.count), key: key, iv: Broadlink.iv)
}
