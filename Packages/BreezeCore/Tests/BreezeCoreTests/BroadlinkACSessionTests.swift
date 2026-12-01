import os
import XCTest
@testable import BreezeCore

final class BroadlinkACSessionTests: XCTestCase {
    private let sessionKey = requireHex("00112233445566778899AABBCCDDEEFF")
    private let deviceID = Data([0x11, 0x22, 0x33, 0x44])

    private func authPlaintext() -> Data {
        var body = Data(count: 80)
        body.replaceSubrange(0..<4, with: deviceID)
        body.replaceSubrange(4..<20, with: sessionKey)
        return body
    }

    private func authResponse() throws -> Data {
        try encryptedDatagram(plaintext: authPlaintext(), key: Broadlink.initKey)
    }

    private func statusResponse(_ state: ACState, ifeel: Bool = false) throws -> Data {
        var plain = state.controlPlaintext()
        plain[4] = 0x07 // 应答包类型
        if ifeel {
            plain[17] |= 0x08 // 内层 byte 15 bit3
        }
        return try encryptedDatagram(plaintext: plain, key: sessionKey)
    }

    private func controlAck() throws -> Data {
        var plain = Data(count: 16)
        plain[4] = 0x07
        return try encryptedDatagram(plaintext: plain, key: sessionKey)
    }

    private func deviceError() -> Data {
        var packet = Data(count: OuterPacket.headerLength)
        packet[0x22] = 0x01
        return packet
    }

    func testTimeoutRetriesThenAuthenticates() async throws {
        let script = CallScript()
        let transport = ScriptedTransport { packet in
            try script.respond(packet) {
                if script.calls <= BroadlinkACSession.timeoutRetries {
                    throw BreezeError.timeout
                }
                return try self.authResponse()
            }
        }
        let session = try BroadlinkACSession(
            name: "room",
            host: "10.0.0.8",
            mac: requireHex("b4430da741af"),
            transport: transport,
            packetCount: 100
        )
        try await session.authenticate()
        let sent = transport.sent
        XCTAssertEqual(sent.count, BroadlinkACSession.timeoutRetries + 1)
        XCTAssertEqual(sent.map(countByte), [101, 102, 103, 104])
        XCTAssertTrue(sent.allSatisfy { commandByte($0) == Broadlink.commandAuth })
        XCTAssertTrue(sent.allSatisfy { idBytes($0) == Data(count: 4) })
        let plain = try decryptPayload(sent[0], key: Broadlink.initKey)
        XCTAssertEqual(plain, AuthPayload.plaintext())
        let authed = await session.isAuthenticated
        XCTAssertTrue(authed)
    }

    func testExhaustedTimeoutDoesNotLoop() async throws {
        let transport = ScriptedTransport { _ in throw BreezeError.timeout }
        let session = try BroadlinkACSession(
            name: "room",
            host: "10.0.0.8",
            mac: requireHex("b4430da741af"),
            transport: transport,
            packetCount: 0
        )
        do {
            _ = try await session.refreshState()
            XCTFail("expected timeout")
        } catch let error as BreezeError {
            XCTAssertEqual(error, .timeout)
        }
        XCTAssertEqual(transport.sent.count, BroadlinkACSession.timeoutRetries + 1)
        let authed = await session.isAuthenticated
        XCTAssertFalse(authed)
    }

    func testDeviceErrorReauthenticatesOnce() async throws {
        let script = CallScript()
        let transport = ScriptedTransport { packet in
            try script.respond(packet) {
                switch script.calls {
                case 1, 3:
                    return try self.authResponse()
                case 2:
                    return self.deviceError()
                default:
                    return try self.statusResponse(sampleState())
                }
            }
        }
        let session = try BroadlinkACSession(
            name: "room",
            host: "10.0.0.8",
            mac: requireHex("b4430da741af"),
            transport: transport,
            packetCount: 0
        )
        let state = try await session.refreshState()
        XCTAssertEqual(state.temperature, 24)
        let sent = transport.sent
        XCTAssertEqual(sent.map(commandByte), [0x65, 0x6A, 0x65, 0x6A])
        XCTAssertEqual(sent.map(countByte), [1, 2, 3, 4])
        XCTAssertEqual(idBytes(sent[0]), Data(count: 4))
        XCTAssertEqual(idBytes(sent[1]), deviceID)
        XCTAssertEqual(idBytes(sent[2]), Data(count: 4), "重新认证必须回到初始 ID")
        XCTAssertEqual(idBytes(sent[3]), deviceID)
        XCTAssertEqual(try decryptPayload(sent[1], key: sessionKey), Broadlink.getACStates)
        XCTAssertEqual(try decryptPayload(sent[2], key: Broadlink.initKey), AuthPayload.plaintext())
    }

