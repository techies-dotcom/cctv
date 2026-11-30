# Akses dari luar kantor (port forwarding + DDNS)

Hasil akhirnya: kamera bisa dibuka di `https://cctv.domainanda.com/cam1` dari
mana saja, dengan HTTPS dan login per orang.

```
HP (data seluler) --HTTPS--> router kantor (port 443) --> Mac kantor
                                                          Caddy: HTTPS + login
                                                            -> MediaMTX (localhost:8888)
                                                               -> kamera (RTSP)
```

- **DuckDNS** (gratis) mencatat IP publik kantor yang berganti-ganti. Mac
  mengirim IP terbaru ke DuckDNS setiap 5 menit.
- **Domain Anda** diarahkan (CNAME) ke alamat DuckDNS, jadi cukup diatur sekali.
- **Caddy** membuat sertifikat HTTPS gratis (Let's Encrypt) secara otomatis dan
  meminta login sebelum stream ditampilkan.
- Port kamera dan port MediaMTX **tidak** dibuka ke internet. Hanya port 80
  dan 443 ke Caddy.

## 0. Cek dulu: apakah ISP memakai CGNAT?

Port forwarding hanya bisa jalan kalau router kantor mendapat IP publik asli.

1. Buka halaman admin router (biasanya `http://192.168.1.1`) dan lihat
   **WAN IP** di halaman status.
2. Di Mac kantor, buka https://ifconfig.me.

Kalau kedua angka **sama**, lanjutkan. Kalau **berbeda** (misalnya WAN IP
diawali `10.`, `100.64` sampai `100.127`, atau `192.168.`), ISP memakai CGNAT.
Port forwarding tidak akan bisa. Minta IP publik ke ISP, atau pakai Tailscale
atau Cloudflare Tunnel.

## 1. Buat akun DuckDNS

1. Buka https://www.duckdns.org dan login (misalnya dengan akun Google).
2. Buat subdomain, misalnya `kantorku` (hasilnya `kantorku.duckdns.org`).
3. Catat **token** yang tampil di bagian atas halaman.

## 2. Isi `.env` dan `users.txt` di Mac kantor

Di folder `cctv`:

```bash
git pull
open -e .env
```

Tambahkan bagian ini di bawah isi yang sudah ada (contohnya ada di `.env.example`):

```
PUBLIC_HOST='cctv.domainanda.com'
ACME_EMAIL='email@domainanda.com'
DUCKDNS_SUBDOMAIN='kantorku'
DUCKDNS_TOKEN='token-dari-duckdns'
```

Lalu buat daftar orang yang boleh menonton:

```bash
cp users.txt.example users.txt
open -e users.txt
```

Satu orang per baris: `nama password`. Password minimal 10 karakter, tanpa
spasi. File ini tidak masuk ke git.

## 3. Jalankan skrip

```bash
./scripts/setup-remote-mac.sh
```

Skrip ini memasang Caddy, menyimpan password dalam bentuk hash, menjalankan
Caddy dan pembaru DuckDNS otomatis saat login, lalu menampilkan langkah sisanya.
Baris `DuckDNS: ... OK` berarti DDNS sudah jalan.

## 4. Atur router

1. **Beri Mac IP tetap.** Di router, cari menu *DHCP Reservation* / *Static
   Lease* / *Address Binding* dan kunci IP Mac (lihat di System Settings >
   Wi-Fi > Details). Tanpa ini, port forwarding bisa putus saat IP Mac berubah.
2. **Port forwarding** (menu *Port Forwarding* / *Virtual Server* / *NAT*):

   | Nama | Port luar | IP tujuan | Port dalam | Protokol |
   |---|---|---|---|---|
   | cctv-https | 443 | IP Mac | 443 | TCP |
   | cctv-http | 80 | IP Mac | 80 | TCP |

   Port 80 dipakai Let's Encrypt untuk membuat sertifikat dan untuk mengalihkan
   ke HTTPS.

## 5. Atur DNS domain

Di panel DNS tempat domain Anda dikelola, tambahkan:

| Type | Name | Value |
|---|---|---|
| CNAME | `cctv` | `kantorku.duckdns.org` |

Tunggu beberapa menit sampai beberapa jam. Pakai subdomain (seperti `cctv`),
karena CNAME tidak bisa dipasang di domain utama.

## 6. Uji dari luar

Matikan Wi-Fi di HP, pakai data seluler, lalu buka `https://cctv.domainanda.com/cam1`.
Login dengan salah satu user di `users.txt`.

Lewat internet, stream memakai HLS, jadi ada jeda sekitar 1 sampai 3 detik.

## Menambah atau menghapus orang

Ubah `users.txt`, lalu jalankan lagi `./scripts/setup-remote-mac.sh`.

## Kalau tidak bisa dibuka

Lihat log:

```bash
tail -n 50 ~/Library/Logs/cctv/caddy.log
tail -n 5 ~/Library/Logs/cctv/duckdns.log
```

- **`duckdns.log` berisi `KO`:** subdomain atau token salah di `.env`.
- **Caddy gagal membuat sertifikat (`challenge failed`, `timeout`):** port
  80/443 belum diteruskan ke Mac, CNAME belum aktif, atau ISP memakai CGNAT
  (lihat langkah 0). Cek CNAME dengan `dig +short cctv.domainanda.com`, yang
  harus menampilkan IP yang sama dengan https://ifconfig.me.
- **Caddy `permission denied` saat membuka port 80/443:** kabari, nanti
  dialihkan ke port 8080/8443.
- **Bisa dibuka dari luar tapi tidak dari dalam kantor:** banyak router tidak
  mendukung *NAT loopback*. Dari dalam kantor, pakai alamat lokal
  `http://IP-Mac:8889/cam1` seperti biasa.

## Keamanan

- Pakai password yang kuat dan berbeda untuk setiap orang.
- Login gagal tercatat di `~/Library/Logs/cctv/caddy-access.log`.
- Ganti password bawaan kamera, dan jangan pernah mem-forward port kamera
  (554) atau port MediaMTX (8888/8889) di router.
