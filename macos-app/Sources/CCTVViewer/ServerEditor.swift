import SwiftUI

/// Lembar untuk menambah atau mengedit server beserta daftar kameranya.
struct ServerEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let original: Server?
    @State private var server: Server
    @State private var localPassword = ""
    @State private var remotePassword = ""
    @State private var cameras: [Camera]
    @State private var testResult: [String] = []
    @State private var testing = false

    init(original: Server?) {
        self.original = original
        let s = original ?? Server(name: "Kantor")
        _server = State(initialValue: s)
        _cameras = State(initialValue: [])
    }

    private var canSave: Bool {
        !server.name.trimmingCharacters(in: .whitespaces).isEmpty
            && (normalizedBaseURL(server.localURL) != nil || normalizedBaseURL(server.remoteURL) != nil)
            && cameras.allSatisfy { !$0.path.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Nama", text: $server.name, prompt: Text("Kantor"))
                }

                Section {
                    TextField("Alamat", text: $server.localURL, prompt: Text("http://192.168.1.10:8888"))
                    TextField("Username", text: $server.localUser, prompt: Text("viewer"))
                    SecureField("Password", text: $localPassword)
                } header: {
                    Text("Di jaringan kantor (opsional)")
                } footer: {
                    Text("Alamat MediaMTX di Mac kantor, port 8888. Login = VIEWER_USER / VIEWER_PASS di file .env.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section {
                    TextField("Alamat", text: $server.remoteURL, prompt: Text("https://cctv.domainanda.com"))
                    TextField("Username", text: $server.remoteUser, prompt: Text("budi"))
                    SecureField("Password", text: $remotePassword)
                } header: {
                    Text("Dari luar kantor")
                } footer: {
                    Text("Alamat HTTPS lewat Caddy. Login = nama dan password Anda di users.txt. Aplikasi otomatis memakai alamat kantor kalau bisa, dan alamat luar kalau tidak.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section {
                    ForEach($cameras) { $cam in
                        HStack {
                            TextField("Nama", text: $cam.name, prompt: Text("Pintu depan"))
                            TextField("Path", text: $cam.path, prompt: Text("cam1"))
                                .frame(width: 110)
                            Button {
                                cameras.removeAll { $0.id == cam.id }
                            } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                                .buttonStyle(.plain)
                        }
                    }
                    Button {
                        let n = cameras.count + 1
                        cameras.append(Camera(serverID: server.id, name: "Kamera \(n)", path: "cam\(n)"))
                    } label: { Label("Tambah Kamera", systemImage: "plus") }
                } header: {
                    Text("Kamera")
                } footer: {
                    Text("Path sama dengan nama di bagian paths: pada konfigurasi MediaMTX, misalnya cam1.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                if !testResult.isEmpty {
                    Section("Hasil tes") {
                        ForEach(testResult, id: \.self) { Text($0).font(.callout).textSelection(.enabled) }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if original != nil {
                    Button("Hapus Server", role: .destructive) {
                        if let original { store.deleteServer(original) }
                        dismiss()
                    }
                }
                Button(testing ? "Mengetes…" : "Tes Koneksi") { runTest() }
                    .disabled(testing)
                Spacer()
                Button("Batal") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Simpan") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(14)
        }
        .frame(width: 520, height: 640)
        .onAppear(perform: loadExisting)
    }

    private func loadExisting() {
        if let original {
            localPassword = store.localPassword(original)
            remotePassword = store.remotePassword(original)
            cameras = store.cameras(of: original)
        } else if cameras.isEmpty {
            cameras = [Camera(serverID: server.id, name: "Kamera 1", path: "cam1")]
        }
    }

    private func runTest() {
        testing = true
        testResult = []
        let s = server, lp = localPassword, rp = remotePassword
        Task {
            let lines = await AppStore.testConnection(s, localPassword: lp, remotePassword: rp)
            testResult = lines
            testing = false
        }
    }

    private func save() {
        var s = server
        s.name = s.name.trimmingCharacters(in: .whitespaces)
        s.localURL = s.localURL.trimmingCharacters(in: .whitespaces)
        s.remoteURL = s.remoteURL.trimmingCharacters(in: .whitespaces)
        s.localUser = s.localUser.trimmingCharacters(in: .whitespaces)
        s.remoteUser = s.remoteUser.trimmingCharacters(in: .whitespaces)
        let cams = cameras.map { cam -> Camera in
            var c = cam
            c.name = c.name.trimmingCharacters(in: .whitespaces).isEmpty ? c.path : c.name
            c.path = c.path.trimmingCharacters(in: .whitespaces)
            return c
        }
        store.saveServer(s, localPassword: localPassword, remotePassword: remotePassword, cameras: cams)
        dismiss()
    }
}
