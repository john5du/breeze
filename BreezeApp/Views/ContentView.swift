import BreezeCore
import SwiftUI

struct ContentView: View {
    let store: DeviceStore

    @Environment(\.scenePhase) private var scenePhase
    @State private var listViewModel = DeviceListViewModel()
    @State private var showingAddSheet = false
    @State private var editingDevice: ACDeviceConfig?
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
            .navigationTitle("Breeze")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        debugPrefill = store.devices.first
                        showingDebugSheet = true
                    } label: {
                        Label("协议调试", systemImage: "wrench.and.screwdriver")
                    }
                }
                if store.devices.count > 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        EditButton()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("添加设备", systemImage: "plus")
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .sheet(isPresented: $showingAddSheet) {
                DeviceFormSheet { newConfig in
                    store.add(newConfig)
                }
            }
            .sheet(item: $editingDevice) { device in
                DeviceFormSheet(existing: device) { updated in
                    store.update(updated)
                }
            }
            .sheet(isPresented: $showingDebugSheet) {
                DebugSheetView(prefill: debugPrefill)
            }
        }
        .onChange(of: scenePhase) { _, _ in
            syncListPolling()
        }
    }

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label("还没有空调设备", systemImage: "air.conditioner.horizontal")
        } description: {
            Text("手动录入局域网空调的 IP、MAC 地址与名称即可开始控制，也可先用协议调试面板验证连接。")
        } actions: {
            Button("添加空调设备") {
                showingAddSheet = true
            }
            .buttonStyle(.borderedProminent)

            Button("打开协议调试") {
                debugPrefill = nil
                showingDebugSheet = true
            }
            .buttonStyle(.bordered)
        }
    }

    private var deviceListView: some View {
        List {
            Section("我的空调") {
                ForEach(store.devices) { device in
                    deviceLink(for: device)
                        .moveDisabled(store.devices.count < 2)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                store.delete(id: device.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }

                            Button {
                                editingDevice = device
                            } label: {
                                Label("编辑", systemImage: "pencil")
                            }
                            .tint(.blue)
                        }
                }
                .onMove(perform: store.move)
            }
        }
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
        .onChange(of: showingDebugSheet) { _, _ in
            syncListPolling()
        }
        .onChange(of: store.devices) { _, newDevices in
            if newDevices.count < 2, editMode == .active {
                editMode = .inactive
            }
            listViewModel.updateDevices(newDevices)
        }
    }

    /// 控制页或调试页打开时停掉列表轮询。写入和 `0x65` 不能和列表查询叠在同一条会话上。
    private func syncListPolling() {
        if scenePhase == .active && listOnScreen && !controlOnScreen && !showingDebugSheet {
            listViewModel.start(devices: store.devices)
        } else {
            listViewModel.stop()
        }
    }

    private func deviceLink(for device: ACDeviceConfig) -> some View {
        NavigationLink {
            ACControlView(
                config: device,
                onEdit: {
                    editingDevice = device
                },
                onOpenDebug: {
                    debugPrefill = device
                    showingDebugSheet = true
                },
                onVisibilityChange: { isVisible in
                    controlOnScreen = isVisible
                    syncListPolling()
                }
            )
        } label: {
            deviceRow(for: device)
        }
        .contextMenu {
            Button {
                editingDevice = device
            } label: {
                Label("编辑设备", systemImage: "pencil")
            }

            Button {
                debugPrefill = device
                showingDebugSheet = true
            } label: {
                Label("协议调试", systemImage: "wrench.and.screwdriver")
            }

            Button(role: .destructive) {
                store.delete(id: device.id)
            } label: {
                Label("删除设备", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func deviceRow(for device: ACDeviceConfig) -> some View {
        let status = listViewModel.status(for: device.id)
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(device.name)
                    .font(.headline)

                deviceStatusSubtitle(status)
            }

            Spacer(minLength: 8)

            if status?.hasError != true, let state = status?.state, state.power {
                Text(String(format: "%.1f°C", state.temperature))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
            } else if status?.hasError != true, status?.isLoading == true, status?.state == nil {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func deviceStatusSubtitle(_ status: DeviceRowStatus?) -> some View {
        if status?.isLoading == true && status?.state == nil {
            Text("正在同步...")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if status?.hasError == true {
            Text("离线")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if let state = status?.state {
            HStack(spacing: 6) {
                Text(state.power ? "运行中" : "已关机")
                    .foregroundStyle(state.power ? .green : .secondary)

                if state.power {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(ACMode(rawValue: state.mode)?.displayName ?? "未知")
                        .foregroundStyle(.secondary)
                }

                Text("·")
                    .foregroundStyle(.tertiary)
                if let ambient = status?.ambientTemperature {
                    Text("室温 \(ambient)°C")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text("室温 --°C")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        } else {
            Text("未同步")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
