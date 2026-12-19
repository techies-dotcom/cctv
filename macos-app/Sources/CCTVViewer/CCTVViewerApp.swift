import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Supaya tetap muncul di Dock walau dijalankan lewat `swift run`.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct CCTVViewerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = AppStore()
    @State private var showAddServer = false

    var body: some Scene {
        WindowGroup("CCTV Viewer") {
            ContentView(showAddServer: $showAddServer)
                .environmentObject(store)
                .frame(minWidth: 820, minHeight: 520)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Tambah Server…") { showAddServer = true }
                    .keyboardShortcut("n")
            }
            CommandMenu("Tampilan") {
                ForEach(Array(GridLayout.allCases.enumerated()), id: \.element) { index, layout in
                    Button(layout.label) { store.layout = layout }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
                Divider()
                Button("Perbesar / Kecilkan Kotak Terpilih") { store.toggleFocus(store.selectedSlot) }
                    .keyboardShortcut(.return, modifiers: .command)
                Button("Layar Penuh") { NSApp.keyWindow?.toggleFullScreen(nil) }
                    .keyboardShortcut("f", modifiers: [.command, .control])
            }
            CommandMenu("Kamera") {
                Button("Putar Semua Kamera") { store.playAll() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Sambung Ulang Semua") { store.reconnectAll() }
                    .keyboardShortcut("r")
                Button("Hentikan Semua") { store.stopAll() }
                    .keyboardShortcut(".", modifiers: .command)
                Divider()
                Button("Ambil Foto Kotak Terpilih") { store.snapshot(slot: store.selectedSlot) }
                    .keyboardShortcut("s")
                Button("Buka Folder Foto") { store.openSnapshotFolder() }
            }
        }
    }
}
