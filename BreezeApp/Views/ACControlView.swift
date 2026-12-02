import BreezeCore
import SwiftUI

struct ACControlView: View {
    private let config: ACDeviceConfig
    private let onEdit: () -> Void
    private let onOpenDebug: () -> Void
    private let onVisibilityChange: (Bool) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: ACControlViewModel
    @State private var showingOffTimer = false
    @State private var offTimerSelection = 30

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
        .sheet(isPresented: $showingOffTimer) {
            offTimerSheet
        }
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

            offTimerRow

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

    private var activeOffTimer: ACOffTimer? {
        guard let state = viewModel.state, state.power, state.offTimer.isEnabled else { return nil }
        return state.offTimer
    }

    private var canSetOffTimer: Bool {
        viewModel.state?.power == true && !viewModel.isWriteInFlight
    }

    private var offTimerRow: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Label("延时关机", systemImage: "timer")
                if let timer = activeOffTimer {
                    Text(timer.durationMinutes == 0 ? "已启用" : "已设 \(Self.offTimerLabel(timer.durationMinutes))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            HStack {
                if activeOffTimer != nil {
                    Button("取消定时", role: .destructive) {
                        viewModel.cancelOffTimer()
                    }
                    .buttonStyle(.bordered)
                }
                Button(activeOffTimer == nil ? "设置" : "修改") {
                    let current = activeOffTimer?.durationMinutes ?? 30
                    offTimerSelection = ACOffTimer.supportedDelays.contains(current) ? current : 30
                    showingOffTimer = true
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(activeOffTimer == nil ? "设置延时关机" : "修改延时关机")
            }
            .disabled(!canSetOffTimer)
        }
    }

    private var offTimerSheet: some View {
        NavigationStack {
            ScrollView {
                OffTimerDial(minutes: $offTimerSelection, durationLabel: Self.offTimerLabel(offTimerSelection))
                    .frame(maxWidth: 300)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .disabled(!canSetOffTimer)
            }
            .navigationTitle("延时关机")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showingOffTimer = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("设定") {
                        showingOffTimer = false
                        viewModel.setOffTimer(minutes: offTimerSelection)
                    }
                    .disabled(!canSetOffTimer)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private static func offTimerLabel(_ minutes: Int) -> String {
        let (hours, remainder) = minutes.quotientAndRemainder(dividingBy: 60)
        if hours == 0 { return "\(remainder) 分钟" }
        if remainder == 0 { return "\(hours) 小时" }
        return "\(hours) 小时 \(remainder) 分钟"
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

private struct OffTimerDial: View {
    @Binding var minutes: Int
    let durationLabel: String

    @Environment(\.isEnabled) private var isEnabled
    @GestureState private var isDragging = false
    @State private var dragAngle: Double?

    private static let delays = ACOffTimer.supportedDelays
    private static let startAngle = 135.0
    private static let sweep = 270.0
    private let thumbSize: CGFloat = 30
    private let trackStyle = StrokeStyle(lineWidth: 12, lineCap: .round)

    private var selectedIndex: Int { Self.delays.firstIndex(of: minutes) ?? 0 }
    private var lastIndex: Int { Self.delays.count - 1 }
    private var progress: Double { Double(selectedIndex) / Double(lastIndex) }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = max(0, (min(size.width, size.height) - thumbSize) / 2)
            let thumbAngle = (Self.startAngle + progress * Self.sweep) * .pi / 180

            ZStack {
                ZStack {
                    Circle()
                        .trim(from: 0, to: Self.sweep / 360)
                        .stroke(.secondary.opacity(0.2), style: trackStyle)
                    Circle()
                        .trim(from: 0, to: progress * Self.sweep / 360)
                        .stroke(Color.accentColor, style: trackStyle)
                }
                .frame(width: 2 * radius, height: 2 * radius)
                .rotationEffect(.degrees(Self.startAngle))

                VStack(spacing: 4) {
                    Text(durationLabel)
                        .font(.title.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text("后关机")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(width: 1.5 * radius)

                Circle()
                    .fill(Color(.systemBackground))
                    .overlay { Circle().strokeBorder(Color.accentColor, lineWidth: 4) }
                    .frame(width: thumbSize, height: thumbSize)
                    .position(x: center.x + radius * cos(thumbAngle), y: center.y + radius * sin(thumbAngle))
            }
            .frame(width: size.width, height: size.height)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isDragging) { _, dragging, _ in dragging = true }
                    .onChanged { drag in
                        guard isEnabled else { return }
                        let x = drag.location.x - center.x
                        let y = drag.location.y - center.y
                        guard hypot(x, y) >= radius * 0.55 else { return }

                        let angle = Self.angleForDrag(x: x, y: y, previous: dragAngle)
                        dragAngle = angle
                        let fraction = min(max(angle, 0), Self.sweep) / Self.sweep
                        let index = Int((fraction * Double(lastIndex)).rounded())
                        minutes = Self.delays[index]
                    }
            )
            .onChange(of: isDragging) { _, dragging in
                if !dragging { dragAngle = nil }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .opacity(isEnabled ? 1 : 0.5)
        .sensoryFeedback(.selection, trigger: minutes)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("关机时长")
        .accessibilityValue(durationLabel)
        .accessibilityAdjustableAction { direction in
            guard isEnabled else { return }
            switch direction {
            case .increment:
                minutes = Self.delays[min(selectedIndex + 1, lastIndex)]
            case .decrement:
                minutes = Self.delays[max(selectedIndex - 1, 0)]
            @unknown default:
                break
            }
        }
    }

    private static func angleForDrag(x: CGFloat, y: CGFloat, previous: Double?) -> Double {
        let degrees = Double(atan2(y, x)) * 180 / .pi
        let offset = (degrees - startAngle + 360).truncatingRemainder(dividingBy: 360)
        if let previous {
            // 保持拖动角度连续，越过圆环缺口时仍停在同一端。
            return offset + 360 * ((previous - offset) / 360).rounded()
        }
        return offset > (sweep + 360) / 2 ? offset - 360 : offset
    }
}
