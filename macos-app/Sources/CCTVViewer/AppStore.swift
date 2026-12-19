import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Data yang disimpan ke disk (tanpa password; password ada di Keychain).
private struct Config: Codable {
    var servers: [Server] = []
    var cameras: [Camera] = []
    var layout: GridLayout = .four
    var tiles: [UUID?] = []
}

@MainActor
final class AppStore: ObservableObject {
    static let maxTiles = 16

    @Published var servers: [Server] = [] { didSet { save() } }
    @Published var cameras: [Camera] = [] { didSet { save() } }
    @Published var layout: GridLayout = .four { didSet { layoutChanged(from: oldValue) } }
    @Published private(set) var tiles: [UUID?] = Array(repeating: nil, count: AppStore.maxTiles)
    @Published var selectedSlot: Int = 0
    @Published var focusedSlot: Int?
    @Published var toast: String?

    let controllers: [PlayerController] = (0..<AppStore.maxTiles).map { _ in PlayerController() }

    private var endpointCache: [UUID: (Endpoint, Date)] = [:]
    private var loading = false
    private var toastTask: Task<Void, Never>?

    private let configURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CCTVViewer", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }()

    init() {
        load()
        SelfTest.preparePasswords(self)
        playVisibleTiles()
    }

    // MARK: Simpan / muat

    private func load() {
        loading = true
        defer { loading = false }
        guard let data = try? Data(contentsOf: configURL),
              let config = try? JSONDecoder().decode(Config.self, from: data) else { return }
        servers = config.servers
        cameras = config.cameras
        layout = config.layout
        var t = config.tiles
        t = Array(t.prefix(Self.maxTiles))
        t += Array(repeating: nil, count: Self.maxTiles - t.count)
        tiles = t.map { id in id.flatMap { id in config.cameras.contains { $0.id == id } ? id : nil } }
    }

