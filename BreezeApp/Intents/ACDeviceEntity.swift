import AppIntents
import Foundation

/// 快捷指令只保存稳定的 UUID 和展示信息，不保存地址或认证信息。
struct ACDeviceEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "空调")
    static let defaultQuery = ACDeviceQuery()

    let id: UUID
    let name: String
    let listPosition: Int?

    var displayRepresentation: DisplayRepresentation {
        if let listPosition {
            return DisplayRepresentation(title: "\(name)", subtitle: "Breeze 列表第 \(listPosition) 台")
        }
        return DisplayRepresentation(title: "\(name)")
    }
}

struct ACDeviceQuery: EntityStringQuery {
    let devices: @MainActor @Sendable () -> [ACDeviceConfig]

    init() {
        self.init { DeviceStore.shared.devices }
    }

    init(devices: @escaping @MainActor @Sendable () -> [ACDeviceConfig]) {
        self.devices = devices
    }

    @MainActor
    func suggestedEntities() async throws -> [ACDeviceEntity] {
        Self.choices(in: devices())
    }

    func entities(for identifiers: [UUID]) async throws -> [ACDeviceEntity] {
        let choices = try await suggestedEntities()
        return try identifiers.map { id in
            // 已绑定的设备被删后不能把参数当成未填写，进而误控仅剩的另一台。
            guard let device = choices.first(where: { $0.id == id }) else { throw ACIntentError.removed }
            return device
        }
    }

    func entities(matching string: String) async throws -> [ACDeviceEntity] {
        let choices = try await suggestedEntities()
        let name = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let exact = choices.filter { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
        if !exact.isEmpty { return exact }
        return choices.filter { $0.name.localizedCaseInsensitiveContains(name) }
    }

    private static func choices(in devices: [ACDeviceConfig]) -> [ACDeviceEntity] {
        let valid = devices.enumerated().filter { $0.element.isValid }
        let groups = Dictionary(grouping: valid) { $0.element.name.lowercased() }
        return valid.map { index, device in
            let duplicate = (groups[device.name.lowercased()]?.count ?? 0) > 1
            return ACDeviceEntity(id: device.id, name: device.name, listPosition: duplicate ? index + 1 : nil)
        }
    }
}

extension IntentParameter where Value == ACDeviceEntity? {
    @MainActor
    func resolveDevice(query: ACDeviceQuery = ACDeviceEntity.defaultQuery) async throws -> ACDeviceConfig {
        let target: ACDeviceEntity
        if let wrappedValue {
            target = wrappedValue
        } else {
            let choices = try await query.suggestedEntities()
            guard let first = choices.first else { throw ACIntentError.noDevices }
            if choices.count == 1 {
                target = first
            } else {
                target = try await requestDisambiguation(among: choices, dialog: "要控制哪台空调？")
            }
        }
        // 设备可能在选择期间改名、换地址或被删除，发包前重新按 ID 解析。
        guard let config = query.devices().first(where: { $0.id == target.id }),
              config.isValid else { throw ACIntentError.removed }
        return config
    }
}
