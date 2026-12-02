import XCTest
@testable import BreezeCore

final class ACStateTests: XCTestCase {
    func testSection84Cooling24() throws {
        let state = sampleState()
        XCTAssertHex(
            state.stateBlock(),
            "BB00068000000F00010187E00FA0002000002000100000"
        )
        XCTAssertEqual(InternetChecksum.compute(state.stateBlock()), 0x66DD)
        XCTAssertHex(
            state.controlPlaintext(),
            "1900BB00068000000F00010187E00FA000200000200010000066DD0000000000"
        )
        // 校验和在 23 字节之后，不覆盖 payload[22]。
        let frame = state.controlPlaintext()
        XCTAssertEqual(frame[24], 0x00)
        XCTAssertEqual(frame[25], 0x66)
        XCTAssertEqual(frame[26], 0xDD)
    }

    func testHalfDegreeAndLowPowerVectors() throws {
        let half = sampleState(temperature: 24.5)
        XCTAssertHex(
            half.controlPlaintext(),
            "1900BB00068000000F00010187E08FA0002000002000100000E6DC0000000000"
        )
        // 24.2 不是整数，向 0 截断后半度位置位，与 24.5 同一档。
        XCTAssertEqual(sampleState(temperature: 24.2).controlPlaintext(), half.controlPlaintext())
        var quantized = sampleState(temperature: 24.2)
        quantized.quantizeTemperature()
        XCTAssertEqual(quantized.temperature, 24.5)

        let low = sampleState(
            temperature: 16,
            vertical: VerticalFixation.top.rawValue,
            horizontal: HorizontalFixation.leftRightFlap.rawValue,
            fanSpeed: FanSpeed.low.rawValue,
            mode: ACMode.auto.rawValue,
            power: false,
            display: false
        )
        XCTAssertHex(low.stateBlock(), "BB00068000000F00010141000F60000000000000000000")
        XCTAssertEqual(InternetChecksum.compute(low.stateBlock()), 0xDE1D)
        XCTAssertHex(
            low.controlPlaintext(),
            "1900BB00068000000F00010141000F60000000000000000000DE1D0000000000"
        )
    }

    func testSection85OffTimerMatchesCapturedWriteAndRoundTrips() throws {
        var state = sampleState(
            horizontal: HorizontalFixation.leftFlap.rawValue,
            fanSpeed: FanSpeed.low.rawValue,
            mode: ACMode.dry.rawValue,
            display: false
        )
        state.offTimer = try ACOffTimer(delayMinutes: 30)
        XCTAssertHex(
            state.controlPlaintext(),
            "1900BB00068000000F00010187200F601E400000600000000019BD0000000000"
        )

        var response = state.controlPlaintext()
        response[4] = 0x07 // 状态应答类型
        XCTAssertEqual(try ACState.decodeStatusResponse(response), state)

        // 实机取消定时后保留上一次的两个小时，定时启用位清 0。
        response[15] = 0xA2 // 自动风速、定时小时 2
        response[16] = 0x40 // 强力、定时分钟 0
        response[20] = 0x20 // 开机、定时未启用
        let cancelled = try ACState.decodeStatusResponse(response)
        XCTAssertFalse(cancelled.offTimer.isEnabled)
        XCTAssertEqual(cancelled.offTimer.durationMinutes, 120)
        XCTAssertTrue(cancelled.turbo)
        XCTAssertEqual(cancelled.fanSpeed, FanSpeed.auto.rawValue)
        XCTAssertEqual(cancelled.stateBlock()[13], 0xA2)
        XCTAssertEqual(cancelled.stateBlock()[14], 0x40)
        XCTAssertEqual(cancelled.stateBlock()[18], 0x20)
    }

    func testOffTimerDelayBoundsAndHalfHourSteps() throws {
        XCTAssertEqual(try ACOffTimer(delayMinutes: 30).durationMinutes, 30)
        XCTAssertEqual(try ACOffTimer(delayMinutes: 120).durationMinutes, 120)
        let maximum = try ACOffTimer(delayMinutes: 23 * 60 + 30)
        XCTAssertEqual(maximum.hours, 23)
        XCTAssertEqual(maximum.minutes, 30)
        for delay in [Int.min, 0, 1, 31, 24 * 60, Int.max] {
            XCTAssertThrowsError(try ACOffTimer(delayMinutes: delay)) { error in
                XCTAssertEqual(error as? BreezeError, .invalidOffTimerDelay)
            }
        }
    }

    func testTemperatureClampClearsHalfBit() {
        let tooLow = sampleState(temperature: 15.5, vertical: 0)
        XCTAssertEqual(tooLow.stateBlock()[10], 0x40) // (8 << 3) | 0
        XCTAssertEqual(tooLow.stateBlock()[12] & 0x80, 0)

        let tooHigh = sampleState(temperature: 32.5, vertical: 0)
        XCTAssertEqual(tooHigh.stateBlock()[10], 24 << 3)
        XCTAssertEqual(tooHigh.stateBlock()[12] & 0x80, 0)

        var state = tooHigh
        state.quantizeTemperature()
        XCTAssertEqual(state.temperature, 32)

        var nan = sampleState(temperature: .nan)
        nan.quantizeTemperature()
        XCTAssertEqual(nan.temperature, 16)
    }

