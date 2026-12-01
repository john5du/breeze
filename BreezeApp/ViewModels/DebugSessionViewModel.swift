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
    var host: String
    var macString: String
    var portText: String

    private(set) var isBusy = false
    private(set) var isAuthenticated = false
    private(set) var lastState: ACState?
    private(set) var ambientTemperature: UInt8?
    private(set) var stateBlockHex: String = ""
    private(set) var controlPlaintextHex: String = ""
    private(set) var logs: [DebugLogEntry] = []

    private var session: BroadlinkACSession?
    private var sessionSignature: String?

    init(prefill: ACDeviceConfig? = nil) {
        self.host = prefill?.host ?? ""
        self.macString = prefill?.macString ?? ""
        self.portText = String(prefill?.port ?? Broadlink.defaultPort)
    }

    var canRun: Bool {
        !isBusy
            && !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (try? MACAddress.parse(macString)) != nil
            && parsedPort != nil
    }

    private var parsedPort: UInt16? {
        guard let value = UInt16(portText.trimmingCharacters(in: .whitespacesAndNewlines)), value > 0 else {
            return nil
        }
        return value
    }

    func authenticate() {
        runStep(name: "1. 认证 (0x65)") { session in
            try await session.authenticate()
            self.isAuthenticated = true
            self.appendLog(step: "认证成功", message: "已获取会话密钥与 deviceID", isError: false)
        }
    }

    func readStateAndAmbient() {
        runStep(name: "2. 读状态与室温 (0x6A)") { session in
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
        let label = on ? "3. 开机 (0x6A)" : "3. 关机 (0x6A)"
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
            self.isAuthenticated = false
            self.lastState = nil
            self.ambientTemperature = nil
            self.stateBlockHex = ""
            self.controlPlaintextHex = ""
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
            appendLog(step: name, message: "发送请求至 \(host.trimmingCharacters(in: .whitespacesAndNewlines)):\(portText)", isError: false)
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
        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty, let port = parsedPort else {
            throw BreezeError.timeout
        }
        let macData = try MACAddress.parse(macString)
        let signature = "\(trimmedHost)|\(port)|\(macData.spacedHexString)"
        if let existing = session, sessionSignature == signature {
            return existing
        }
        let created = try ACSessionCenter.shared.session(
            name: "Debug",
            host: trimmedHost,
            mac: macData,
            port: port
        )
        session = created
        sessionSignature = signature
        isAuthenticated = false
        return created
    }

    private func appendLog(step: String, message: String, isError: Bool) {
        logs.insert(
            DebugLogEntry(timestamp: Date(), step: step, message: message, isError: isError),
            at: 0
        )
    }
}