    func testSetTemperatureReadsFullStateThenChangesOneField() async throws {
        let current = sampleState(
            temperature: 24,
            vertical: VerticalFixation.top.rawValue,
            horizontal: HorizontalFixation.leftRightFix.rawValue,
            fanSpeed: FanSpeed.auto.rawValue,
            mode: ACMode.cooling.rawValue
        )
        let script = CallScript()
        let transport = ScriptedTransport { packet in
            try script.respond(packet) {
                switch commandByte(packet) {
                case Broadlink.commandAuth:
                    return try self.authResponse()
                case Broadlink.commandAC where packet.count == OuterPacket.headerLength + 32:
                    return try self.controlAck()
                default:
                    return try self.statusResponse(current, ifeel: true)
                }
            }
        }
        let session = try BroadlinkACSession(
            name: "room",
            host: "10.0.0.8",
            mac: requireHex("b4430da741af"),
            transport: transport,
            packetCount: 9
        )
        let updated = try await session.setTemperature(24.5)
        XCTAssertEqual(updated.temperature, 24.5)
        XCTAssertEqual(updated.vertical, VerticalFixation.top.rawValue)
        XCTAssertEqual(updated.horizontal, HorizontalFixation.leftRightFix.rawValue)
        XCTAssertEqual(updated.mode, ACMode.cooling.rawValue)
        XCTAssertFalse(updated.ifeel)

        let sent = transport.sent
        XCTAssertEqual(sent.map(commandByte), [0x65, 0x6A, 0x6A])
        XCTAssertEqual(try decryptPayload(sent[1], key: sessionKey), Broadlink.getACStates)
        let control = try decryptPayload(sent[2], key: sessionKey)
        XCTAssertEqual(control[0], 0x19)
        XCTAssertEqual(control[12], (16 << 3) | VerticalFixation.top.rawValue) // 内层 byte 10
        XCTAssertEqual(control[13], HorizontalFixation.leftRightFix.rawValue << 5) // 内层 byte 11，不是 byte 10
        XCTAssertEqual(control[14] >> 7, 1) // 半度
        XCTAssertEqual(control[17] & 0x08, 0) // ifeel 被编码器清掉
        XCTAssertEqual(control[17] >> 5, ACMode.cooling.rawValue)
    }

    func testTurboClearsMuteAndFanThenMuteClearsTurbo() async throws {
        let current = sampleState(fanSpeed: FanSpeed.auto.rawValue, turbo: false, mute: false)
        let script = CallScript()
        let transport = ScriptedTransport { packet in
            try script.respond(packet) {
                if commandByte(packet) == Broadlink.commandAuth {
                    return try self.authResponse()
                }
                if packet.count == OuterPacket.headerLength + 32 {
                    return try self.controlAck()
                }
                return try self.statusResponse(current)
            }
        }
        let session = try BroadlinkACSession(
            name: "room",
            host: "10.0.0.8",
            mac: requireHex("b4430da741af"),
            transport: transport,
            packetCount: 0
        )
        let turbo = try await session.setTurbo(true)
        XCTAssertTrue(turbo.turbo)
        XCTAssertFalse(turbo.mute)
        XCTAssertEqual(turbo.fanSpeed, FanSpeed.none.rawValue)

        let mute = try await session.setMute(true)
        XCTAssertTrue(mute.mute)
        XCTAssertFalse(mute.turbo)
        XCTAssertEqual(mute.fanSpeed, FanSpeed.none.rawValue)

        let controls = transport.sent.filter { $0.count == OuterPacket.headerLength + 32 }
        XCTAssertEqual(controls.count, 2)
        let turboPlain = try decryptPayload(controls[0], key: sessionKey)
        XCTAssertEqual(turboPlain[16] & 0xC0, 0x40) // 内层 byte 14：turbo，无 mute
        XCTAssertEqual(turboPlain[15] >> 5, FanSpeed.none.rawValue)
    }

    func testAmbientZeroDoesNotReplacePreviousValue() async throws {
        let script = CallScript()
        let transport = ScriptedTransport { packet in
            try script.respond(packet) {
                if commandByte(packet) == Broadlink.commandAuth {
                    return try self.authResponse()
                }
                var plain = Data(count: 48)
                plain[17] = script.calls == 2 ? 21 : 0
                return try encryptedDatagram(plaintext: plain, key: self.sessionKey)
            }
        }
        let session = try BroadlinkACSession(
            name: "room",
            host: "10.0.0.8",
            mac: requireHex("b4430da741af"),
            transport: transport,
            packetCount: 0
        )
        let first = try await session.refreshAmbient()
        let second = try await session.refreshAmbient()
        XCTAssertEqual(first, 21)
        XCTAssertEqual(second, 21)
        let queries = transport.sent.filter { commandByte($0) == Broadlink.commandAC }
        XCTAssertEqual(try decryptPayload(queries[0], key: sessionKey), Broadlink.getACInfo)
        XCTAssertEqual(try decryptPayload(queries[1], key: sessionKey), Broadlink.getACInfo)
    }

    func testInvalidateAuthenticationSendsAuthAgain() async throws {
        let transport = ScriptedTransport { packet in
            if commandByte(packet) == Broadlink.commandAuth {
                return try self.authResponse()
            }
            return try self.statusResponse(sampleState())
        }
        let session = try BroadlinkACSession(
            name: "room",
            host: "10.0.0.8",
            mac: requireHex("b4430da741af"),
            transport: transport,
            packetCount: 0
        )
        _ = try await session.refreshState()
        await session.invalidateAuthentication()
        let authed = await session.isAuthenticated
        XCTAssertFalse(authed)
        _ = try await session.refreshState()
        XCTAssertEqual(transport.sent.map(commandByte), [0x65, 0x6A, 0x65, 0x6A])
        XCTAssertEqual(idBytes(transport.sent[2]), Data(count: 4))
        XCTAssertEqual(idBytes(transport.sent[3]), deviceID)
    }

    func testRejectsShortMAC() {
        XCTAssertThrowsError(
            try BroadlinkACSession(
                name: "room",
                host: "10.0.0.8",
                mac: Data(count: 5),
                transport: ScriptedTransport()
            )
        ) { error in
            XCTAssertEqual(error as? BreezeError, .invalidMAC)
        }
    }
}

private final class CallScript: @unchecked Sendable {
    private let value = OSAllocatedUnfairLock(initialState: 0)

    var calls: Int {
        value.withLock { $0 }
    }

    func respond<T>(_ packet: Data, _ body: () throws -> T) rethrows -> T {
        value.withLock { $0 += 1 }
        return try body()
    }
}
