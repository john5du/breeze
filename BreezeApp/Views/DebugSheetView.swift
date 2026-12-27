import BreezeCore
import SwiftUI

struct DebugSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var viewModel: DebugSessionViewModel

    init(prefill: ACDeviceConfig? = nil) {
        _viewModel = State(initialValue: DebugSessionViewModel(prefill: prefill))
    }

    var body: some View {
        NavigationStack {
            ConnectionForm(connection: $viewModel.connection, isBusy: viewModel.isBusy) {
                actions
                if viewModel.lastState != nil || viewModel.ambientTemperature != nil {
                    results
                }
                logSection
            }
            .navigationTitle("协议调试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .tint(.breezeBlue)
    }

    private var actions: some View {
        Section {
            requestButton("认证", icon: "key", code: "0x65", action: viewModel.authenticate)
            requestButton("读取状态与室温", icon: "doc.text.magnifyingglass", code: "0x6A",
                          action: viewModel.readStateAndAmbient)

            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Button { viewModel.setPower(true) } label: {
                    Label("开机", systemImage: "power").frame(maxWidth: .infinity, minHeight: 30)
                }
                Button { viewModel.setPower(false) } label: {
                    Label("关机", systemImage: "power")
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .foregroundStyle(viewModel.canRun ? Color.red : .secondary)
                }
                .tint(.red)
            }
            .buttonStyle(.bordered)

            Button(role: .destructive, action: viewModel.resetSession) {
                Label("重置会话", systemImage: "arrow.counterclockwise")
                    .foregroundStyle(viewModel.canRun ? Color.red : .secondary)
            }
        } header: {
            HStack {
                Text("协议操作")
                Spacer()
                if viewModel.isBusy {
                    ProgressView().controlSize(.small)
                    Text("正在处理…")
                } else if viewModel.isAuthenticated {
                    Label("已认证", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
        }
        .disabled(!viewModel.canRun)
        .tint(viewModel.canRun ? Color.breezeBlue : .secondary)
    }

    private func requestButton(_ title: String, icon: String, code: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text(code)
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private var results: some View {
        Section("最近状态") {
            if let ambient = viewModel.ambientTemperature {
                LabeledContent("室温", value: "\(ambient)°C")
            }
            if let state = viewModel.lastState {
                LabeledContent("电源", value: state.power ? "开" : "关")
                LabeledContent("设定温度", value: String(format: "%.1f°C", state.temperature))
                LabeledContent("模式", value: ACMode(rawValue: state.mode)?.displayName ?? "未知 (\(state.mode))")
                LabeledContent("风速", value: FanSpeed(rawValue: state.fanSpeed)?.displayName ?? "未知 (\(state.fanSpeed))")
                LabeledContent("屏显", value: state.display ? "开" : "关")
            }
        }
        Section("十六进制数据") {
            hexBlock("状态块 · 23 字节", hex: viewModel.stateBlockHex)
            hexBlock("控制明文 · 32 字节（含内层校验）", hex: viewModel.controlPlaintextHex)
        }
    }

    private func hexBlock(_ title: String, hex: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.medium))
            Text(hex)
                .font(.footnote.monospaced())
                .lineSpacing(4)
                .textSelection(.enabled)
        }
        .padding(.vertical, 4)
    }

    private var logSection: some View {
        Section {
            if viewModel.logs.isEmpty {
                Text("执行协议操作后，请求和结果会显示在这里。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.logs) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            if entry.isError {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                            }
                            Text(entry.step)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(entry.timestamp, format: .dateTime.hour().minute().second())
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Text(entry.message)
                            .font(.footnote.monospaced())
                            .foregroundStyle(entry.isError ? .primary : .secondary)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 4)
                }
            }
        } header: {
            HStack {
                Text("执行日志")
                Spacer()
                if !viewModel.logs.isEmpty {
                    Button("清空", action: viewModel.clearLogs)
                        .accessibilityLabel("清空执行日志")
                        .frame(minHeight: 44)
                }
            }
        }
    }
}
