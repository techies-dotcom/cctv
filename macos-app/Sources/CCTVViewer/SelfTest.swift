import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Uji otomatis di GitHub Actions. Hanya aktif kalau variabel lingkungan
/// CCTV_SELFTEST_OUT diisi; pemakaian normal tidak terpengaruh.
enum SelfTest {
    static var outputDir: URL? {
        ProcessInfo.processInfo.environment["CCTV_SELFTEST_OUT"].map { URL(fileURLWithPath: $0) }
    }

    /// Password uji dimasukkan ke Keychain sebelum kamera diputar.
    @MainActor
    static func preparePasswords(_ store: AppStore) {
        guard outputDir != nil,
              let pass = ProcessInfo.processInfo.environment["CCTV_SELFTEST_PASS"] else { return }
        for server in store.servers {
            Keychain.set(pass, account: Keychain.localAccount(server.id))
            Keychain.set(pass, account: Keychain.remoteAccount(server.id))
        }
    }

    @MainActor
    static func runIfRequested(_ store: AppStore) async {
        guard let dir = outputDir else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let wait = Double(ProcessInfo.processInfo.environment["CCTV_SELFTEST_WAIT"] ?? "") ?? 25
        try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))

        var slots: [[String: Any]] = []
        for slot in 0..<store.layout.rawValue {
            let c = store.controllers[slot]
            let state: String
            switch c.state {
            case .idle: state = "idle"
            case .connecting: state = "connecting"
            case .playing: state = "playing"
            case .failed(let m): state = "failed: \(m)"
            }
            var entry: [String: Any] = ["slot": slot, "state": state,
                                        "camera": store.camera(id: store.tiles[slot])?.name ?? ""]
            if let local = c.isLocal { entry["isLocal"] = local }
            if let image = c.snapshot() {
                entry["brightness"] = averageBrightness(image)
                entry["size"] = "\(image.width)x\(image.height)"
                let url = dir.appendingPathComponent("slot\(slot).png")
                if let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
                    CGImageDestinationAddImage(dest, image, nil)
                    CGImageDestinationFinalize(dest)
                    entry["snapshot"] = url.path
                }
            }
            slots.append(entry)
        }
        if let data = try? JSONSerialization.data(withJSONObject: ["slots": slots], options: [.prettyPrinted]) {
            try? data.write(to: dir.appendingPathComponent("status.json"))
        }
        NSApp.terminate(nil)
    }

    /// Rata-rata kecerahan 0-255, untuk memastikan gambar tidak hitam.
    static func averageBrightness(_ image: CGImage) -> Double {
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        guard let ctx = CGContext(data: &pixels, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return -1 }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        var total = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            total += Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])
        }
        return Double(total) / Double(size * size * 3)
    }
}