    func testSixteenPointTwoBecomesSixteenPointFive() {
        let state = sampleState(temperature: 16.2, vertical: 0, horizontal: 0, fanSpeed: 0, mode: 0, power: false, display: false)
        XCTAssertEqual(state.stateBlock()[10] >> 3, 8)
        XCTAssertEqual(state.stateBlock()[12] >> 7, 1)
        var copy = state
        copy.quantizeTemperature()
        XCTAssertEqual(copy.temperature, 16.5)
    }

    func testRoundTripPreservesBitsAndClearsIFeel() throws {
        var state = sampleState(
            temperature: 17.5,
            vertical: VerticalFixation.bottom.rawValue,
            horizontal: HorizontalFixation.rightFix.rawValue,
            fanSpeed: FanSpeed.low.rawValue,
            mode: ACMode.heating.rawValue,
            power: true,
            sleep: true,
            display: true,
            health: true,
            clean: true,
            turbo: true,
            mute: true,
            mildew: true,
            ifeel: true
        )
        let encoded = state.stateBlock()
        XCTAssertEqual(encoded[11] >> 5, HorizontalFixation.rightFix.rawValue)
        XCTAssertEqual(encoded[15] & 0x08, 0, "编码器必须把 ifeel 留 0")
        XCTAssertEqual(encoded[14] & 0xC0, 0xC0) // mute bit7 + turbo bit6
        XCTAssertEqual(encoded[15] & 0x04, 0x04) // sleep bit2
        XCTAssertEqual(encoded[18] & 0x26, 0x26) // power、clean、health
        XCTAssertEqual(encoded[20] & 0x18, 0x18) // display、mildew

        state.ifeel = false
        var response = state.controlPlaintext()
        response[4] = 0x07
        let decoded = try ACState.decodeStatusResponse(response)
        XCTAssertEqual(decoded, state)

        response[17] |= 0x08 // 内层 byte 15 bit3 = ifeel
        let withIFeel = try ACState.decodeStatusResponse(response)
        XCTAssertTrue(withIFeel.ifeel)
        XCTAssertEqual(withIFeel.controlPlaintext()[17] & 0x08, 0)
    }

    func testHorizontalComesFromByte11NotByte10() throws {
        var inner = Data(count: 23)
        inner[10] = (16 << 3) | 0x01 // 24.0℃，垂直 TOP。生产解码误把这里当水平扫风
        inner[11] = 0xE0 // 水平 LEFT_RIGHT_FIX
        inner[12] = 0x0F
        let state = try ACState(inner: inner)
        XCTAssertEqual(state.temperature, 24)
        XCTAssertEqual(state.vertical, VerticalFixation.top.rawValue)
        XCTAssertEqual(state.horizontal, HorizontalFixation.leftRightFix.rawValue)
    }

    func testUnknownThreeBitValuesRoundTrip() throws {
        let state = sampleState(vertical: 0, horizontal: 3, fanSpeed: 4, mode: 3)
        let block = state.stateBlock()
        XCTAssertEqual(block[11], 3 << 5)
        XCTAssertEqual(block[13], 4 << 5)
        XCTAssertEqual((block[15] >> 5) & 0x07, 3)
        var response = state.controlPlaintext()
        response[4] = 0x07
        let decoded = try ACState.decodeStatusResponse(response)
        XCTAssertEqual(decoded.horizontal, 3)
        XCTAssertEqual(decoded.fanSpeed, 4)
        XCTAssertEqual(decoded.mode, 3)
        XCTAssertEqual(decoded.vertical, 0)
    }

    func testStatusResponseChecksLengthAndType() throws {
        var response = sampleState().controlPlaintext()
        XCTAssertThrowsError(try ACState.decodeStatusResponse(response))
        response[4] = 0x07
        XCTAssertNoThrow(try ACState.decodeStatusResponse(response))
        response[0] = 0x0C
        XCTAssertThrowsError(try ACState.decodeStatusResponse(response))
    }

    func testControlResponseOnlyChecksPacketType() throws {
        var short = Data(count: 8)
        XCTAssertThrowsError(try ACState.validateControlResponse(short))
        short[4] = 0x07
        XCTAssertNoThrow(try ACState.validateControlResponse(short))
        // 不检查内层校验和：改掉校验字节仍然能解码。
        var response = sampleState().controlPlaintext()
        response[4] = 0x07
        response[25] ^= 0xFF
        XCTAssertNoThrow(try ACState.decodeStatusResponse(response))
    }

    func testAmbientTemperatureMask() {
        var packet = Data(count: 42)
        packet[17] = 0x35 // 内层偏移 15，低 5 位是 0x15
        XCTAssertEqual(ACInfo.ambient(in: packet), .value(0x15))

        packet[17] = 0x20
        XCTAssertEqual(ACInfo.ambient(in: packet), .unchanged)

        packet[17] = 0
        XCTAssertEqual(ACInfo.ambient(in: packet), .unchanged)

        XCTAssertEqual(ACInfo.ambient(in: Data(count: 41)), .invalid)
        // 内层偏移 31 即使有值也不当室温。
        var long = Data(count: 50)
        long[17] = 22
        long[33] = 30
        XCTAssertEqual(ACInfo.ambient(in: long), .value(22))
    }
}
