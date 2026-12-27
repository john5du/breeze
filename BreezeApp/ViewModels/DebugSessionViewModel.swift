import BreezeCore
import Foundation
import Observation

struct DebugLogEntry: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let step: String
    let message: String
    let isError: Bool
}

@MainActor
@Observable
final class DebugSessionViewModel {
    var connection: ACConnectionInput {
        didSet {
            // Changing the form must not invalidate the shared device session.
            if connection != oldValue { clearResult() }
        }
    }

    private(set) var isBusy = false
    private(set) var isAuthenticated = false
    private(set) var lastState: ACState?
    private(set) var ambientTemperature: UInt8?
    private(set) var stateBlockHex: String = ""
    private(set) var controlPlaintextHex: String = ""
    private(set) var logs: [DebugLogEntry] = []

    init(prefill: ACDeviceConfig? = nil) {
        connection = ACConnectionInput(prefill: prefill)
    }

    var canRun: Bool { !isBusy && connection.isValid }

    private func clearResult() {
        isAuthenticated = false
        lastState = nil
        ambientTemperature = nil
        stateBlockHex = ""
        controlPlaintextHex = ""
    }

    func authenticate() {
        runStep(name: "认证 (0x65)") { session in
            try await session.authenticate()
            self.isAuthenticated = true
            self.appendLog(step: "认证成功", message: "已获取会话密钥与 deviceID", isError: false)
        }
    }

    func readStateAndAmbient() {
        runStep(name: "读状态与室温 (0x6A)") { session in
            let state = try await session.refreshState()
            let ambient = try await session.refreshAmbient()

            self.isAuthenticated = true
            self.lastState = state
            self.ambientTemperature = ambient
            self.stateBlockHex = state.stateBlock().spacedHexString
            self.controlPlaintextHex = state.controlPlaintext().spacedHexString

            let modeName = ACMode(rawValue: state.mode)?.displayName ?? "未知(\(state.mode))"
            let fanName = FanSpeed(rawValue: state.fanSpeed)?.displayName ?? "未知(\(state.fanSpeed))"
            let ambientText = ambient.map { "\($0)°C" } ?? "未变化 / 无"
            let summary = """
            电源: \(state.power ? "开" : "关"), 设定: \(String(format: "%.1f", state.temperature))°C, 室温: \(ambientText), 模式: \(modeName), 风速: \(fanName), 屏显: \(state.display ? "开" : "关")
            23B 状态块: \(self.stateBlockHex)
            """
            self.appendLog(step: "读取成功", message: summary, isError: false)
        }
    }

    func setPower(_ on: Bool) {
        let label = on ? "开机 (0x6A)" : "关机 (0x6A)"
        runStep(name: label) { session in
            let updated = try await session.setPower(on)
            self.isAuthenticated = true
            self.lastState = updated
            self.stateBlockHex = updated.stateBlock().spacedHexString
            self.controlPlaintextHex = updated.controlPlaintext().spacedHexString
            self.appendLog(
                step: on ? "开机成功" : "关机成功",
                message: "当前电源状态: \(updated.power ? "开" : "关")，设定温度: \(String(format: "%.1f", updated.temperature))°C",
                isError: false
            )
        }
    }

    func resetSession() {
        runStep(name: "重置会话", sendsRequest: false) { session in
            await session.invalidateAuthentication()
            self.clearResult()
            self.appendLog(step: "重置会话", message: "已清除本地认证，下次操作将重新认证", isError: false)
        }
    }

    func clearLogs() {
        logs.removeAll()
    }

    private func runStep(
        name: String,
        sendsRequest: Bool = true,
        operation: @escaping (BroadlinkACSession) async throws -> Void
    ) {
        guard !isBusy else { return }

        let targetSession: BroadlinkACSession
        do {
            targetSession = try resolveSession()
        } catch {
            appendLog(step: name, message: BreezeErrorFormatter.describe(error), isError: true)
            return
        }

        isBusy = true
        if sendsRequest {
            appendLog(step: name, message: "发送请求至 \(connection.trimmedHost):\(connection.portText)", isError: false)
        }

        Task { [weak self] in
            guard let self else { return }
            defer { self.isBusy = false }
            do {
                try await operation(targetSession)
            } catch {
                self.appendLog(
                    step: "\(name) 失败",
                    message: BreezeErrorFormatter.describe(error),
                    isError: true
                )
            }
        }
    }

    private func resolveSession() throws -> BroadlinkACSession {
        guard !connection.trimmedHost.isEmpty, let port = connection.port else {
            throw BreezeError.timeout
        }
        return try ACSessionCenter.shared.session(
            name: "Debug",
            host: connection.trimmedHost,
            mac: MACAddress.parse(connection.macString),
            port: port
        )
    }

    private func appendLog(step: String, message: String, isError: Bool) {
        logs.insert(
            DebugLogEntry(timestamp: Date(), step: step, message: message, isError: isError),
            at: 0
        )
    }
}
