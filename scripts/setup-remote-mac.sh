#!/bin/bash
# Akses dari luar: Caddy (HTTPS + login per orang) dan DDNS DuckDNS.
# Jalankan setelah ./scripts/setup-mac.sh berhasil.
# Cara pakai (dari folder repo):  ./scripts/setup-remote-mac.sh
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$HOME/Library/Application Support/cctv"
LOG_DIR="$HOME/Library/Logs/cctv"
AGENTS="$HOME/Library/LaunchAgents"
UID_NUM="$(id -u)"

for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
  if ! command -v brew >/dev/null 2>&1 && [ -x "$b" ]; then eval "$("$b" shellenv)"; fi
done
command -v brew >/dev/null 2>&1 || { echo "Homebrew belum terpasang." >&2; exit 1; }

# 1. Cek .env dan users.txt
[ -f "$REPO_DIR/.env" ] || { echo "File .env belum ada." >&2; exit 1; }
set -a; . "$REPO_DIR/.env"; set +a
for v in PUBLIC_HOST ACME_EMAIL DUCKDNS_SUBDOMAIN DUCKDNS_TOKEN; do
  if [ -z "${!v:-}" ]; then
    echo "$v belum diisi di .env (lihat bagian 'Akses dari luar' di .env.example)." >&2; exit 1
  fi
done
case "$PUBLIC_HOST$DUCKDNS_TOKEN" in *domainanda*|*token-dari*) echo "Isi PUBLIC_HOST dan DUCKDNS_TOKEN di .env dengan nilai asli." >&2; exit 1;; esac
[ -f "$REPO_DIR/users.txt" ] || { echo "File users.txt belum ada. Jalankan: cp users.txt.example users.txt  lalu isi." >&2; exit 1; }

# 2. Perbarui konfigurasi MediaMTX (izinkan Caddy dari localhost)
"$REPO_DIR/scripts/setup-mac.sh" >/dev/null

# 3. Pasang Caddy
command -v caddy >/dev/null 2>&1 || { echo "Memasang Caddy..."; brew install caddy; }
CADDY_BIN="$(command -v caddy)"
mkdir -p "$APP_DIR" "$LOG_DIR" "$AGENTS"
umask 077

# 4. Buat daftar user (password disimpan sebagai hash bcrypt)
USERS_FILE="$APP_DIR/users.caddy"
: > "$USERS_FILE"
n=0
while read -r name pass extra; do
  case "$name" in ''|'#'*) continue;; esac
  if [ -z "${pass:-}" ] || [ -n "${extra:-}" ]; then
    echo "Baris users.txt untuk '$name' salah. Format: <nama> <password>" >&2; exit 1
  fi
  case "$pass" in GantiPassword*) echo "Ganti password contoh untuk '$name' di users.txt." >&2; exit 1;; esac
  if [ "${#pass}" -lt 10 ]; then echo "Password '$name' minimal 10 karakter." >&2; exit 1; fi
  printf '%s %s\n' "$name" "$("$CADDY_BIN" hash-password --plaintext "$pass")" >> "$USERS_FILE"
  n=$((n+1))
done < "$REPO_DIR/users.txt"
[ "$n" -gt 0 ] || { echo "users.txt belum berisi user." >&2; exit 1; }

# 5. Buat Caddyfile dan cek validitasnya
export USERS_FILE LOG_DIR
perl -pe 's/\$\{(\w+)\}/$ENV{$1}/g' "$REPO_DIR/caddy/Caddyfile.template" > "$APP_DIR/Caddyfile"
"$CADDY_BIN" validate --config "$APP_DIR/Caddyfile" --adapter caddyfile >/dev/null

# 6. LaunchAgent untuk Caddy
cat > "$AGENTS/com.cctv.caddy.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.cctv.caddy</string>
  <key>ProgramArguments</key>
  <array><string>$CADDY_BIN</string><string>run</string><string>--config</string><string>$APP_DIR/Caddyfile</string><string>--adapter</string><string>caddyfile</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$LOG_DIR/caddy.log</string>
  <key>StandardErrorPath</key><string>$LOG_DIR/caddy.log</string>
</dict>
</plist>
PLIST

# 7. Pembaru DDNS: setiap 5 menit kirim IP publik terbaru ke DuckDNS
DDNS_SCRIPT="$APP_DIR/duckdns-update.sh"
cat > "$DDNS_SCRIPT" <<DDNS
#!/bin/bash
r=\$(curl -fsS --max-time 20 "https://www.duckdns.org/update?domains=$DUCKDNS_SUBDOMAIN&token=$DUCKDNS_TOKEN&ip=")
echo "\$(date '+%F %T') \$r"
DDNS
chmod 700 "$DDNS_SCRIPT"
cat > "$AGENTS/com.cctv.duckdns.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>com.cctv.duckdns</string>
  <key>ProgramArguments</key><array><string>/bin/bash</string><string>$DDNS_SCRIPT</string></array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>300</integer>
  <key>StandardOutPath</key><string>$LOG_DIR/duckdns.log</string>
  <key>StandardErrorPath</key><string>$LOG_DIR/duckdns.log</string>
</dict>
</plist>
PLIST

for l in com.cctv.caddy com.cctv.duckdns; do
  launchctl bootout "gui/$UID_NUM/$l" 2>/dev/null || true
  launchctl bootstrap "gui/$UID_NUM" "$AGENTS/$l.plist"
done

sleep 3
echo
echo "Selesai. $n user terdaftar."
echo "DuckDNS: $(tail -n 1 "$LOG_DIR/duckdns.log" 2>/dev/null || echo 'belum ada log')   (harus 'OK')"
echo
echo "Yang masih perlu Anda lakukan (lihat docs/akses-luar.md):"
echo "  1. Router: forward port 80 dan 443 (TCP) ke Mac ini ($(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo IP-Mac))."
echo "  2. DNS domain: buat CNAME  ${PUBLIC_HOST%%.*}  ->  $DUCKDNS_SUBDOMAIN.duckdns.org"
echo "  3. Buka dari HP pakai data seluler:  https://$PUBLIC_HOST/cam1"
echo "Log: $LOG_DIR/caddy.log"