    private func save() {
        guard !loading else { return }
        let config = Config(servers: servers, cameras: cameras, layout: layout, tiles: tiles)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    // MARK: Server dan kamera

    func server(for camera: Camera) -> Server? { servers.first { $0.id == camera.serverID } }
    func camera(id: UUID?) -> Camera? { id.flatMap { id in cameras.first { $0.id == id } } }
    func cameras(of server: Server) -> [Camera] { cameras.filter { $0.serverID == server.id } }

    /// Menyimpan server baru atau yang diedit, beserta daftar kameranya.
    func saveServer(_ server: Server, localPassword: String, remotePassword: String, cameras newCameras: [Camera]) {
        Keychain.set(localPassword, account: Keychain.localAccount(server.id))
        Keychain.set(remotePassword, account: Keychain.remoteAccount(server.id))
        if let i = servers.firstIndex(where: { $0.id == server.id }) {
            servers[i] = server
        } else {
            servers.append(server)
        }
        let kept = newCameras.map { cam -> Camera in var c = cam; c.serverID = server.id; return c }
        let keptIDs = Set(kept.map(\.id))
        let removed = cameras.filter { $0.serverID == server.id && !keptIDs.contains($0.id) }.map(\.id)
        cameras = cameras.filter { $0.serverID != server.id } + kept
        removed.forEach(removeFromTiles)
        endpointCache[server.id] = nil

        // Kotak yang sedang memutar kamera dari server ini disambung ulang.
        for slot in 0..<Self.maxTiles {
            guard let cam = camera(id: tiles[slot]), cam.serverID == server.id else { continue }
            controllers[slot].stop()
            if slot < layout.rawValue { startPlayback(slot: slot, camera: cam) }
        }
    }

    func deleteServer(_ server: Server) {
        cameras(of: server).map(\.id).forEach(removeFromTiles)
        cameras.removeAll { $0.serverID == server.id }
        servers.removeAll { $0.id == server.id }
        Keychain.delete(account: Keychain.localAccount(server.id))
        Keychain.delete(account: Keychain.remoteAccount(server.id))
        endpointCache[server.id] = nil
    }

    func localPassword(_ server: Server) -> String { Keychain.get(account: Keychain.localAccount(server.id)) }
    func remotePassword(_ server: Server) -> String { Keychain.get(account: Keychain.remoteAccount(server.id)) }

    // MARK: Grid

    func assign(_ cameraID: UUID, to slot: Int) {
        guard slot >= 0, slot < Self.maxTiles, let cam = camera(id: cameraID) else { return }
        tiles[slot] = cameraID
        save()
        selectedSlot = slot
        if slot < layout.rawValue { startPlayback(slot: slot, camera: cam) }
    }

    /// Dobel-klik kamera di daftar: taruh di kotak yang dipilih kalau kosong,
    /// kalau tidak di kotak kosong pertama.
    func open(_ cameraID: UUID) {
        if let existing = tiles.prefix(layout.rawValue).firstIndex(of: cameraID) {
            selectedSlot = existing
            return
        }
        let visible = 0..<layout.rawValue
        let slot: Int
        if tiles[selectedSlot] == nil, visible.contains(selectedSlot) {
            slot = selectedSlot
        } else if let empty = visible.first(where: { tiles[$0] == nil }) {
            slot = empty
        } else {
            slot = visible.contains(selectedSlot) ? selectedSlot : 0
        }
        assign(cameraID, to: slot)
    }

    func clear(slot: Int) {
        tiles[slot] = nil
        controllers[slot].stop()
        if focusedSlot == slot { focusedSlot = nil }
        save()
    }

    func move(from source: Int, to target: Int) {
        guard source != target else { return }
        let a = tiles[source], b = tiles[target]
        tiles[source] = b
        tiles[target] = a
        controllers[source].stop()
        controllers[target].stop()
        save()
        selectedSlot = target
        for slot in [source, target] where slot < layout.rawValue {
            if let cam = camera(id: tiles[slot]) { startPlayback(slot: slot, camera: cam) }
        }
    }

    /// Isi semua kotak dengan kamera berurutan, menyesuaikan jumlah layar.
    func playAll() {
        guard !cameras.isEmpty else { return }
        if cameras.count > layout.rawValue {
            layout = GridLayout.allCases.first { $0.rawValue >= cameras.count } ?? .sixteen
        }
        for slot in 0..<Self.maxTiles {
            let cam = slot < cameras.count ? cameras[slot] : nil
            if tiles[slot] != cam?.id { controllers[slot].stop() }
            tiles[slot] = cam?.id
        }
        save()
        playVisibleTiles()
    }

    func stopAll() {
        for slot in 0..<Self.maxTiles { clear(slot: slot) }
        focusedSlot = nil
    }

    func reconnectAll() {
        endpointCache.removeAll()
        for (slot, c) in controllers.enumerated() where slot < layout.rawValue { c.restart() }
    }

    func toggleFocus(_ slot: Int) {
        selectedSlot = slot
        focusedSlot = focusedSlot == slot ? nil : slot
    }

    private func layoutChanged(from old: GridLayout) {
        if selectedSlot >= layout.rawValue { selectedSlot = 0 }
        if let f = focusedSlot, f >= layout.rawValue { focusedSlot = nil }
        guard !loading else { return }
        // Kotak yang tidak tampil dihentikan supaya hemat kuota internet.
        for slot in layout.rawValue..<Self.maxTiles { controllers[slot].stop() }
        playVisibleTiles()
        save()
    }

    private func playVisibleTiles() {
        for slot in 0..<layout.rawValue {
            if let cam = camera(id: tiles[slot]) { startPlayback(slot: slot, camera: cam) }
        }
    }

    private func removeFromTiles(_ cameraID: UUID) {
        for slot in 0..<Self.maxTiles where tiles[slot] == cameraID { clear(slot: slot) }
    }

    private func startPlayback(slot: Int, camera: Camera) {
        guard let server = server(for: camera) else { return }
        controllers[slot].start(
            camera: camera, server: server,
            resolver: { [weak self] server in
                guard let self else { return .failure(.notConfigured) }
                return await self.endpoint(for: server)
            },
            invalidate: { [weak self] id in self?.endpointCache[id] = nil }
        )
    }

    // MARK: Pilih alamat lokal atau luar (otomatis, seperti XMEye)

    func endpoint(for server: Server) async -> Result<Endpoint, StreamError> {
        if let entry = endpointCache[server.id], Date().timeIntervalSince(entry.1) < 60 {
            return .success(entry.0)
        }
        let candidates = Self.candidates(server, localPassword: localPassword(server),
                                         remotePassword: remotePassword(server))
        guard !candidates.isEmpty else { return .failure(.notConfigured) }

        var lastError = StreamError.unreachable
        for (endpoint, timeout) in candidates {
            switch await Self.probe(endpoint, timeout: timeout) {
            case .success:
                endpointCache[server.id] = (endpoint, Date())
                return .success(endpoint)
            case .failure(let error):
                if error == .unauthorized || lastError != .unauthorized { lastError = error }
            }
        }
        return .failure(lastError)
    }

    private static func candidates(_ server: Server, localPassword: String,
                                   remotePassword: String) -> [(Endpoint, TimeInterval)] {
        var list: [(Endpoint, TimeInterval)] = []
        if let url = normalizedBaseURL(server.localURL) {
            list.append((Endpoint(baseURL: url, user: server.localUser,
                                  password: localPassword, isLocal: true), 2))
        }
        if let url = normalizedBaseURL(server.remoteURL) {
            list.append((Endpoint(baseURL: url, user: server.remoteUser,
                                  password: remotePassword, isLocal: false), 8))
        }
        return list
    }

    /// Dipakai tombol "Tes Koneksi" di pengaturan server.
    static func testConnection(_ server: Server, localPassword: String, remotePassword: String) async -> [String] {
        let list = candidates(server, localPassword: localPassword, remotePassword: remotePassword)
        if list.isEmpty { return ["Isi minimal satu alamat."] }
        var lines: [String] = []
        for (endpoint, timeout) in list {
            let label = endpoint.isLocal ? "Di kantor" : "Dari luar"
            switch await probe(endpoint, timeout: timeout) {
            case .success: lines.append("✅ \(label): tersambung (\(endpoint.baseURL.absoluteString))")
            case .failure(let e): lines.append("❌ \(label): \(e.message)")
            }
        }
        return lines
    }

    /// Server dianggap bisa dipakai kalau menjawab HTTP apa pun selain 401.
    private static func probe(_ endpoint: Endpoint, timeout: TimeInterval) async -> Result<Void, StreamError> {
        var request = URLRequest(url: endpoint.baseURL, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: timeout)
        request.httpMethod = "GET"
        if let auth = endpoint.authorizationHeader {
            request.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        do {
            let (_, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
                return .failure(.unauthorized)
            }
            return .success(())
        } catch {
            return .failure(.unreachable)
        }
    }

    // MARK: Snapshot

    func snapshot(slot: Int) {
        guard let cam = camera(id: tiles[slot]), let image = controllers[slot].snapshot() else {
            showToast("Belum ada gambar untuk difoto")
            return
        }
        let dir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CCTV", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH.mm.ss"
        let safeName = cam.name.replacingOccurrences(of: "/", with: "-")
        let url = dir.appendingPathComponent("\(safeName)_\(formatter.string(from: Date())).png")
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            showToast("Gagal menyimpan foto")
            return
        }
        CGImageDestinationAddImage(dest, image, nil)
        if CGImageDestinationFinalize(dest) {
            showToast("Foto disimpan di Pictures/CCTV")
        } else {
            showToast("Gagal menyimpan foto")
        }
    }

    func openSnapshotFolder() {
        let dir = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CCTV", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }
}
