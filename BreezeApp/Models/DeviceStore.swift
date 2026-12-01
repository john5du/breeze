import Foundation
import Observation

@MainActor
@Observable
final class DeviceStore {
    private static let storageKey = "breeze.saved_devices.v1"

    private let defaults: UserDefaults
    private(set) var devices: [ACDeviceConfig] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    func add(_ config: ACDeviceConfig) {
        var sanitized = config
        sanitized.name = config.name.trimmingCharacters(in: .whitespacesAndNewlines)
        sanitized.host = config.host.trimmingCharacters(in: .whitespacesAndNewlines)
        sanitized.macString = ACDeviceConfig.normalizeMAC(config.macString)
        devices.append(sanitized)
        save()
    }

    func update(_ config: ACDeviceConfig) {
        guard let index = devices.firstIndex(where: { $0.id == config.id }) else { return }
        var sanitized = config
        sanitized.name = config.name.trimmingCharacters(in: .whitespacesAndNewlines)
        sanitized.host = config.host.trimmingCharacters(in: .whitespacesAndNewlines)
        sanitized.macString = ACDeviceConfig.normalizeMAC(config.macString)
        devices[index] = sanitized
        save()
    }

    func delete(id: UUID) {
        devices.removeAll { $0.id == id }
        save()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where devices.indices.contains(index) {
            devices.remove(at: index)
        }
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.storageKey) else { return }
        do {
            devices = try JSONDecoder().decode([ACDeviceConfig].self, from: data)
        } catch {
            devices = []
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(devices)
            defaults.set(data, forKey: Self.storageKey)
        } catch {
            // 持久化编码失败时忽略，避免阻塞主线程 UI。
        }
    }
}
