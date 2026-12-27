import BreezeCore
import SwiftUI

struct ContentView: View {
    let store: DeviceStore

    @Environment(\.scenePhase) private var scenePhase
    @State private var listViewModel = DeviceListViewModel()
    @State private var showingAddSheet = false
    @State private var editingDevice: ACDeviceConfig?
    @State private var deletingDevice: ACDeviceConfig?
    @State private var showingDebugSheet = false
    @State private var debugPrefill: ACDeviceConfig?
    /// 列表还在屏上时才轮询。控制页和调试 sheet 会把它停掉，避免和写入抢同一条会话。
    @State private var listOnScreen = false
    @State private var controlOnScreen = false
    @State private var editMode: EditMode = .inactive

    var body: some View {
        NavigationStack {
            Group {
                if store.devices.isEmpty {
                    emptyStateView
                } else {
                    deviceListView
                }
            }
            .background(BreezeBackground())
            .navigationTitle("Breeze")
            .navigationDestination(for: UUID.self) { id in
                if let device = store.devices.first(where: { $0.id == id }) {
                    ACControlView(
                        config: device,
                        onEdit: { editingDevice = device },
                        onOpenDebug: { openDebug(device) },
                        onVisibilityChange: { isVisible in
                            controlOnScreen = isVisible
                            syncListPolling()
                        }
                    )
                }
            }
            .toolbar {
                if !store.devices.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { openDebug(store.devices.first) } label: {
                            Label("协议调试", systemImage: "wrench.and.screwdriver")
                        }
                    }
                    if store.devices.count > 1 {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(editMode.isEditing ? "完成" : "排序") {
                                withAnimation {
                                    editMode = editMode.isEditing ? .inactive : .active
                                }
                            }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showingAddSheet = true } label: {
                            Label("添加设备", systemImage: "plus")
                        }
                        .disabled(editMode.isEditing)
                    }
                }
            }
            .environment(\.editMode, $editMode)
        }
        .tint(.breezeBlue)
        .sheet(isPresented: $showingAddSheet) {
            DeviceFormSheet(onSave: store.add)
        }
        .sheet(item: $editingDevice) { device in
            DeviceFormSheet(existing: device, onSave: store.update)
        }
        .sheet(isPresented: $showingDebugSheet) {
            DebugSheetView(prefill: debugPrefill)
        }
        .alert("删除设备？", isPresented: Binding(
            get: { deletingDevice != nil },
            set: { if !$0 { deletingDevice = nil } }
        ), presenting: deletingDevice) { device in
            Button("删除", role: .destructive) { store.delete(id: device.id) }
            Button("取消", role: .cancel) {}
        } message: { device in
            Text("将从 Breeze 移除“\(device.name)”。关联的快捷指令将无法再控制这台空调。")
        }
        .onChange(of: scenePhase) { _, _ in syncListPolling() }
        .onChange(of: showingDebugSheet) { _, _ in syncListPolling() }
        .onChange(of: store.devices) { _, newDevices in
            if newDevices.count < 2 { editMode = .inactive }
            listViewModel.updateDevices(newDevices)
        }
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 0) {
                AirConditionerIllustration()
                    .padding(.bottom, 24)
                Text("还没有空调设备")
                    .font(.title2.bold())
                Text("让手机和空调连接同一局域网，准备好空调的 IP 和 MAC 地址。")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .lineSpacing(4)
                    .padding(.top, 10)
                    .padding(.bottom, 28)

                Button { showingAddSheet = true } label: {
                    Label("添加设备", systemImage: "plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 26)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(.breezeBlue)
                Button { openDebug(nil) } label: {
                    Label("协议调试", systemImage: "wrench.and.screwdriver")
                        .font(.subheadline.weight(.medium))
                        .frame(minHeight: 44)
                }
                .padding(.top, 8)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 300)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center)
    }

    private var deviceListView: some View {
        List {
            Section("我的空调") {
                ForEach(store.devices) { device in
                    NavigationLink(value: device.id) {
                        DeviceRow(device: device, status: listViewModel.status(for: device.id))
                    }
                    .moveDisabled(store.devices.count < 2)
                    .contextMenu {
                        Button("编辑设备", systemImage: "pencil") { editingDevice = device }
                        Button("协议调试", systemImage: "wrench.and.screwdriver") { openDebug(device) }
                        Button("删除设备", systemImage: "trash", role: .destructive) { deletingDevice = device }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("删除", systemImage: "trash", role: .destructive) { deletingDevice = device }
                            .tint(.red)
                        Button("编辑", systemImage: "pencil") { editingDevice = device }
                            .tint(.breezeBlue)
                    }
                }
                .onMove(perform: store.move)
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable {
            await listViewModel.refreshAll(devices: store.devices)
        }
        .onAppear {
            listOnScreen = true
            syncListPolling()
        }
        .onDisappear {
            listOnScreen = false
            syncListPolling()
        }
    }

    private func openDebug(_ device: ACDeviceConfig?) {
        debugPrefill = device
        showingDebugSheet = true
    }

    /// 控制页或调试页打开时停掉列表轮询。写入和 `0x65` 不能和列表查询叠在同一条会话上。
    private func syncListPolling() {
        if scenePhase == .active && listOnScreen && !controlOnScreen && !showingDebugSheet {
            listViewModel.start(devices: store.devices)
        } else {
            listViewModel.stop()
        }
    }
}

private struct DeviceRow: View {
    let device: ACDeviceConfig
    let status: DeviceRowStatus?

    @Environment(\.dynamicTypeSize) private var typeSize

    private var isLoading: Bool { status?.isLoading == true && status?.state == nil }
    private var state: ACState? { status?.hasError == true ? nil : status?.state }
    private var isOn: Bool { state?.power == true }
    private var mode: ACMode? { state.flatMap { ACMode(rawValue: $0.mode) } }

    private var subtitle: String {
        if isLoading { return "正在同步…" }
        if status?.hasError == true { return "离线" }
        guard let state else { return "未同步" }
        let power: String
        if !state.power {
            power = "已关机"
        } else if let mode {
            power = mode == .auto ? "自动运行" : "\(mode.displayName)中"
        } else {
            power = "运行中"
        }
        guard let ambient = status?.ambientTemperature else { return power }
        return "\(power) · 室温\u{00A0}\(ambient)°C"
    }

    var body: some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                Group {
                    if isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: symbol)
                            .font(.title2)
                            .foregroundStyle(isOn ? Color.breezeBlue : .secondary)
                    }
                }
                .frame(width: 46, height: 46)
                .background(isOn ? Color.breezeBlue.opacity(0.10) : Color(.tertiarySystemFill), in: Circle())
                .accessibilityHidden(true)
            }

            let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                VStack(alignment: .leading, spacing: 5) {
                    Text(device.name)
                        .font(.headline)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if let state, state.power {
                    VStack(alignment: typeSize >= .xxLarge ? .leading : .trailing, spacing: 2) {
                        Text("设定")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.1f°C", state.temperature))
                            .font(.system(.title3, design: .rounded, weight: .semibold))
                            .foregroundStyle(Color.breezeBlue)
                            .monospacedDigit()
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                    }
                    .layoutPriority(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("设定温度 \(state.temperature.formatted()) 摄氏度")
                }
            }
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        if status?.hasError == true { return "wifi.slash" }
        if isOn, let mode { return mode.symbolName }
        return "air.conditioner.horizontal"
    }
}

/// A small indoor unit with three streams of air, drawn at the empty state's display size.
private struct AirConditionerIllustration: View {
    var body: some View {
        VStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 17)
                .fill(LinearGradient(colors: [.white, .init(red: 0.85, green: 0.92, blue: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 174, height: 66)
                .overlay(alignment: .bottom) {
                    Capsule()
                        .fill(.blue.opacity(0.45))
                        .frame(width: 146, height: 6)
                        .padding(.bottom, 9)
                }
                .overlay {
                    Image(systemName: "wind")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(.blue)
                        .offset(y: -6)
                }
                .shadow(color: .blue.opacity(0.20), radius: 18, y: 10)
            HStack(spacing: 19) {
                ForEach(-1...1, id: \.self) { index in
                    Capsule()
                        .fill(LinearGradient(colors: [.cyan, .blue.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 4, height: index == 0 ? 46 : 34)
                        .rotationEffect(.degrees(Double(index) * -14), anchor: .top)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
