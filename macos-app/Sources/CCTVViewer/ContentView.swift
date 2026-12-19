import AppKit
import SwiftUI

/// Server yang sedang diedit di lembar pengaturan (baru atau yang sudah ada).
struct EditTarget: Identifiable {
    let id = UUID()
    var server: Server?
}

struct ContentView: View {
    @EnvironmentObject private var store: AppStore
    @Binding var showAddServer: Bool
    @State private var editing: EditTarget?

    var body: some View {
        NavigationSplitView {
            Sidebar(editing: $editing)
                .navigationSplitViewColumnWidth(min: 200, ideal: 240, max: 340)
        } detail: {
            GridArea()
                .toolbar { toolbar }
                .navigationTitle("CCTV Viewer")
        }
        .sheet(item: $editing) { target in
            ServerEditor(original: target.server)
                .environmentObject(store)
        }
        .onChange(of: showAddServer) { show in
            if show { editing = EditTarget(server: nil); showAddServer = false }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast {
                Text(toast)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 20)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: store.toast)
        .task { await SelfTest.runIfRequested(store) }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Picker("Tata letak", selection: $store.layout) {
                ForEach(GridLayout.allCases) { layout in
                    Image(systemName: layout.symbol).help(layout.label).tag(layout)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 180)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { store.playAll() } label: { Label("Putar semua", systemImage: "play.rectangle.on.rectangle") }
                .help("Putar semua kamera")
                .disabled(store.cameras.isEmpty)
            Button { store.reconnectAll() } label: { Label("Sambung ulang", systemImage: "arrow.clockwise") }
                .help("Sambung ulang semua kamera")
            Button { store.stopAll() } label: { Label("Hentikan semua", systemImage: "stop.fill") }
                .help("Hentikan semua kamera")
            Button { store.snapshot(slot: store.selectedSlot) } label: { Label("Foto", systemImage: "camera") }
                .help("Ambil foto dari kotak terpilih (⌘S)")
            Button { NSApp.keyWindow?.toggleFullScreen(nil) } label: {
                Label("Layar penuh", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .help("Layar penuh")
        }
    }
}

// MARK: - Daftar perangkat

struct Sidebar: View {
    @EnvironmentObject private var store: AppStore
    @Binding var editing: EditTarget?

    var body: some View {
        Group {
            if store.servers.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "video.badge.plus").font(.system(size: 34)).foregroundStyle(.secondary)
                    Text("Belum ada server").font(.headline)
                    Text("Tambahkan Mac kantor yang menjalankan MediaMTX.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Tambah Server") { editing = EditTarget(server: nil) }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.servers) { server in
                        Section {
                            ForEach(store.cameras(of: server)) { cam in
                                CameraRow(camera: cam)
                            }
                        } header: {
                            HStack {
                                Image(systemName: "server.rack")
                                Text(server.name)
                                Spacer()
                                Menu {
                                    Button("Edit Server…") { editing = EditTarget(server: server) }
                                    Button("Putar Semua Kamera Server Ini") { playServer(server) }
                                    Divider()
                                    Button("Hapus Server", role: .destructive) { store.deleteServer(server) }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                            }
                            .contextMenu {
                                Button("Edit Server…") { editing = EditTarget(server: server) }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { editing = EditTarget(server: nil) } label: { Label("Tambah Server", systemImage: "plus") }
                    .buttonStyle(.borderless)
                Spacer()
            }
            .padding(10)
        }
    }

    private func playServer(_ server: Server) {
        let cams = store.cameras(of: server)
        if cams.count > store.layout.rawValue {
            store.layout = GridLayout.allCases.first { $0.rawValue >= cams.count } ?? .sixteen
        }
        for (i, cam) in cams.prefix(store.layout.rawValue).enumerated() { store.assign(cam.id, to: i) }
    }
}

struct CameraRow: View {
    @EnvironmentObject private var store: AppStore
    let camera: Camera

    private var slot: Int? { store.tiles.prefix(store.layout.rawValue).firstIndex(of: camera.id) }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "video.fill").foregroundStyle(slot != nil ? .green : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(camera.name)
                Text(camera.path).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if let slot { Text("\(slot + 1)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { store.open(camera.id) }
        .draggable(camera.id.uuidString)
        .help("Dobel-klik atau seret ke kotak video")
        .contextMenu {
            Button("Putar di Kotak Terpilih") { store.assign(camera.id, to: store.selectedSlot) }
            Button("Putar di Kotak Kosong") { store.open(camera.id) }
        }
    }
}

// MARK: - Grid video

struct GridArea: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Group {
            if let focused = store.focusedSlot {
                TileView(slot: focused, controller: store.controllers[focused])
            } else {
                let cols = store.layout.columns
                VStack(spacing: 2) {
                    ForEach(0..<cols, id: \.self) { row in
                        HStack(spacing: 2) {
                            ForEach(0..<cols, id: \.self) { col in
                                let slot = row * cols + col
                                TileView(slot: slot, controller: store.controllers[slot])
                            }
                        }
                    }
                }
            }
        }
        .padding(2)
        .background(Color(white: 0.08))
    }
}
