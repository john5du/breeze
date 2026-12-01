import BreezeCore
import SwiftUI

struct ACControlView: View {
    private let config: ACDeviceConfig
    private let onEdit: () -> Void
    private let onOpenDebug: () -> Void
    private let onVisibilityChange: (Bool) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: ACControlViewModel

    init(
        config: ACDeviceConfig,
        onEdit: @escaping () -> Void,
        onOpenDebug: @escaping () -> Void,
        onVisibilityChange: @escaping (Bool) -> Void = { _ in }
    ) {
        self.config = config
        self.onEdit = onEdit
        self.onOpenDebug = onOpenDebug
        self.onVisibilityChange = onVisibilityChange
        _viewModel = State(initialValue: ACControlViewModel(config: config))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                statusHeaderCard
                if let error = viewModel.errorMessage {
                    errorBanner(error)
                }
                temperatureCard
                powerAndModeCard
                fanSpeedCard
                swingCard
                displayAndExtrasCard
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(config.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    viewModel.refreshNow()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(viewModel.isRefreshing)

                Button {
                    onEdit()
                } label: {
                    Image(systemName: "pencil")
                }

                Button {
                    onOpenDebug()
                } label: {
                    Image(systemName: "wrench.and.screwdriver")
                }
            }
        }
        .onAppear {
            onVisibilityChange(true)
        }
        .task(id: scenePhase) {
            guard !Task.isCancelled else { return }
            if scenePhase == .active {
                viewModel.startPolling()
            } else {
                viewModel.pausePolling()
            }
        }
        .onChange(of: config) { _, newConfig in
            viewModel.stopPolling()
            viewModel = ACControlViewModel(config: newConfig)
            if scenePhase == .active {
                viewModel.startPolling()
            }
        }
        .onDisappear {
            onVisibilityChange(false)
            viewModel.stopPolling()
        }
    }

    private var statusHeaderCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("当前室温")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let ambient = viewModel.ambientTemperature {
                    Text("\(ambient)°C")
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                } else {
                    Text("--°C")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    if viewModel.isRefreshing || viewModel.isWriting {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(statusBadgeText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(viewModel.state?.power == true ? .green : .secondary)
                }
                Text("\(viewModel.config.host):\(viewModel.config.port)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var statusBadgeText: String {
        if viewModel.hasPendingTemperatureWrite {
            return "等待调温防抖..."
        }
        if viewModel.isWriting {
            return "正在写入..."
        }
        if viewModel.isRefreshing {
            return "正在同步..."
        }
        if let state = viewModel.state {
            return state.power ? "运行中" : "已关机"
        }
        return "未同步"
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private var temperatureCard: some View {
        VStack(spacing: 16) {
            Text("设定温度")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            HStack(spacing: 28) {
                Button {
                    viewModel.adjustTemperature(by: -ACControlViewModel.temperatureStep)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 44))
                }
                .disabled(viewModel.displayedTemperature <= ACState.temperatureMin)

                Text(String(format: "%.1f°C", viewModel.displayedTemperature))
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: 148)

                Button {
                    viewModel.adjustTemperature(by: ACControlViewModel.temperatureStep)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 44))
                }
                .disabled(viewModel.displayedTemperature >= ACState.temperatureMax)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var powerAndModeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            let isPowerOn = viewModel.state?.power ?? false
            Button {
                viewModel.setPower(!isPowerOn)
            } label: {
                Label(isPowerOn ? "关闭空调" : "开启空调", systemImage: "power")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(isPowerOn ? .red : .accentColor)

            Text("模式")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(ACMode.allChoices, id: \.rawValue) { mode in
                    let selected = viewModel.currentMode == mode
                    Button {
                        viewModel.setMode(mode)
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: mode.symbolName)
                                .font(.body.weight(.medium))
                            Text(mode.displayName)
                                .font(.caption.weight(selected ? .semibold : .regular))
                        }
                        .foregroundStyle(selected ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            selected ? Color.accentColor : Color(.tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var fanSpeedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("风速")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(FanSpeed.selectableChoices, id: \.rawValue) { speed in
                    let selected = viewModel.currentFanSpeed == speed
                        && viewModel.state?.turbo != true
                        && viewModel.state?.mute != true
                    Button {
                        viewModel.setFanSpeed(speed)
                    } label: {
                        Text(speed.displayName)
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? .white : .primary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(
                                selected ? Color.accentColor : Color(.tertiarySystemFill),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 10) {
                let isTurbo = viewModel.state?.turbo ?? false
                Button {
                    viewModel.setTurbo(!isTurbo)
                } label: {
                    Label("强力", systemImage: "bolt.fill")
                        .font(.subheadline.weight(isTurbo ? .semibold : .regular))
                        .foregroundStyle(isTurbo ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            isTurbo ? Color.accentColor : Color(.tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                }
                .buttonStyle(.plain)

                let isMute = viewModel.state?.mute ?? false
                Button {
                    viewModel.setMute(!isMute)
                } label: {
                    Label("静音", systemImage: "speaker.slash.fill")
                        .font(.subheadline.weight(isMute ? .semibold : .regular))
                        .foregroundStyle(isMute ? .white : .primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            isMute ? Color.accentColor : Color(.tertiarySystemFill),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var swingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("扫风")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            HStack {
                Text("上下扫风")
                Spacer()
                Menu {
                    ForEach(VerticalFixation.allChoices, id: \.rawValue) { option in
                        Button(option.displayName) {
                            viewModel.setVertical(option)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(viewModel.currentVertical?.displayName ?? "未知")
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                    }
                }
            }

            Divider()

            HStack {
                Text("左右扫风")
                Spacer()
                Menu {
                    ForEach(HorizontalFixation.allChoices, id: \.rawValue) { option in
                        Button(option.displayName) {
                            viewModel.setHorizontal(option)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(viewModel.currentHorizontal?.displayName ?? "未知")
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                    }
                }
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var displayAndExtrasCard: some View {
        VStack(spacing: 0) {
            Toggle("屏显", isOn: Binding(
                get: { viewModel.state?.display ?? false },
                set: { viewModel.setDisplay($0) }
            ))
            .padding(.vertical, 8)

            Divider()

            Toggle("睡眠", isOn: Binding(
                get: { viewModel.state?.sleep ?? false },
                set: { viewModel.setSleep($0) }
            ))
            .padding(.vertical, 8)

            Divider()

            Toggle("健康", isOn: Binding(
                get: { viewModel.state?.health ?? false },
                set: { viewModel.setHealth($0) }
            ))
            .padding(.vertical, 8)

            Divider()

            Toggle("自清洁", isOn: Binding(
                get: { viewModel.state?.clean ?? false },
                set: { viewModel.setClean($0) }
            ))
            .padding(.vertical, 8)

            Divider()

            Toggle("防霉", isOn: Binding(
                get: { viewModel.state?.mildew ?? false },
                set: { viewModel.setMildew($0) }
            ))
            .padding(.vertical, 8)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
