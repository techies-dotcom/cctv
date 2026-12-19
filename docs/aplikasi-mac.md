# Aplikasi Mac: CCTV Viewer

Aplikasi desktop untuk MacBook, mirip XMEye VMS: daftar kamera di kiri,
grid video 1/4/9/16 layar di kanan.

```
MacBook (CCTV Viewer)
   ├─ di kantor  --> http://192.168.1.x:8888   (MediaMTX langsung, cepat)
   └─ di luar    --> https://cctv.domainanda.com (Caddy + login) --> MediaMTX
                                                           └─> kamera (RTSP)
```

Aplikasi ini memakai server MediaMTX yang sudah terpasang di Mac kantor
(lihat [README](../README.md) dan [akses-luar.md](akses-luar.md)). Kamera
tidak perlu dibuka ke internet.

## Fitur

- **Grid 1, 4, 9, 16 layar.** Ganti dengan tombol di toolbar atau ⌘1 sampai ⌘4.
- **Daftar perangkat** per server. Dobel-klik kamera atau seret ke kotak video.
  Kotak juga bisa diseret ke kotak lain untuk ditukar.
- **Otomatis pilih jalur.** Kalau MacBook ada di jaringan kantor, aplikasi
  memakai alamat kantor. Kalau tidak, memakai alamat luar. Label `LAN` atau
  `Internet` tampil di pojok kotak.
- **Sambung ulang otomatis** kalau koneksi putus atau gambar macet, dan
  lompat ke gambar paling baru kalau tertinggal.
- **Perbesar satu kamera:** dobel-klik kotak (atau ⌘Enter). Dobel-klik lagi untuk kembali.
- **Layar penuh:** ⌃⌘F.
- **Foto (snapshot):** ⌘S atau tombol kamera di kotak. Disimpan di
  `Pictures/CCTV`.
- **Suara** bisa dinyalakan per kotak (awalnya mati).
- **Putar semua kamera** sekaligus (⇧⌘P).
- Password disimpan di **Keychain** macOS. Tata letak dan kamera terakhir
  diingat saat aplikasi dibuka lagi.
- Kamera **H.265** juga bisa diputar (tidak seperti sebagian browser).

Belum ada: rekaman/playback, PTZ, dan login langsung ke DVR/cloud XMEye.

## Memasang

### Cara A: build sendiri di MacBook (disarankan)

Butuh macOS 13 (Ventura) atau lebih baru.

```bash
xcode-select --install          # sekali saja, kalau belum
git clone https://github.com/techies-dotcom/cctv.git
cd cctv/macos-app
./scripts/build-app.sh
cp -R "dist/CCTV Viewer.app" /Applications/
open "/Applications/CCTV Viewer.app"
```

Kalau repo sudah pernah di-clone: `git pull` lalu jalankan lagi skripnya.

### Cara B: unduh hasil build

1. Buka tab **Actions** di GitHub repo ini, pilih run **Aplikasi Mac** terbaru
   yang berwarna hijau.
2. Unduh artifact **CCTV-Viewer-macOS**, ekstrak, buka `CCTV-Viewer.dmg`, lalu
   seret aplikasi ke **Applications**.
3. Karena aplikasi belum ditandatangani Apple, macOS akan menolak membukanya.
   Jalankan sekali di Terminal:

   ```bash
   xattr -dr com.apple.quarantine "/Applications/CCTV Viewer.app"
   ```

## Mengatur server

Klik **Tambah Server** (⌘N) lalu isi:

| Bagian | Isi | Contoh |
|---|---|---|
| Nama | bebas | Kantor |
| Di jaringan kantor > Alamat | IP Mac kantor, port 8888 | `http://192.168.1.10:8888` |
| Di jaringan kantor > Username/Password | `VIEWER_USER` / `VIEWER_PASS` di `.env` | `viewer` |
| Dari luar kantor > Alamat | alamat HTTPS Caddy | `https://cctv.domainanda.com` |
| Dari luar kantor > Username/Password | nama dan password Anda di `users.txt` | `budi` |
| Kamera | nama bebas + path MediaMTX | `Pintu depan` / `cam1` |

Klik **Tes Koneksi** untuk memastikan alamat dan password benar, lalu **Simpan**.
Boleh mengisi salah satu alamat saja.

Untuk kamera tambahan, tambahkan path baru di bagian `paths:` pada
konfigurasi MediaMTX di Mac kantor (misalnya `cam2`), lalu tambahkan kamera
dengan path yang sama di aplikasi.

## Kalau ada masalah

- **"Server tidak bisa dihubungi"** di luar kantor: cek alamat luar bisa dibuka
  di browser (`https://cctv.domainanda.com/cam1`).
- **"Username atau password salah"**: cocokkan dengan `users.txt` (luar) atau
  `.env` (kantor). Edit server, isi ulang password, simpan.
- **Di kantor tapi selalu `Internet`**: alamat kantor salah, atau macOS
  memblokir akses jaringan lokal. Buka System Settings > Privacy & Security >
  Local Network dan aktifkan CCTV Viewer.
- **Layar hitam terus**: coba sub-stream kamera yang lebih ringan, atau lihat
  log di Mac kantor: `tail -f ~/Library/Logs/cctv/mediamtx.log`.

## Untuk pengembang

Kode ada di `macos-app/` (Swift + SwiftUI, Swift Package Manager, tanpa
library tambahan). Video diputar dengan AVPlayer lewat HLS dari MediaMTX.
Setiap push ke `macos-app/` menjalankan GitHub Actions yang mem-build
aplikasi (Intel + Apple Silicon) dan mengujinya memutar stream uji MediaMTX
dengan login, termasuk pindah otomatis dari alamat kantor ke alamat luar.
