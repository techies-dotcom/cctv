import AVFoundation
import CoreImage
import Foundation
import QuartzCore

enum StreamError: Error, Equatable {
    case notConfigured
    case unauthorized
    case unreachable

    var message: String {
        switch self {
        case .notConfigured: return "Alamat server belum diisi"
        case .unauthorized: return "Username atau password salah"
        case .unreachable: return "Server tidak bisa dihubungi"
        }
    }
}

typealias EndpointResolver = @MainActor (Server) async -> Result<Endpoint, StreamError>

/// Memutar satu kamera di satu kotak grid, dan menyambung ulang otomatis
/// kalau koneksi putus (seperti XMEye VMS).
@MainActor
final class PlayerController: ObservableObject {
    enum State: Equatable {
        case idle
        case connecting
        case playing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var isLocal: Bool?
    @Published var muted = true {
        didSet { player.isMuted = muted }
    }

    let player = AVPlayer()
    private(set) var camera: Camera?
    private var server: Server?
    private var resolver: EndpointResolver?
    private var invalidate: ((UUID) -> Void)?

    private var generation = 0
    private var attempt = 0
    private var connectTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var statusObservation: NSKeyValueObservation?
    private var videoOutput: AVPlayerItemVideoOutput?
    private var endObserver: NSObjectProtocol?

    init() {
        player.isMuted = true
        player.automaticallyWaitsToMinimizeStalling = true
        player.preventsDisplaySleepDuringVideoPlayback = true
    }

    func start(camera: Camera, server: Server,
               resolver: @escaping EndpointResolver,
               invalidate: @escaping (UUID) -> Void) {
        if self.camera == camera, self.server == server, state != .idle { return }
        stop()
        self.camera = camera
        self.server = server
        self.resolver = resolver
        self.invalidate = invalidate
        attempt = 0
        connect()
    }

    /// Dipakai saat data server berubah (misalnya password diganti).
    func restart() {
        guard camera != nil else { return }
        attempt = 0
        teardownPlayback()
        connect()
    }

    func stop() {
        generation += 1
        teardownPlayback()
        camera = nil
        server = nil
        isLocal = nil
        state = .idle
    }

    private func teardownPlayback() {
        generation += 1
        connectTask?.cancel(); connectTask = nil
        monitorTask?.cancel(); monitorTask = nil
        retryTask?.cancel(); retryTask = nil
        statusObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        videoOutput = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    private func connect() {
        guard let server, let resolver else { return }
        generation += 1
        let gen = generation
        state = .connecting
        connectTask = Task { [weak self] in
            let result = await resolver(server)
            guard let self, gen == self.generation, !Task.isCancelled else { return }
            switch result {
            case .failure(let error):
                self.scheduleRetry(error.message)
            case .success(let endpoint):
                self.play(endpoint, generation: gen)
            }
        }
    }

    private func play(_ endpoint: Endpoint, generation gen: Int) {
        guard let camera else { return }
        isLocal = endpoint.isLocal

        var options: [String: Any] = [:]
        if let auth = endpoint.authorizationHeader {
            // Header ini ikut dikirim untuk playlist dan potongan video HLS.
            options["AVURLAssetHTTPHeaderFieldsKey"] = ["Authorization": auth]
        }
        let asset = AVURLAsset(url: endpoint.streamURL(path: camera.path), options: options)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 1

        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        item.add(output)
        videoOutput = output

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let failed = item.status == .failed
            let message = item.error?.localizedDescription ?? "Gagal memutar"
            Task { @MainActor [weak self] in
                guard let self, gen == self.generation, failed else { return }
                if let id = self.server?.id { self.invalidate?(id) }
                self.scheduleRetry(message)
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, gen == self.generation else { return }
                self.scheduleRetry("Stream berhenti")
            }
        }

        player.replaceCurrentItem(with: item)
        player.isMuted = muted
        player.play()
        startMonitor(generation: gen)
    }

    /// Mengecek setiap 2 detik: tandai "live", lompat ke posisi paling baru
    /// kalau tertinggal, dan sambung ulang kalau macet lebih dari 15 detik.
    private func startMonitor(generation gen: Int) {
        monitorTask = Task { [weak self] in
            var lastOK = Date()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, gen == self.generation, !Task.isCancelled else { return }
                if self.player.timeControlStatus == .playing {
                    lastOK = Date()
                    if self.state != .playing { self.state = .playing; self.attempt = 0 }
                    self.catchUpToLive()
                } else if self.player.timeControlStatus == .paused {
                    self.player.play()
                }
                if Date().timeIntervalSince(lastOK) > 15 {
                    self.scheduleRetry(self.state == .playing ? "Gambar macet" : "Waktu habis saat menyambung")
                    return
                }
            }
        }
    }

    private func catchUpToLive() {
        guard let item = player.currentItem,
              let range = item.seekableTimeRanges.last?.timeRangeValue else { return }
        let liveEdge = CMTimeGetSeconds(CMTimeRangeGetEnd(range))
        let now = CMTimeGetSeconds(item.currentTime())
        if liveEdge.isFinite, now.isFinite, liveEdge - now > 6 {
            item.seek(to: CMTimeRangeGetEnd(range), completionHandler: nil)
        }
    }

    private func scheduleRetry(_ reason: String) {
        teardownPlayback()
        let gen = generation
        let delay = min(30, 1 << min(attempt + 1, 5))
        attempt += 1
        state = .failed("\(reason). Mencoba lagi dalam \(delay) detik")
        retryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
            guard let self, gen == self.generation, !Task.isCancelled else { return }
            self.connect()
        }
    }

    /// Mengambil gambar dari frame yang sedang tampil.
    func snapshot() -> CGImage? {
        guard let output = videoOutput else { return nil }
        let time = output.itemTime(forHostTime: CACurrentMediaTime())
        guard let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
                ?? player.currentItem.flatMap({ output.copyPixelBuffer(forItemTime: $0.currentTime(), itemTimeForDisplay: nil) })
        else { return nil }
        let image = CIImage(cvPixelBuffer: buffer)
        return CIContext().createCGImage(image, from: image.extent)
    }
}
