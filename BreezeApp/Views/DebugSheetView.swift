import BreezeCore
import SwiftUI

struct DebugSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: DebugSessionViewModel

    init(prefill: ACDeviceConfig? = nil) {
        _viewModel = State(initialValue: DebugSessionViewModel(prefill: prefill))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("目标设备") {
                    TextField("IP 地址（如：192.168.1.50）", text: $viewModel.host)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("MAC 地址（如：AA:BB:CC:DD:EE:FF）", text: $viewModel.macString)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    TextField("端口（默认 80）", text: $viewModel.portText)
                        .keyboardType(.numberPad)
                }

                Section("协议步骤") {
                    Button {
                        viewModel.authenticate()
                    } label: {
                        HStack {
                            Label("1. 认证 (0x65)", systemImage: "key")
                            Spacer()
                            if viewModel.isAuthenticated {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                    .disabled(!viewModel.canRun)

                    Button {
                        viewModel.readStateAndAmbient()
                    } label: {
                        Label("2. 读原始字节与室温 (0x6A)", systemImage: "doc.text.magnifyingglass")
                    }
                    .disabled(!viewModel.canRun)

                    HStack(spacing: 12) {
                        Button {
                            viewModel.setPower(true)
                        } label: {
                            Label("3. 开机", systemImage: "power")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!viewModel.canRun)

                        Button {
                            viewModel.setPower(false)
                        } label: {
                            Label("3. 关机", systemImage: "power")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .disabled(!viewModel.canRun)
                    }
                    .padding(.vertical, 4)

                    Button("重置会话", role: .destructive) {
                        viewModel.resetSession()
                    }
                    .disabled(!viewModel.canRun)
                }

                if viewModel.lastState != nil || viewModel.ambientTemperature != nil {
                    Section("当前读取结果") {
                        if let ambient = viewModel.ambientTemperature {
                            LabeledContent("室温", value: "\(ambient)°C")
                        }
                        if let state = viewModel.lastState {
                            LabeledContent("电源", value: state.power ? "开" : "关")
                            LabeledContent("设定温度", value: String(format: "%.1f°C", state.temperature))
                            LabeledContent(
                                "模式",
                                value: ACMode(rawValue: state.mode)?.displayName ?? "未知(\(state.mode))"
                            )
                            LabeledContent(
                                "风速",
                                value: FanSpeed(rawValue: state.fanSpeed)?.displayName ?? "未知(\(state.fanSpeed))"
                            )
                            LabeledContent("屏显", value: state.display ? "开" : "关")
                        }
                        if !viewModel.stateBlockHex.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("23B 状态块 (Hex)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(viewModel.stateBlockHex)
                                    .font(.caption2.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                        if !viewModel.controlPlaintextHex.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("32B 控制明文含内层校验 (Hex)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(viewModel.controlPlaintextHex)
                                    .font(.caption2.monospaced())
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }

                Section {
                    if viewModel.logs.isEmpty {
                        Text("暂无日志。请先输入 IP 与 MAC，再依次执行认证、读取和开关机。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(viewModel.logs) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(entry.step)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(entry.isError ? .red : .primary)
                                    Spacer()
                                    Text(entry.timestamp, style: .time)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                                Text(entry.message)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(entry.isError ? .red : .secondary)
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    HStack {
                        Text("执行日志")
                        Spacer()
                        if !viewModel.logs.isEmpty {
                            Button("清空") {
                                viewModel.clearLogs()
                            }
                            .font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("协议调试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
