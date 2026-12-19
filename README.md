# CCTV Kantor

Web app untuk melihat CCTV kantor dari luar jaringan kantor.

**Aplikasi MacBook (mirip XMEye VMS):** grid 1/4/9/16 kamera, otomatis pakai
jalur kantor atau internet. Lihat [docs/aplikasi-mac.md](docs/aplikasi-mac.md).

| Langkah | Isi | Status |
|---|---|---|
| 1 | Server video (MediaMTX) di Mac kantor | selesai |
| 2 | Akses dari luar: port forwarding + DDNS + HTTPS dengan login per orang ([panduan](docs/akses-luar.md)) | **sedang dikerjakan** |
| 3 | Web app sendiri (tampilan grid, admin user) | nanti, kalau dibutuhkan |
| 4 | Pasang permanen dan uji dari luar kantor | belum |
| - | Aplikasi MacBook CCTV Viewer ([panduan](docs/aplikasi-mac.md)) | siap dicoba |

## Langkah 1: server video di Mac kantor

MediaMTX mengambil stream RTSP dari kamera dan mengubahnya ke WebRTC/HLS
supaya bisa diputar langsung di browser HP dan laptop.

### Yang dibutuhkan
- Mac kantor yang menyala terus, satu jaringan dengan kamera.
- [Homebrew](https://brew.sh) sudah terpasang.

### Pemasangan
Buka Terminal di Mac kantor:

```bash
git clone https://github.com/techies-dotcom/cctv.git
cd cctv
cp .env.example .env
open -e .env        # isi CAMERA_URL dan VIEWER_PASS, lalu simpan
./scripts/setup-mac.sh
```

Skrip ini memasang MediaMTX, membuat konfigurasi dari `.env`, dan
menjalankannya otomatis setiap kali user ini login di Mac. Password kamera
hanya tersimpan di `.env` dan di
`~/Library/Application Support/cctv/mediamtx.yml` (hanya bisa dibaca user ini),
tidak pernah masuk ke git.

Supaya Mac tidak tidur:

```bash
sudo pmset -a sleep 0 disksleep 0
```

Aktifkan juga login otomatis untuk user ini (System Settings > Users & Groups)
supaya MediaMTX langsung jalan setelah Mac restart karena listrik padam.

### Uji dari jaringan kantor
Di akhir, skrip menampilkan alamatnya, misalnya:

- `http://192.168.1.x:8889/cam1` (WebRTC, latensi paling rendah)
- `http://192.168.1.x:8888/cam1` (HLS)

Buka dari HP yang tersambung ke Wi-Fi kantor, lalu login dengan
`VIEWER_USER` / `VIEWER_PASS`.

### Kalau gambar tidak muncul
Lihat log: `tail -f ~/Library/Logs/cctv/mediamtx.log`

- **`404` / `stream not found` dari kamera:** banyak kamera butuh path di
  belakang URL. Contoh umum:
  - Hikvision: `rtsp://admin:PASS@IP:554/Streaming/Channels/101`
    (`102` untuk sub-stream yang lebih ringan)
  - Dahua: `rtsp://admin:PASS@IP:554/cam/realmonitor?channel=1&subtype=0`
  - Lainnya: cek manual kamera atau coba URL di VLC (Media > Open Network Stream).

  Setelah mengubah `.env`, jalankan lagi `./scripts/setup-mac.sh`.
- **Terhubung tapi layar hitam:** kemungkinan kamera memakai H.265, yang tidak
  bisa diputar di sebagian browser. Ubah encoding video kamera ke **H.264**
  di halaman pengaturan kamera.
- **`401`:** username/password viewer salah.

### Menghentikan
```bash
./scripts/uninstall-mac.sh
```
