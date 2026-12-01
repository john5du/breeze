import SwiftUI

struct ContentView: View {
    let store: DeviceStore

    @State private var showingAddSheet = false
    @State private var editingDevice: ACDeviceConfig?
    @State private var showingDebugSheet = false
    @State private var debugPrefill: ACDeviceConfig?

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
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddSheet = true
                    } label: {
                        Label("添加设备", systemImage: "plus")
                    }
                }
            }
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
                    NavigationLink {
                        ACControlView(
                            config: device,
                            onEdit: {
                                editingDevice = device
                            },
                            onOpenDebug: {
                                debugPrefill = device
                                showingDebugSheet = true
                            }
                        )
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(device.name)
                                .font(.headline)
                            Text("\(device.host):\(device.port) · \(device.macString)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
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
            }
        }
    }
}
