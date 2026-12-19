import SwiftUI

/// Satu kotak video di grid.
struct TileView: View {
    @EnvironmentObject private var store: AppStore
    let slot: Int
    @ObservedObject var controller: PlayerController
    @State private var hovering = false
    @State private var dropTargeted = false

    private var camera: Camera? { store.camera(id: store.tiles[slot]) }
    private var selected: Bool { store.selectedSlot == slot }

    var body: some View {
        ZStack {
            Color.black
            if camera != nil {
                PlayerLayerView(player: controller.player)
            }
            statusOverlay
        }
        .overlay(alignment: .topLeading) { header }
        .overlay(alignment: .bottomTrailing) { controls }
        .overlay {
            Rectangle()
                .strokeBorder(dropTargeted ? Color.accentColor : (selected ? Color.yellow : Color.clear),
                              lineWidth: dropTargeted ? 3 : 1.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { store.toggleFocus(slot) }
        .onTapGesture { store.selectedSlot = slot }
        .draggable("slot:\(slot)")
        .dropDestination(for: String.self) { items, _ in
            guard let value = items.first else { return false }
            if value.hasPrefix("slot:"), let source = Int(value.dropFirst(5)) {
                store.move(from: source, to: slot)
                return true
            }
            if let id = UUID(uuidString: value) {
                store.assign(id, to: slot)
                return true
            }
            return false
        } isTargeted: { dropTargeted = $0 }
        .contextMenu {
            if camera != nil {
                Button("Ambil Foto") { store.snapshot(slot: slot) }
                Button(controller.muted ? "Nyalakan Suara" : "Matikan Suara") { controller.muted.toggle() }
                Button("Sambung Ulang") { controller.restart() }
                Button(store.focusedSlot == slot ? "Kembali ke Grid" : "Perbesar") { store.toggleFocus(slot) }
                Divider()
                Button("Tutup Kamera") { store.clear(slot: slot) }
            }
            if !store.cameras.isEmpty {
                Menu("Putar Kamera") {
                    ForEach(store.cameras) { cam in
                        Button(cam.name) { store.assign(cam.id, to: slot) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        if let camera {
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 7, height: 7)
                Text(camera.name).font(.caption.weight(.semibold))
                if let local = controller.isLocal, controller.state == .playing {
                    Text(local ? "LAN" : "Internet")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4).padding(.vertical, 1)
                        .background(.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 3))
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 4))
            .padding(6)
        } else {
            Text("\(slot + 1)")
                .font(.caption2).foregroundStyle(.white.opacity(0.35))
                .padding(8)
        }
    }

    @ViewBuilder
    private var controls: some View {
        if camera != nil, hovering {
            HStack(spacing: 4) {
                iconButton("camera", help: "Ambil foto") { store.snapshot(slot: slot) }
                iconButton(controller.muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                           help: controller.muted ? "Nyalakan suara" : "Matikan suara") { controller.muted.toggle() }
                iconButton(store.focusedSlot == slot ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                           help: "Perbesar / kecilkan") { store.toggleFocus(slot) }
                iconButton("xmark", help: "Tutup kamera") { store.clear(slot: slot) }
            }
            .padding(6)
        }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        if camera == nil {
            VStack(spacing: 6) {
                Image(systemName: "plus.viewfinder").font(.system(size: 22))
                Text("Seret kamera ke sini").font(.caption)
            }
            .foregroundStyle(.white.opacity(0.3))
        } else {
            switch controller.state {
            case .connecting:
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text("Menyambung…").font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            case .failed(let message):
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(message).font(.caption).multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 12)
                    Button("Coba sekarang") { controller.restart() }
                        .controlSize(.small)
                }
            case .idle, .playing:
                EmptyView()
            }
        }
    }

    private var statusColor: Color {
        switch controller.state {
        case .playing: return .green
        case .connecting: return .yellow
        case .failed: return .red
        case .idle: return .gray
        }
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 22)
                .foregroundStyle(.white)
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
