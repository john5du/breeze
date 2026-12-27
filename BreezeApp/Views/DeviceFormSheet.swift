import BreezeCore
import SwiftUI

struct DeviceFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let existingID: UUID?
    private let onSave: (ACDeviceConfig) -> Void
    @State private var name: String
    @State private var connection: ACConnectionInput

    init(existing: ACDeviceConfig? = nil, onSave: @escaping (ACDeviceConfig) -> Void) {
        existingID = existing?.id
        self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _connection = State(initialValue: ACConnectionInput(prefill: existing))
    }

    var body: some View {
        NavigationStack {
            ConnectionForm(connection: $connection, name: $name) { EmptyView() }
                .navigationTitle(existingID == nil ? "添加设备" : "编辑设备")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            guard let port = connection.port else { return }
                            onSave(ACDeviceConfig(
                                id: existingID ?? UUID(),
                                name: name,
                                host: connection.trimmedHost,
                                macString: connection.macString,
                                port: port
                            ))
                            dismiss()
                        }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !connection.isValid)
                    }
                }
        }
        .tint(.breezeBlue)
    }
}

struct ConnectionForm<Content: View>: View {
    @Binding var connection: ACConnectionInput
    var name: Binding<String>?
    var isBusy = false
    @ViewBuilder let content: Content

    private enum Field { case name, host, mac, port }
    @FocusState private var focus: Field?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Form {
            fields.disabled(isBusy)
            content
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let focus {
                HStack {
                    if focus != .port {
                        Button("下一项") {
                            switch focus {
                            case .name: self.focus = .host
                            case .host: self.focus = .mac
                            case .mac: self.focus = .port
                            case .port: break
                            }
                        }
                    }
                    Spacer()
                    Button("收起键盘") { self.focus = nil }
                        .fontWeight(.medium)
                }
                .font(.callout)
                .buttonStyle(.borderless)
                .padding(.horizontal, 20)
                .frame(minHeight: 46)
                .background(.bar)
            }
        }
    }

    @ViewBuilder
    private var fields: some View {
        if let name {
            Section("设备信息") {
                input("名称", prompt: "客厅空调", text: name, field: .name)
                    .submitLabel(.next)
                    .onSubmit { focus = .host }
            }
        }
        Section {
            input("局域网 IP", prompt: "192.168.1.50", text: $connection.host, field: .host)
                .keyboardType(.numbersAndPunctuation)
                .submitLabel(.next)
                .onSubmit { focus = .mac }
            VStack(alignment: .leading, spacing: 6) {
                input("MAC 地址", prompt: "AA:BB:CC:DD:EE:FF", text: $connection.macString, field: .mac)
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.characters)
                    .submitLabel(.next)
                    .onSubmit { focus = .port }
                if !connection.macString.isEmpty && !connection.isMACValid && focus != .mac {
                    warning("MAC 地址应为 12 位十六进制字符")
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                input("UDP 端口", prompt: String(Broadlink.defaultPort), text: $connection.portText, field: .port)
                    .keyboardType(.numberPad)
                if connection.port == nil {
                    warning("请输入 1 至 65535 之间的端口号")
                }
            }
        } header: {
            Text(name == nil ? "目标设备" : "局域网连接")
        } footer: {
            if name != nil {
                Text("在路由器的设备列表中查找 IP 和 MAC 地址。按原顺序输入 MAC 地址，可用冒号或连字符分隔。")
            }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }

    private func input(_ label: String, prompt: String, text: Binding<String>, field: Field) -> some View {
        let stacked = typeSize > .large
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout())
        return layout {
            Text(label)
                .font(stacked ? .subheadline.weight(.medium) : .body)
                .fixedSize(horizontal: !stacked, vertical: true)
                .accessibilityHidden(true)
            TextField(label, text: text, prompt: Text(prompt), axis: stacked ? .vertical : .horizontal)
                .accessibilityLabel(label)
                .font(field == .name ? .body : .system(.callout, design: .monospaced))
                .dynamicTypeSize(...(field == .mac ? DynamicTypeSize.accessibility1 : .accessibility5))
                .multilineTextAlignment(stacked ? .leading : .trailing)
                .focused($focus, equals: field)
        }
        .frame(minHeight: 30)
        .contentShape(Rectangle())
        .onTapGesture { focus = field }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.circle")
            .font(.footnote)
            .foregroundStyle(.red)
            .labelStyle(.titleAndIcon)
    }
}
