import Foundation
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
        var timed = sampleState(
            temperature: 24,
            vertical: VerticalFixation.top.rawValue,
            horizontal: HorizontalFixation.leftRightFix.rawValue,
            fanSpeed: FanSpeed.auto.rawValue,
            mode: ACMode.cooling.rawValue
        )
        timed.offTimer = try ACOffTimer(delayMinutes: 150)
        let current = timed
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
        XCTAssertEqual(updated.offTimer, current.offTimer)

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
        XCTAssertEqual(control[15] & 0x1F, 2) // 定时小时
        XCTAssertEqual(control[16] & 0x1F, 30) // 定时分钟
        XCTAssertEqual(control[20] & 0x40, 0x40) // 定时启用
    }

    func testSetPowerClearsTimerOnlyWhenSwitchingAndTemperatureDoesNotTurnOn() async throws {
        for on in [true, false] {
            var timed = sampleState(temperature: 25.5, power: on)
            timed.offTimer = try ACOffTimer(delayMinutes: 90)
            let current = timed
            let transport = ScriptedTransport { packet in
                if commandByte(packet) == Broadlink.commandAuth { return try self.authResponse() }
                if try decryptPayload(packet, key: self.sessionKey) == Broadlink.getACStates {
                    return try self.statusResponse(current)
                }
                return try self.controlAck()
            }
            let session = try BroadlinkACSession(
                name: "room", host: "10.0.0.8", mac: requireHex("b4430da741af"), transport: transport
            )
            let unchanged = try await session.setPower(on)
            let adjusted = try await session.setTemperature(26.5)
            let switched = try await session.setPower(!on)

            var expectedTemperature = current
            expectedTemperature.temperature = 26.5
            var expectedPower = current
            expectedPower.power = !on
            expectedPower.offTimer.isEnabled = false
            XCTAssertEqual(unchanged, current)
            XCTAssertEqual(adjusted, expectedTemperature)
            XCTAssertEqual(switched, expectedPower)
            let packets = transport.sent
            XCTAssertEqual(packets.count, 7)
            for (index, expected) in [current, expectedTemperature, expectedPower].enumerated() {
                XCTAssertEqual(try decryptPayload(packets[index * 2 + 1], key: sessionKey), Broadlink.getACStates)
                XCTAssertEqual(try decryptPayload(packets[index * 2 + 2], key: sessionKey), expected.controlPlaintext())
            }
        }
    }

    func testReadBackReturnsActualStateInsteadOfAcknowledgedRequest() async throws {
        let initial = sampleState(power: false)
        let observed = sampleState(temperature: 25.5, mode: ACMode.heating.rawValue, power: false)
        let operations: [(BroadlinkACSession) async throws -> ACState] = [
            { try await $0.setPower(true, readBack: true) },
            { try await $0.setTemperature(26, readBack: true) },
            { try await $0.setMode(.dry, readBack: true) },
            { try await $0.setFanSpeed(.medium, readBack: true) },
            { try await $0.setSleep(true, readBack: true) },
            { try await $0.setMute(true, readBack: true) },
            { try await $0.setTurbo(true, readBack: true) },
        ]
        for operation in operations {
            let script = CallScript()
            let transport = ScriptedTransport { packet in
                try script.respond(packet) {
                    switch script.calls {
                    case 1: return try self.authResponse()
                    case 2: return try self.statusResponse(initial)
                    case 3: return try self.controlAck()
                    default: return try self.statusResponse(observed)
                    }
                }
            }
            let session = try BroadlinkACSession(
                name: "room", host: "10.0.0.8", mac: requireHex("b4430da741af"), transport: transport
            )
            let result = try await operation(session)
            let cached = await session.state
            XCTAssertEqual(result, observed)
            XCTAssertEqual(cached, observed)
            XCTAssertEqual(transport.sent.count, 4)
            let last = try XCTUnwrap(transport.sent.last)
            XCTAssertEqual(try decryptPayload(last, key: sessionKey), Broadlink.getACStates)
        }
    }

    func testFailedReadBackRetriesOnlyTheQueryAndDoesNotCacheTheRequest() async throws {
        let initial = sampleState(power: false)
        let script = CallScript()
        let transport = ScriptedTransport { packet in
            try script.respond(packet) {
                if commandByte(packet) == Broadlink.commandAuth { return try self.authResponse() }
                if script.calls == 2 { return try self.statusResponse(initial) }
                if script.calls == 3 { return try self.controlAck() }
                throw BreezeError.timeout
            }
        }
        let session = try BroadlinkACSession(
            name: "room", host: "10.0.0.8", mac: requireHex("b4430da741af"), transport: transport
        )
        do {
            _ = try await session.setPower(true, readBack: true)
            XCTFail("An ACK cannot substitute for the requested readback")
        } catch BreezeError.timeout {}
        let cached = await session.state
        XCTAssertEqual(cached, initial)
        let retries = transport.sent.dropFirst(3)
        XCTAssertEqual(retries.filter { commandByte($0) == Broadlink.commandAuth }.count, 1)
        let queries = retries.filter { commandByte($0) == Broadlink.commandAC }
        XCTAssertEqual(queries.count, 2 * (BroadlinkACSession.timeoutRetries + 1))
        for packet in queries {
            XCTAssertEqual(try decryptPayload(packet, key: sessionKey), Broadlink.getACStates)
        }
    }

    func testConfirmationPrecedesQueuedSessionReset() async throws {
        let transport = HoldingTransport(holdEntry: 3) { packet in
            if commandByte(packet) == Broadlink.commandAuth { return try self.authResponse() }
            if try decryptPayload(packet, key: self.sessionKey) == Broadlink.getACStates {
                return try self.statusResponse(sampleState())
            }
            return try self.controlAck()
        }
        let session = try BroadlinkACSession(
            name: "room", host: "10.0.0.8", mac: requireHex("b4430da741af"), transport: transport
        )
        let write = Task { try await session.setPower(true, readBack: true) }
        await transport.waitUntilHolding()
        let (started, signal) = AsyncStream<Void>.makeStream()
        func reset(_ session: isolated BroadlinkACSession) async {
            signal.yield(())
            await session.invalidateAuthentication()
        }
        let resetTask = Task { await reset(session) }
        var starts = started.makeAsyncIterator()
        _ = await starts.next()
        signal.finish()
        transport.releaseHold()
        _ = try await write.value
        await resetTask.value
        let authenticated = await session.isAuthenticated
        XCTAssertFalse(authenticated)
        XCTAssertEqual(transport.sent.map(commandByte), [Broadlink.commandAuth] + Array(repeating: Broadlink.commandAC, count: 3))
    }

    func testSetAndCancelOffTimerReadBackDeviceState() async throws {
        let initial = sampleState(turbo: true)
        var timed = initial
        timed.offTimer = try ACOffTimer(delayMinutes: 30)
        let enabled = timed
        timed.offTimer.isEnabled = false
        let disabled = timed
        let script = CallScript()
        let transport = ScriptedTransport { packet in
            try script.respond(packet) {
                switch script.calls {
                case 1: return try self.authResponse()
                case 2: return try self.statusResponse(initial)
                case 3, 6: return try self.controlAck()
                case 4, 5: return try self.statusResponse(enabled)
                default: return try self.statusResponse(disabled)
                }
            }
        }
        let session = try BroadlinkACSession(name: "room", host: "10.0.0.8", mac: requireHex("b4430da741af"), transport: transport)
        let set = try await session.setOffTimer(minutes: 30)
        let cancelled = try await session.cancelOffTimer()
        XCTAssertEqual(set, enabled)
        XCTAssertEqual(cancelled, disabled)

        let sent = transport.sent
        XCTAssertEqual(sent.count, 7)
        XCTAssertEqual(try decryptPayload(sent[2], key: sessionKey), enabled.controlPlaintext())
        XCTAssertEqual(try decryptPayload(sent[5], key: sessionKey), disabled.controlPlaintext())
        for index in [1, 3, 4, 6] {
            XCTAssertEqual(try decryptPayload(sent[index], key: sessionKey), Broadlink.getACStates)
        }
    }

    func testOffTimerRejectsInvalidDelayAndDoesNotTurnOnDevice() async throws {
        let poweredOff = sampleState(power: false)
        let transport = ScriptedTransport { packet in
            if commandByte(packet) == Broadlink.commandAuth { return try self.authResponse() }
            return try self.statusResponse(poweredOff)
        }
        let session = try BroadlinkACSession(name: "room", host: "10.0.0.8", mac: requireHex("b4430da741af"), transport: transport)
        do {
            _ = try await session.setOffTimer(minutes: 1)
            XCTFail("expected invalid delay")
        } catch let error as BreezeError {
            XCTAssertEqual(error, .invalidOffTimerDelay)
        }
        XCTAssertTrue(transport.sent.isEmpty)
        for cancel in [false, true] {
            do {
                if cancel {
                    _ = try await session.cancelOffTimer()
                } else {
                    _ = try await session.setOffTimer(minutes: 30)
                }
                XCTFail("expected powered-off error")
            } catch let error as BreezeError {
                XCTAssertEqual(error, .offTimerRequiresPower(observedState: poweredOff))
                XCTAssertEqual(error.observedState, poweredOff)
            }
        }
        XCTAssertEqual(transport.sent.count, 3)
        for packet in transport.sent.dropFirst() {
            XCTAssertEqual(try decryptPayload(packet, key: sessionKey), Broadlink.getACStates)
        }
    }

    func testOffTimerRequiresReadbackAfterAcknowledgment() async throws {
        let initial = sampleState()
        var timed = sampleState(temperature: 25)
        timed.offTimer = try ACOffTimer(delayMinutes: 60)
        let readback = timed
        let script = CallScript()
        let transport = ScriptedTransport { packet in
            try script.respond(packet) {
                switch script.calls {
                case 1: return try self.authResponse()
                case 2: return try self.statusResponse(initial)
                case 3: return try self.controlAck()
                default: return try self.statusResponse(readback)
                }
            }
        }
        let session = try BroadlinkACSession(name: "room", host: "10.0.0.8", mac: requireHex("b4430da741af"), transport: transport)
        do {
            _ = try await session.setOffTimer(minutes: 30)
            XCTFail("expected unconfirmed timer")
        } catch let error as BreezeError {
            XCTAssertEqual(error, .offTimerNotConfirmed(observedState: readback))
            XCTAssertEqual(error.observedState, readback)
        }
        let observed = await session.state
        XCTAssertEqual(observed, readback)
        XCTAssertEqual(transport.sent.count, 4)
    }

    private func checkControl(
        from current: ACState, to expected: ACState,
        perform: (BroadlinkACSession) async throws -> ACState
    ) async throws {
        let transport = ScriptedTransport { packet in
            if commandByte(packet) == Broadlink.commandAuth { return try self.authResponse() }
            if try decryptPayload(packet, key: self.sessionKey) == Broadlink.getACStates {
                return try self.statusResponse(current)
            }
            return try self.controlAck()
        }
        let session = try BroadlinkACSession(
            name: "room", host: "10.0.0.8", mac: requireHex("b4430da741af"), transport: transport
        )
        let updated = try await perform(session)
        XCTAssertEqual(updated, expected)
        let sent = transport.sent
        XCTAssertEqual(sent.map(commandByte), [Broadlink.commandAuth, Broadlink.commandAC, Broadlink.commandAC])
        XCTAssertEqual(try sent.dropFirst().map { try decryptPayload($0, key: sessionKey) },
                       [Broadlink.getACStates, expected.controlPlaintext()])
    }

    func testModeAndSleepPreservePowerTimerAndOtherSettings() async throws {
        var current = sampleState(temperature: 25.5, power: false, mute: true)
        current.offTimer = try ACOffTimer(delayMinutes: 90)
        for mode in [ACMode.cooling, .heating, .dry, .fan, .auto] {
            var expected = current
            expected.mode = mode.rawValue
            try await checkControl(from: current, to: expected) { try await $0.setMode(mode) }
        }
        for on in [true, false] {
            current.sleep = !on
            var expected = current
            expected.sleep = on
            try await checkControl(from: current, to: expected) { try await $0.setSleep(on) }
        }
    }

    func testFanSpeedClearsSpecialSpeedsAndPreservesTimer() async throws {
        for turbo in [true, false] {
            var current = sampleState(fanSpeed: FanSpeed.none.rawValue, sleep: true, turbo: turbo, mute: !turbo)
            current.offTimer = try ACOffTimer(delayMinutes: 1410)
            for speed in [FanSpeed.auto, .low, .medium, .high] {
                var expected = current
                expected.fanSpeed = speed.rawValue
                expected.turbo = false
                expected.mute = false
                try await checkControl(from: current, to: expected) { try await $0.setFanSpeed(speed) }
            }
        }
    }

    func testExplicitMuteAndTurboClearTheOtherSettingAndFanEvenWhenDisabling() async throws {
        let current = sampleState(fanSpeed: FanSpeed.high.rawValue, sleep: true)
        var expected = current
        expected.fanSpeed = FanSpeed.none.rawValue
        for on in [true, false] {
            var before = current
            before.turbo = on
            before.mute = !on
            var muted = expected
            muted.mute = on
            try await checkControl(from: before, to: muted) { try await $0.setMute(on) }

            before.turbo = !on
            before.mute = on
            var boosted = expected
            boosted.turbo = on
            try await checkControl(from: before, to: boosted) { try await $0.setTurbo(on) }
        }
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

    func testInvalidateAuthenticationWaitsForInFlightAuthentication() async throws {
        let transport = HoldingTransport(holdEntry: 1) { packet in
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

        let authentication = Task { try await session.authenticate() }
        await transport.waitUntilHolding()

        let (resetStarted, signal) = AsyncStream<Void>.makeStream()
        func reset(_ session: isolated BroadlinkACSession) async {
            signal.yield(())
            await session.invalidateAuthentication()
        }
        let resetTask = Task { await reset(session) }
        var starts = resetStarted.makeAsyncIterator()
        _ = await starts.next()
        signal.finish()

        transport.releaseHold()
        try await authentication.value
        await resetTask.value

        let authed = await session.isAuthenticated
        XCTAssertFalse(authed)
        _ = try await session.refreshState()
        XCTAssertEqual(transport.sent.map(commandByte), [0x65, 0x65, 0x6A])
    }

    func testConcurrentRefreshDoesNotOverlapPackets() async throws {
        let transport = HoldingTransport(holdEntry: 1) { packet in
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

        let first = Task { try await session.refreshState() }
        await transport.waitUntilHolding()
        XCTAssertEqual(transport.enteredCount, 1)

        let second = Task { try await session.refreshState() }
        // 给第二路足够时间冲进 send。门闩有效时它会停在操作权上，entered 保持 1。
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(transport.enteredCount, 1, "第二路查询必须等第一路整轮结束，不能插进 send")
        XCTAssertEqual(transport.maxInFlightCount, 1)

        transport.releaseHold()
        let firstState = try await first.value
        let secondState = try await second.value
        XCTAssertEqual(firstState.temperature, 24)
        XCTAssertEqual(secondState.temperature, 24)
        XCTAssertEqual(transport.maxInFlightCount, 1)
        XCTAssertEqual(transport.sent.map(commandByte), [0x65, 0x6A, 0x6A])
    }

    func testCancelledReadDoesNotReauthenticate() async throws {
        let transport = HoldingTransport(holdEntry: 2) { packet in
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

        let read = Task { try await session.refreshState() }
        await transport.waitUntilHolding()
        read.cancel()

        do {
            _ = try await read.value
            XCTFail("expected cancellation")
        } catch is CancellationError {
        } catch {
            XCTFail("unexpected error: \(error)")
        }

        let authed = await session.isAuthenticated
        XCTAssertTrue(authed, "取消不能把已完成的认证清掉再发 0x65")
        XCTAssertEqual(transport.sent.map(commandByte), [0x65, 0x6A])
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

/// 把指定的第 N 次 `send` 停住，用来观察后面的调用有没有插进来。取消会把这一次以 `CancellationError` 结束。
private final class HoldingTransport: UDPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let holdEntry: Int
    private let responder: @Sendable (Data) throws -> Data
    private var entered = 0
    private var inFlight = 0
    private var maxInFlight = 0
    private var sentPackets: [Data] = []
    private var isHolding = false
    private var parked: CheckedContinuation<Data, Error>?
    private var parkedDatagram: Data?

    init(holdEntry: Int, responder: @escaping @Sendable (Data) throws -> Data) {
        self.holdEntry = holdEntry
        self.responder = responder
    }

    var enteredCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return entered
    }

    var maxInFlightCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return maxInFlight
    }

    var sent: [Data] {
        lock.lock()
        defer { lock.unlock() }
        return sentPackets
    }

    func send(_ datagram: Data, timeout: Duration) async throws -> Data {
        let shouldHold = lock.withLock { () -> Bool in
            sentPackets.append(datagram)
            entered += 1
            inFlight += 1
            maxInFlight = max(maxInFlight, inFlight)
            return entered == holdEntry
        }
        defer {
            lock.withLock { inFlight -= 1 }
        }
        if shouldHold {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    self.lock.lock()
                    self.parked = continuation
                    self.parkedDatagram = datagram
                    self.isHolding = true
                    self.lock.unlock()
                }
            } onCancel: {
                self.resumeParked(with: .failure(CancellationError()))
            }
        }
        return try responder(datagram)
    }

    func waitUntilHolding() async {
        for _ in 0..<1_000 {
            let holding = lock.withLock { isHolding }
            if holding { return }
            await Task.yield()
        }
        XCTFail("transport did not park")
    }

    func releaseHold() {
        lock.lock()
        let datagram = parkedDatagram
        lock.unlock()
        guard let datagram else { return }
        do {
            resumeParked(with: .success(try responder(datagram)))
        } catch {
            resumeParked(with: .failure(error))
        }
    }

    private func resumeParked(with result: Result<Data, Error>) {
        lock.lock()
        let continuation = parked
        parked = nil
        parkedDatagram = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}
