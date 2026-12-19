import Foundation

/// Satu server MediaMTX (biasanya Mac kantor). Mirip "perangkat" di XMEye VMS.
/// Punya dua alamat: alamat di jaringan kantor (cepat) dan alamat dari luar.
struct Server: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// Contoh: http://192.168.1.10:8888 (MediaMTX langsung). Boleh kosong.
    var localURL: String = ""
    var localUser: String = ""
    /// Contoh: https://cctv.domainanda.com (lewat Caddy). Boleh kosong.
    var remoteURL: String = ""
    var remoteUser: String = ""
}

/// Satu kamera = satu path di MediaMTX, misalnya `cam1`.
struct Camera: Identifiable, Codable, Hashable {
    var id = UUID()
    var serverID: UUID
    var name: String
    var path: String
}

enum GridLayout: Int, Codable, CaseIterable, Identifiable {
    case one = 1, four = 4, nine = 9, sixteen = 16
    var id: Int { rawValue }
    var columns: Int { Int(Double(rawValue).squareRoot()) }
    var label: String { "\(rawValue) layar" }
    var symbol: String {
        switch self {
        case .one: return "square"
        case .four: return "square.grid.2x2"
        case .nine: return "square.grid.3x3"
        case .sixteen: return "square.grid.4x3.fill"
        }
    }
}

/// Alamat yang sudah dipilih untuk sebuah server (lokal atau luar) plus login-nya.
struct Endpoint: Equatable {
    var baseURL: URL
    var user: String
    var password: String
    var isLocal: Bool

    func streamURL(path: String) -> URL {
        var cleaned = path.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix("/") { cleaned.removeFirst() }
        while cleaned.hasSuffix("/") { cleaned.removeLast() }
        return baseURL.appendingPathComponent(cleaned).appendingPathComponent("index.m3u8")
    }

    var authorizationHeader: String? {
        guard !user.isEmpty else { return nil }
        let raw = "\(user):\(password)"
        return "Basic " + Data(raw.utf8).base64EncodedString()
    }
}

/// Mengubah teks yang diketik user menjadi URL dasar yang rapi.
func normalizedBaseURL(_ text: String) -> URL? {
    var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !s.isEmpty else { return nil }
    if !s.contains("://") { s = "http://" + s }
    while s.hasSuffix("/") { s.removeLast() }
    guard let url = URL(string: s), url.host != nil else { return nil }
    return url
}
