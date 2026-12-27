import BreezeCore
import XCTest
@testable import Breeze

final class ACPresentationTests: XCTestCase {
    func testConnectionDraftAcceptsSupportedMACFormatsAndTrimsHost() {
        var input = ACConnectionInput()
        XCTAssertEqual(input.port, Broadlink.defaultPort)
        XCTAssertFalse(input.isValid)
        input.host = "  192.0.2.10  "
        XCTAssertEqual(input.trimmedHost, "192.0.2.10")
        input.macString = "AA:BB"
        XCTAssertFalse(input.isValid)
        for address in ["AA:BB:CC:DD:EE:FF", "aa-bb-cc-dd-ee-ff", "aabbccddeeff"] {
            input.macString = address
            XCTAssertTrue(input.isValid, address)
        }
        input.host = "  "
        XCTAssertFalse(input.isValid)
    }

    @MainActor
    func testDebugAndEditorUseTheSamePortBoundsAndPrefill() {
        let device = ACDeviceConfig(name: "卧室", host: "192.0.2.10", macString: "aabbccddeeff", port: 8888)
        let debug = DebugSessionViewModel(prefill: device)
        XCTAssertEqual(debug.connection, ACConnectionInput(prefill: device))
        XCTAssertEqual(debug.connection.macString, "AA:BB:CC:DD:EE:FF")
        XCTAssertEqual(debug.connection.portText, "8888")
        for invalid in ["", "0", "-1", "65536", "abc"] {
            debug.connection.portText = invalid
            XCTAssertNil(debug.connection.port)
            XCTAssertFalse(debug.canRun)
        }
        for valid in [" 1 ", "80", "65535"] {
            debug.connection.portText = valid
            XCTAssertTrue(debug.canRun)
        }
    }

    func testTimerLabelsCoverFirstWholeMixedAndLastDelay() {
        XCTAssertEqual(ACOffTimer.label(for: 30), "30 分钟")
        XCTAssertEqual(ACOffTimer.label(for: 60), "1 小时")
        XCTAssertEqual(ACOffTimer.label(for: 90), "1 小时 30 分钟")
        XCTAssertEqual(ACOffTimer.label(for: 1410), "23 小时 30 分钟")
    }
}
