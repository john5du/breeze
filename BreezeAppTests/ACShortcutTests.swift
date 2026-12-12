import AppIntents
import BreezeCore
import XCTest
@testable import Breeze

final class ACShortcutTests: XCTestCase {
    private static func device(_ name: String) -> ACDeviceConfig {
        ACDeviceConfig(name: name, host: "192.0.2.1", macString: "01:23:45:67:89:AB")
    }

    func testTemperatureChoicesCoverEveryHalfDegree() {
        let expected = Array(stride(from: ACState.temperatureMin, through: ACState.temperatureMax, by: 0.5))
        XCTAssertEqual(ACTemperature.allCases.map(\.celsius), expected)
        XCTAssertEqual(Set(ACTemperature.caseDisplayRepresentations.keys), Set(ACTemperature.allCases))
    }

    @MainActor
    func testEmptyListAndOnlyValidDevice() async throws {
        let intent = TurnOnACIntent()
        do {
            _ = try await intent.$device.resolveDevice(query: ACDeviceQuery { [] })
            XCTFail("Empty device list should require setup")
        } catch ACIntentError.noDevices {}

        let bedroom = Self.device("卧室空调")
        let query = ACDeviceQuery { [Self.device(""), bedroom] }
        let selected = try await intent.$device.resolveDevice(query: query)
        XCTAssertEqual(selected.id, bedroom.id)
    }

    @MainActor
    func testExactNameKeepsDuplicateChoicesAndUsesStableIDs() async throws {
        let first = Self.device("客厅")
        let second = Self.device("客厅")
        let query = ACDeviceQuery { [first, Self.device("客厅东侧"), second] }
        let matches = try await query.entities(matching: " 客厅 ")
        XCTAssertEqual(matches.map(\.id), [first.id, second.id])
        XCTAssertEqual(matches.map(\.listPosition), [1, 3])
        let results = try await query.entities(for: [second.id, first.id])
        XCTAssertEqual(results.map(\.id), [second.id, first.id])
    }

    @MainActor
    func testBoundShortcutUsesCurrentConfigAndNeverFallsBackAfterDeletion() async throws {
        let old = Self.device("书房")
        let original = ACDeviceQuery { [old] }
        let intent = SetACTemperatureIntent()
        intent.device = try await original.suggestedEntities().first
        let edited = ACDeviceConfig(id: old.id, name: "卧室", host: "192.0.2.2", macString: old.macString)
        let current = try await intent.$device.resolveDevice(query: ACDeviceQuery { [edited] })
        XCTAssertEqual(current, edited)

        let remaining = ACDeviceQuery { [Self.device(old.name)] }
        do {
            _ = try await remaining.entities(for: [old.id])
            XCTFail("Deleted ID cannot be resolved by name")
        } catch ACIntentError.removed {}
        do {
            _ = try await intent.$device.resolveDevice(query: remaining)
            XCTFail("A deleted selection cannot fall back to the remaining device")
        } catch ACIntentError.removed {}
    }

    @MainActor
    func testDeletedTargetStopsPowerIntentBeforeSending() async throws {
        let intent = TurnOffACIntent()
        intent.device = ACDeviceEntity(id: UUID(), name: "已删除", listPosition: nil)
        do {
            _ = try await intent.perform()
            XCTFail("An unresolvable power command must not report success")
        } catch ACIntentError.removed {}
    }

    @MainActor
    func testCancelledWriteDoesNotReachTransportOrApplyAnOldPoll() async throws {
        let transport = FailingTransport()
        let session = try BroadlinkACSession(name: "测试", host: "192.0.2.1", mac: Data(count: 6), transport: transport)
        let writes = ACWriteCoordinator(session: session)
        let before = writes.writeGeneration
        let task = writes.scheduleWrite { try await $0.setPower(true) }
        XCTAssertTrue(writes.isBusy)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Cancelled operation should not complete")
        } catch is CancellationError {}
        let attempts = await transport.attempts
        XCTAssertEqual(attempts, 0)
        XCTAssertFalse(writes.canApplyPoll(before))
        XCTAssertTrue(writes.canApplyPoll(writes.writeGeneration))
    }

    @MainActor
    func testShortcutSharesSessionAndInvalidatesOldPollWhileTemperatureIsPending() async throws {
        let config = Self.device("书房")
        let viewModel = ACControlViewModel(config: config)
        let writes = try ACSessionCenter.shared.coordinator(for: config)
        let debug = try ACSessionCenter.shared.session(
            name: "调试", host: config.host, mac: XCTUnwrap(config.macData), port: config.port
        )
        XCTAssertTrue(writes.session === debug)
        let beforePoll = writes.writeGeneration
        viewModel.adjustTemperature(by: 0.5)
        let task = writes.scheduleTemperature(26.5)
        viewModel.stopPolling() // 不得取消后来收到的 Siri 调温。
        XCTAssertEqual(viewModel.displayedTemperature, 26.5)
        XCTAssertFalse(task.isCancelled)
        XCTAssertTrue(viewModel.hasPendingTemperatureWrite)
        let temperatureGeneration = writes.temperatureGeneration
        let otherWrite = writes.scheduleWrite { _ in
            ACState(temperature: 23, vertical: 0, horizontal: 0, fanSpeed: 0, mode: 0, power: true,
                    sleep: false, display: false, health: false, clean: false, turbo: false, mute: false,
                    mildew: false, ifeel: false)
        }
        XCTAssertTrue(viewModel.isWriting)
        let state = try await otherWrite.value
        XCTAssertEqual(viewModel.state, state)
        XCTAssertEqual(viewModel.displayedTemperature, 26.5)
        XCTAssertEqual(writes.temperatureGeneration, temperatureGeneration)
        XCTAssertFalse(writes.canApplyPoll(writes.writeGeneration))
        task.cancel()
        _ = await task.result
        XCTAssertFalse(viewModel.isWriteInFlight)
        XCTAssertEqual(viewModel.displayedTemperature, 23)
        XCTAssertFalse(writes.canApplyPoll(beforePoll))
        XCTAssertTrue(writes.canApplyPoll(writes.writeGeneration))
    }

    @MainActor
    func testSupersededTemperatureDoesNotSendAndFailureResumesPolling() async throws {
        let transport = FailingTransport()
        let session = try BroadlinkACSession(name: "测试", host: "192.0.2.1", mac: Data(count: 6), transport: transport)
        let writes = ACWriteCoordinator(session: session)
        let first = writes.scheduleTemperature(20)
        let second = writes.scheduleTemperature(21)
        do {
            _ = try await first.value
            XCTFail("The superseded write must be cancelled")
        } catch is CancellationError {}
        XCTAssertEqual(writes.pendingTemperature, 21)
        do {
            _ = try await second.value
            XCTFail("The simulated connection should fail")
        } catch BreezeError.emptyResponse {}
        let attempts = await transport.attempts
        XCTAssertEqual(attempts, 1)
        XCTAssertFalse(writes.isBusy)
        XCTAssertTrue(writes.canApplyPoll(writes.writeGeneration))
    }
}

private actor FailingTransport: UDPTransport {
    private(set) var attempts = 0

    func send(_ datagram: Data, timeout: Duration) async throws -> Data {
        attempts += 1
        throw BreezeError.emptyResponse
    }
}
