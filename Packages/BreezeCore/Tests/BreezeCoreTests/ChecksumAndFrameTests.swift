import XCTest
@testable import BreezeCore

final class ChecksumAndFrameTests: XCTestCase {
    func testOuterChecksumVectors() {
        XCTAssertEqual(OuterChecksum.sum(Data()), 0xBEAF)
        XCTAssertEqual(OuterChecksum.sum(AuthPayload.plaintext()), 0xC3A1)
        XCTAssertEqual(OuterChecksum.sum(Broadlink.getACStates), 0xC0B9)
        // 两条查询只有两处相差 0x10，外层校验和相同。
        XCTAssertEqual(OuterChecksum.sum(Broadlink.getACInfo), 0xC0B9)
    }

    func testQueryInnerChecksumIsZero() {
        for query in [Broadlink.getACInfo, Broadlink.getACStates] {
            let body = query.subdata(in: 2..<14)
            XCTAssertEqual(body.count, 12)
            XCTAssertEqual(InternetChecksum.compute(body), 0x0000)
            XCTAssertEqual(query[0], 0x0C)
            XCTAssertEqual(query[14], 0x00)
            XCTAssertEqual(query[15], 0x00)
        }
    }

    func testInternetChecksumFoldsOnce() {
        // 0xFFFF + 0xFFFF + 0x0001 = 0x1FFFF。
        // 折叠一次后是 0x10000，取反低 16 位为 0xFFFF。
        // 循环折叠会得到 0xFFFE。
        let data = requireHex("FFFFFFFF0001")
        XCTAssertEqual(InternetChecksum.compute(data), 0xFFFF)
    }

    func testOddLengthPadsAZeroByteWithoutMutatingCaller() {
        let payload = Data([0x01])
        XCTAssertEqual(InternetChecksum.compute(payload), InternetChecksum.compute(Data([0x01, 0x00])))
        XCTAssertEqual(payload, Data([0x01]))
    }

    func testAuthPlaintextLayout() {
        let payload = AuthPayload.plaintext()
        XCTAssertEqual(payload.count, 0x50)
        for index in payload.indices {
            let expected: UInt8
            if (0x04...0x12).contains(index) {
                expected = 0x31
            } else if index == 0x1E || index == 0x2D {
                expected = 0x01
            } else if (0x30...0x36).contains(index) {
                expected = Array("Test  1".utf8)[index - 0x30]
            } else {
                expected = 0
            }
            XCTAssertEqual(payload[index], expected, "offset \(index)")
        }
    }

    func testAuthParseRejectsEmptyAndShortKey() throws {
        var body = Data(count: 32)
        body.replaceSubrange(0..<4, with: Data([1, 2, 3, 4]))
        body.replaceSubrange(4..<20, with: Data(repeating: 0xAB, count: 16))
        let parsed = try AuthPayload.parse(body)
        XCTAssertEqual(parsed.deviceID, Data([1, 2, 3, 4]))
        XCTAssertEqual(parsed.key, Data(repeating: 0xAB, count: 16))

        XCTAssertThrowsError(try AuthPayload.parse(Data()))
        XCTAssertThrowsError(try AuthPayload.parse(Data(count: 10)))
    }

    func testGETStatesFrameMatchesVector() throws {
        let mac = try MACAddress.parse("b4430da741af")
        XCTAssertEqual(mac, requireHex("b4430da741af"))
        let packet = try OuterPacket.build(
            command: Broadlink.commandAC,
            plaintext: Broadlink.getACStates,
            packetCount: 1,
            mac: mac,
            deviceID: Data(count: 4),
            key: Broadlink.initKey,
            iv: Broadlink.iv
        )
        XCTAssertHex(
            packet,
            """
            5aa5aa555aa5aa55000000000000000000000000000000000000000000000000\
            50cf00002a4e6a000100b4430da741af00000000b9c00000\
            bfe3d575067a2301e944f82b62d28515
            """
        )
        XCTAssertTrue(OuterPacket.checksumValid(packet))
        XCTAssertEqual(
            try AES128CBC.decrypt(packet.subdata(in: 0x38..<packet.count), key: Broadlink.initKey, iv: Broadlink.iv),
            Broadlink.getACStates
        )
    }

    func testAuthFrameMatchesVector() throws {
        let packet = try OuterPacket.build(
            command: Broadlink.commandAuth,
            plaintext: AuthPayload.plaintext(),
            packetCount: 7,
            mac: try MACAddress.parse("b4:43:0d:a7:41:af"),
            deviceID: Data(count: 4),
            key: Broadlink.initKey,
            iv: Broadlink.iv
        )
        XCTAssertHex(
            packet,
            """
            5aa5aa555aa5aa55000000000000000000000000000000000000000000000000\
            58ee00002a4e65000700b4430da741af00000000a1c30000\
            453452e7f92eda958344930835ef9a6dfb692dc370b90443ac5cd63fbb53adfa\
            08814ca7f8cf417100328e570c3b86c94d05708449a389e29ae1045436a05bdd\
            dc02c161af1325e87e19b0f7d1ce068d
            """
        )
        XCTAssertEqual(packet[0x34], 0xA1) // 明文校验和 0xC3A1，小端
        XCTAssertEqual(packet[0x35], 0xC3)
        XCTAssertTrue(OuterPacket.checksumValid(packet))
    }

    func testPacketChecksumCoversCiphertextAndIgnoresItsOwnBytes() throws {
        let mac = requireHex("b4430da741af")
        let first = try OuterPacket.build(
            command: Broadlink.commandAC,
            plaintext: Broadlink.getACStates,
            packetCount: 1,
            mac: mac,
            deviceID: Data(count: 4),
            key: Broadlink.initKey,
            iv: Broadlink.iv
        )
        let second = try OuterPacket.build(
            command: Broadlink.commandAC,
            plaintext: Broadlink.getACStates,
            packetCount: 2,
            mac: mac,
            deviceID: Data(count: 4),
            key: Broadlink.initKey,
            iv: Broadlink.iv
        )
        XCTAssertEqual(first[0x34], second[0x34])
        XCTAssertEqual(first[0x35], second[0x35])
        XCTAssertNotEqual(first[0x20], second[0x20])
        var broken = first
        broken[0x38] ^= 0x01
        XCTAssertFalse(OuterPacket.checksumValid(broken))
    }

    func testResponseErrorCodeIsLittleEndian() throws {
        var datagram = Data(count: 0x38)
        datagram[0x22] = 0x01
        datagram[0x23] = 0x02
        datagram.append(Data(repeating: 0xEE, count: 16))
        let response = try OuterPacket.parse(datagram)
        XCTAssertEqual(response.errorCode, 0x0201)
        XCTAssertEqual(response.ciphertext, Data(repeating: 0xEE, count: 16))
        XCTAssertThrowsError(try OuterPacket.parse(Data(count: 0x37))) { error in
            XCTAssertEqual(error as? BreezeError, .packetTooShort)
        }
    }

    func testMACParseDoesNotReverse() throws {
        XCTAssertEqual(try MACAddress.parse("b4430da741af"), requireHex("b4430da741af"))
        XCTAssertEqual(try MACAddress.parse("B4-43-0D-A7-41-AF"), requireHex("b4430da741af"))
        XCTAssertThrowsError(try MACAddress.parse("b4430da741")) { error in
            XCTAssertEqual(error as? BreezeError, .invalidMAC)
        }
    }
}
