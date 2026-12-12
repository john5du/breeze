import AppIntents
import BreezeCore
import XCTest
@testable import Breeze

final class ACShortcutTests: XCTestCase {
    private static func device(_ name: String) -> ACDeviceConfig {
        ACDeviceConfig(name: name, host: "192.0.2.1", macString: "01:23:45:67:89:AB")
    }

    private static func state(power: Bool) -> ACState {
        ACState(temperature: 23, vertical: 0, horizontal: 0, fanSpeed: 0, mode: 0, power: power,
                sleep: false, display: false, health: false, clean: false, turbo: false, mute: false,
                mildew: false, ifeel: false)
    }

    func testTemperatureChoicesCoverEveryHalfDegree() {
        let expected = Array(stride(from: ACState.temperatureMin, through: ACState.temperatureMax, by: 0.5))
        XCTAssertEqual(ACTemperature.allCases.map(\.celsius), expected)
        XCTAssertEqual(Set(ACTemperature.caseDisplayRepresentations.keys), Set(ACTemperature.allCases))
    }

    func testModeAndFanChoicesMatchTheControlPanel() {
        XCTAssertEqual(ACModeChoice.allCases.map(\.value), ACMode.allChoices)
        XCTAssertEqual(ACFanSpeedChoice.allCases.map(\.value), FanSpeed.selectableChoices)
        for choice in ACModeChoice.allCases {
            XCTAssertEqual(String(localized: choice.localizedStringResource), choice.value.displayName)
        }
        for choice in ACFanSpeedChoice.allCases {
            XCTAssertEqual(String(localized: choice.localizedStringResource), choice.value.displayName)
        }
    }

    func testTimerChoicesMatchAllDeviceDelaysAndTheirSpokenLabels() {
        XCTAssertEqual(ACOffTimerDelay.allCases.map(\.rawValue), ACOffTimer.supportedDelays)
        for delay in ACOffTimerDelay.allCases {
            let (hours, minutes) = delay.rawValue.quotientAndRemainder(dividingBy: 60)
            let label = (hours > 0 ? "\(hours)小时" : "") + (minutes > 0 ? "\(minutes)分钟" : "")
            XCTAssertEqual(String(localized: delay.localizedStringResource), label)
        }
    }

    func testComfortChoicesHaveExplicitOnAndOffPhrases() {
        XCTAssertEqual(ACComfortAction.allCases.map { String(localized: $0.localizedStringResource) }, [
            "开启睡眠模式", "关闭睡眠模式", "开启静音", "关闭静音", "开启强力模式", "关闭强力模式",
        ])
    }

    func testPowerReturnsSpokenTextFromActualModeAndTemperature() throws {
        var state = Self.state(power: true)
        state.mode = ACMode.cooling.rawValue
        state.temperature = 26.5
        let on = try ACShortcutControl.power(true).result(name: "卧室空调", observed: state)
        XCTAssertNotNil(on.dialog)
        XCTAssertEqual(on.value, "已为你打开卧室空调，制冷模式，设定温度为\(state.temperature.formatted())摄氏度。")

        state.mode = 3 // §7.2 未命名的模式，不猜测名称。
        let unknown = try ACShortcutControl.power(true).result(name: "客厅", observed: state)
        XCTAssertEqual(unknown.value, "已为你打开客厅，设定温度为\(state.temperature.formatted())摄氏度。")
        state.power = false
        let off = try ACShortcutControl.power(false).result(name: "卧室空调", observed: state)
        XCTAssertEqual(off.value, "卧室空调已关闭。")
    }

    func testConfirmedSettingsReturnReusableTextAndDoNotImplyPowerOn() throws {
        var state = Self.state(power: false)
        let adjusted = try ACShortcutControl.temperature(23).result(name: "卧室空调", observed: state)
        XCTAssertEqual(adjusted.value, "卧室空调的设定温度已调至23度，空调目前处于关机状态。")

        state.power = true
        state.mode = ACMode.heating.rawValue
        state.fanSpeed = FanSpeed.low.rawValue
        let settings: [(ACShortcutControl, String)] = [
            (.mode(.heating), "卧室空调已切换到制热模式。"),
            (.fanSpeed(.low), "卧室空调的风速已设为低风。"),
            (.cancelOffTimer, "卧室空调的延时关机已取消。"),
        ]
        for (command, expected) in settings {
            let result = try command.result(name: "卧室空调", observed: state)
            XCTAssertNotNil(result.dialog)
            XCTAssertEqual(result.value, expected)
        }

        // PROTOCOL.md §8.5 实机向量中的状态块，延时 30 分钟。
        let inner = try XCTUnwrap(Data(hex: "BB 00 06 80 00 00 0F 00 01 01 87 20 0F 60 1E 40 00 00 60 00 00 00 00"))
        let timed = try ACState(inner: inner)
        let timer = try ACShortcutControl.offTimer(.minutes30).result(name: "卧室空调", observed: timed)
        XCTAssertEqual(timer.value, "卧室空调已设为30分钟后关机。")
    }

