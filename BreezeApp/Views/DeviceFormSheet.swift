import BreezeCore
import SwiftUI

struct DeviceFormSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let existingID: UUID?
    private let onSave: (ACDeviceConfig) -> Void

    @State private var name: String
    @State private var host: String
    @State private var macString: String
    @State private var portText: String

    init(existing: ACDeviceConfig? = nil, onSave: @escaping (ACDeviceConfig) -> Void) {
        self.existingID = existing?.id
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _host = State(initialValue: existing?.host ?? "")
        _macString = State(initialValue: existing?.macString ?? "")
        _portText = State(initialValue: String(existing?.port ?? Broadlink.defaultPort))
    }

    private var isMACValid: Bool {
        (try? MACAddress.parse(macString)) != nil
    }

    private var parsedPort: UInt16? {
        guard let port = UInt16(portText.trimmingCharacters(in: .whitespacesAndNewlines)), port > 0 else {
            return nil
        }
        return port
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && isMACValid
            && parsedPort != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("设备信息") {
                    TextField("名称（如：客厅空调）", text: $name)
                    TextField("局域网 IP（如：192.168.1.50）", text: $host)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("MAC 地址（如：AA:BB:CC:DD:EE:FF）", text: $macString)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("UDP 端口（默认 80）", text: $portText)
                        .keyboardType(.numberPad)
                }

                Section {
                    Text("配置文件中的 MAC 地址请按路由器或设备标签上的原始顺序填写，无需反转字节。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if !macString.isEmpty && !isMACValid {
                        Text("MAC 地址格式无效：需要 12 位十六进制字符（可不带冒号，或用冒号/连字符分隔）。")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(existingID == nil ? "添加设备" : "编辑设备")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let port = parsedPort else { return }
                        let config = ACDeviceConfig(
                            id: existingID ?? UUID(),
                            name: name,
                            host: host,
                            macString: macString,
                            port: port
                        )
                        onSave(config)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
