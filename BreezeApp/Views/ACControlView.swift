import BreezeCore
import SwiftUI

struct ACControlView: View {
    private let config: ACDeviceConfig
    private let onEdit: () -> Void
    private let onOpenDebug: () -> Void
    private let onVisibilityChange: (Bool) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var temperatureSize = 62.0
    @State private var viewModel: ACControlViewModel
    @State private var showingOffTimer = false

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
        Group {
            if let state = viewModel.state {
                controls(state)
            } else if let error = viewModel.errorMessage, !viewModel.isRefreshing {
                ContentUnavailableView {
                    Label("无法读取空调状态", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button(action: viewModel.refreshNow) {
                        Label("重新连接", systemImage: "arrow.clockwise")
                            .font(.headline)
                            .frame(minWidth: 150, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    Button(action: onEdit) {
                        Text("编辑设备").font(.body).frame(minHeight: 44)
                    }
                }
                .controlSize(.large)
            } else {
                ProgressView("正在读取空调状态…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(BreezeBackground())
        .navigationTitle(config.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingOffTimer) {
            OffTimerSheet(viewModel: viewModel)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("刷新状态", systemImage: "arrow.clockwise", action: viewModel.refreshNow)
                        .disabled(viewModel.isRefreshing || viewModel.isWriteInFlight)
                    Button("编辑设备", systemImage: "pencil", action: onEdit)
                    Button("协议调试", systemImage: "wrench.and.screwdriver", action: onOpenDebug)
                } label: {
                    Label("设备操作", systemImage: "ellipsis")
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

    private func controls(_ state: ACState) -> some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 720 && typeSize < .xxLarge
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                              : AnyLayout(VStackLayout(spacing: 16))
            ScrollView {
                VStack(spacing: 16) {
                    layout {
                        VStack(spacing: 16) {
                            temperaturePanel(state)
                            modePanel
                            fanPanel(state)
                        }
                        .frame(maxWidth: .infinity)
                        VStack(spacing: 16) {
                            swingPanel
                            extrasPanel
                        }
                        .frame(maxWidth: .infinity)
                    }
                    Text("\(config.host):\(config.port)")
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                .frame(maxWidth: wide ? 960 : 560)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // 滚动到扫风或附加开关时，也要能看到写入失败的原因。
                if let error = viewModel.errorMessage {
                    errorBanner(error)
                        .frame(maxWidth: wide ? 960 : 560)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
            }
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                if let date = viewModel.lastUpdated {
                    Text("上次更新 \(date, style: .time)")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.subheadline)
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
    }

    private var activity: String? {
        if viewModel.hasPendingTemperatureWrite { return "正在调温…" }
        if viewModel.isWriting { return "正在应用设置…" }
        if viewModel.isRefreshing { return "正在同步…" }
        return nil
    }

    private func temperaturePanel(_ state: ACState) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    if let activity {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text(activity)
                        }
                        .font(.headline)
                    } else if state.power, let mode = viewModel.currentMode {
                        Label("运行中 · \(mode.displayName)", systemImage: mode.symbolName)
                            .font(.headline)
                            .foregroundStyle(Color.breezeBlue)
                    } else {
                        Text(state.power ? "运行中" : "已关机")
                            .font(.headline)
                    }
                    Text(viewModel.ambientTemperature.map { "室温 \($0)°C" } ?? "暂无室温")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button { viewModel.setPower(!state.power) } label: {
                    Image(systemName: "power")
                        .font(.title2.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .foregroundStyle(state.power ? Color(.systemBackground) : Color.breezeBlue)
                        .frame(width: 52, height: 52)
                        .background(state.power ? Color.breezeBlue : Color.breezeBlue.opacity(0.12), in: Circle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(state.power ? "关闭空调" : "开启空调")
                .disabled(viewModel.isWriting)
            }

            temperatureControls
                .padding(.vertical, 10)

            Divider()
            timerRow(state)
        }
        .padding(.top, 4)
        .padding(.horizontal, 4)
        .breezePanel()
    }

    private var temperatureControls: some View {
        let temperature = viewModel.displayedTemperature
        let stacked = typeSize.isAccessibilitySize
        return VStack(spacing: 4) {
            Text("设定温度")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            let value = HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(String(format: "%.1f", temperature))
                    .font(.system(size: temperatureSize, weight: .semibold, design: .rounded))
                Text("°C")
                    .font(.title2.weight(.medium))
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("设定温度 \(temperature.formatted()) 摄氏度")

            if stacked { value }
            HStack(spacing: stacked ? 32 : 8) {
                AdjustmentButton(increment: false, label: "降低 0.5 摄氏度") {
                    viewModel.adjustTemperature(by: -ACControlViewModel.temperatureStep)
                }
                .disabled(temperature <= ACState.temperatureMin)
                if !stacked { value }
                AdjustmentButton(increment: true, label: "升高 0.5 摄氏度") {
                    viewModel.adjustTemperature(by: ACControlViewModel.temperatureStep)
                }
                .disabled(temperature >= ACState.temperatureMax)
            }
        }
    }

    private func timerRow(_ state: ACState) -> some View {
        Button { showingOffTimer = true } label: {
            HStack {
                let layout = typeSize > .large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                               : AnyLayout(HStackLayout())
                layout {
                    Label("延时关机", systemImage: "timer")
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !state.power {
                        Text("开机后可用").foregroundStyle(.secondary)
                    } else if state.offTimer.isEnabled {
                        Text(state.offTimer.durationMinutes == 0 ? "已启用" : "已设 \(ACOffTimer.label(for: state.offTimer.durationMinutes))")
                    } else {
                        Text("设置")
                    }
                }
                if state.power {
                    Image(systemName: "chevron.right").font(.caption.bold())
                }
            }
            .font(.callout)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!state.power || viewModel.isWriteInFlight)
    }

    private var modePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("模式").font(.headline)
            choices(columns: 5) {
                ForEach(ACMode.allChoices, id: \.rawValue) { mode in
                    Button { viewModel.setMode(mode) } label: {
                        VStack(spacing: 7) {
                            Image(systemName: mode.symbolName)
                                .font(.title3)
                                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                                .frame(minHeight: 26)
                            Text(mode.displayName)
                                .font(.subheadline)
                        }
                        .padding(.vertical, 6)
                    }
                    .choiceStyle(selected: viewModel.currentMode == mode)
                }
            }
        }
        .breezePanel()
    }

    private func fanPanel(_ state: ACState) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("风速").font(.headline)
            choices(columns: 4) {
                ForEach(FanSpeed.selectableChoices, id: \.rawValue) { speed in
                    Button(speed.displayName) { viewModel.setFanSpeed(speed) }
                        .choiceStyle(selected: viewModel.currentFanSpeed == speed && !state.turbo && !state.mute)
                }
            }
            choices(columns: 2) {
                Button("强力", systemImage: "bolt.fill") { viewModel.setTurbo(!state.turbo) }
                    .choiceStyle(selected: state.turbo)
                Button("静音", systemImage: "speaker.slash.fill") { viewModel.setMute(!state.mute) }
                    .choiceStyle(selected: state.mute)
            }
        }
        .breezePanel()
    }

    private func choices(columns: Int, @ViewBuilder content: () -> some View) -> some View {
        let count = typeSize >= .accessibility3 ? 1 : (typeSize >= .xxLarge ? 2 : columns)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: count),
                         spacing: 8, content: content)
    }

    private var swingPanel: some View {
        VStack(spacing: 0) {
            swingMenu("上下扫风", icon: "arrow.up.and.down", current: viewModel.currentVertical?.displayName) {
                ForEach(VerticalFixation.allChoices, id: \.rawValue) { option in
                    swingOption(option.displayName, selected: viewModel.currentVertical == option) {
                        viewModel.setVertical(option)
                    }
                }
            }
            Divider()
            swingMenu("左右扫风", icon: "arrow.left.and.right", current: viewModel.currentHorizontal?.displayName) {
                ForEach(HorizontalFixation.allChoices, id: \.rawValue) { option in
                    swingOption(option.displayName, selected: viewModel.currentHorizontal == option) {
                        viewModel.setHorizontal(option)
                    }
                }
            }
        }
        .breezePanel()
    }

    private func swingMenu(_ title: String, icon: String, current: String?, @ViewBuilder options: () -> some View) -> some View {
        Menu(content: options) {
            HStack {
                let layout = typeSize > .large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                               : AnyLayout(HStackLayout())
                layout {
                    Label(title, systemImage: icon)
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(current ?? "未知")
                }
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
            }
            .padding(.vertical, typeSize > .large ? 10 : 0)
            .frame(minHeight: 50)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityValue(current ?? "未知")
    }

    private func swingOption(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if selected { Label(title, systemImage: "checkmark") }
            else { Text(title) }
        }
    }

    private var extrasPanel: some View {
        VStack(spacing: 0) {
            feature("屏显", icon: "display", key: \.display, set: viewModel.setDisplay)
            Divider()
            feature("睡眠", icon: "moon", key: \.sleep, set: viewModel.setSleep)
            Divider()
            feature("健康", icon: "heart", key: \.health, set: viewModel.setHealth)
            Divider()
            feature("自清洁", icon: "sparkles", key: \.clean, set: viewModel.setClean)
            Divider()
            feature("防霉", icon: "leaf", key: \.mildew, set: viewModel.setMildew)
        }
        .breezePanel()
    }

    private func feature(_ title: String, icon: String, key: KeyPath<ACState, Bool>, set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { viewModel.state?[keyPath: key] ?? false }, set: set)) {
            Label(title, systemImage: icon)
        }
        .frame(minHeight: 52)
    }
}

private extension View {
    func choiceStyle(selected: Bool) -> some View {
        buttonStyle(ChoiceStyle(selected: selected))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ChoiceStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13)
        configuration.label
            .font(.callout)
            .fontWeight(selected ? .semibold : .regular)
            .foregroundStyle(selected ? Color.breezeBlue : .primary)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(selected ? Color.breezeBlue.opacity(0.10) : Color(.quaternarySystemFill), in: shape)
            .overlay {
                if selected { shape.strokeBorder(Color.breezeBlue, lineWidth: 1.5) }
            }
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