    func testReadbackMismatchThrowsInsteadOfReturningSuccessText() {
        var state = Self.state(power: false)
        state.mode = ACMode.cooling.rawValue
        state.fanSpeed = FanSpeed.high.rawValue
        state.mute = true
        let commands: [ACShortcutControl] = [
            .power(true), .temperature(26), .mode(.heating), .fanSpeed(.low), .fanSpeed(.high),
            .comfort(.sleepOn), .comfort(.muteOff), .comfort(.turboOn),
        ]
        for command in commands {
            XCTAssertThrowsError(try command.result(name: "卧室空调", observed: state)) { error in
                guard case ACIntentError.unexpectedState(let detail) = error else {
                    return XCTFail("Expected a state mismatch, got \(error)")
                }
                XCTAssertTrue(detail.contains("卧室空调"))
            }
        }
    }

    func testComfortFeedbackChecksBothDirectionsAndMutualExclusion() throws {
        for action in ACComfortAction.allCases {
            var state = Self.state(power: true)
            state.sleep = action == .sleepOn
            state.mute = action == .muteOn
            state.turbo = action == .turboOn
            let command = ACShortcutControl.comfort(action)
            let result = try command.result(name: "书房空调", observed: state)
            XCTAssertEqual(result.value, "书房空调已\(String(localized: action.localizedStringResource))。")
            switch action {
            case .sleepOn, .sleepOff: state.sleep.toggle()
            case .muteOn, .muteOff: state.turbo = true
            case .turboOn, .turboOff: state.mute = true
            }
            XCTAssertThrowsError(try command.result(name: "书房空调", observed: state))
        }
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
    func testDeletedDeviceStopsTimerSetupAndCancellation() async throws {
        let deleted = ACDeviceEntity(id: UUID(), name: "已删除", listPosition: nil)
        let setup = SetACOffTimerIntent()
        setup.device = deleted
        setup.delay = .minutes90
        let cancel = CancelACOffTimerIntent()
        cancel.device = deleted
        do {
            _ = try await setup.perform()
            XCTFail("Cannot schedule a timer for a deleted device")
        } catch ACIntentError.removed {}
        do {
            _ = try await cancel.perform()
            XCTFail("Cannot cancel a timer on a deleted device")
        } catch ACIntentError.removed {}
    }

    @MainActor
    func testTimerFailureUpdatesPanelButStillReportsTheReason() async throws {
        let config = Self.device("卧室")
        let viewModel = ACControlViewModel(config: config)
        let writes = try ACSessionCenter.shared.coordinator(for: config)
        let failures: [(BreezeError, ACIntentError)] = [
            (.offTimerRequiresPower(observedState: Self.state(power: false)), .timerRequiresPower),
            (.offTimerNotConfirmed(observedState: Self.state(power: true)), .timerNotConfirmed),
        ]
        for (failure, expected) in failures {
            let before = writes.writeGeneration
            let task = writes.scheduleWrite { _ in throw failure }
            do {
                _ = try await task.value
                XCTFail("A rejected timer must not report success")
            } catch let error as BreezeError {
                XCTAssertEqual(ACIntentError(error, name: config.name), expected)
            }
            XCTAssertEqual(viewModel.state, failure.observedState)
            XCTAssertFalse(writes.canApplyPoll(before))
            XCTAssertTrue(writes.canApplyPoll(writes.writeGeneration))
        }
        XCTAssertEqual(ACIntentError(.invalidOffTimerDelay, name: config.name), .invalidDelay)
        XCTAssertEqual(ACIntentError(.timeout, name: config.name), .unavailable(config.name))
    }

    @MainActor
    func testOldTimerFailureCannotOverrideNewerWriteOrCancelTemperature() async throws {
        let config = Self.device("卧室")
        let viewModel = ACControlViewModel(config: config)
        let writes = try ACSessionCenter.shared.coordinator(for: config)
        let failed = writes.scheduleWrite { _ in
            throw BreezeError.offTimerRequiresPower(observedState: Self.state(power: false))
        }
        let pending = writes.scheduleTemperature(25)
        _ = await failed.result
        XCTAssertNil(viewModel.state)
        XCTAssertEqual(writes.pendingTemperature, 25)
        pending.cancel()
        _ = await pending.result
        XCTAssertFalse(writes.isBusy)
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
        let task = ACShortcutControl.temperature(26.5).schedule(on: writes)
        viewModel.stopPolling() // 不得取消后来收到的 Siri 调温。
        XCTAssertEqual(viewModel.displayedTemperature, 26.5)
        XCTAssertFalse(task.isCancelled)
        XCTAssertTrue(viewModel.hasPendingTemperatureWrite)
        let temperatureGeneration = writes.temperatureGeneration
        let otherWrite = writes.scheduleWrite { _ in Self.state(power: true) }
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
