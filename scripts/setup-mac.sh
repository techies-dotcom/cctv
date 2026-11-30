#!/bin/bash
# Langkah 1: pasang MediaMTX di Mac kantor dan jalankan otomatis saat login.
# Cara pakai (dari folder repo):  ./scripts/setup-mac.sh
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$HOME/Library/Application Support/cctv"
CONFIG="$APP_DIR/mediamtx.yml"
LOG_DIR="$HOME/Library/Logs/cctv"
LABEL="com.cctv.mediamtx"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

# 1. Cek .env
if [ ! -f "$REPO_DIR/.env" ]; then
  echo "File .env belum ada. Jalankan: cp .env.example .env  lalu isi nilainya." >&2
  exit 1
fi
set -a; . "$REPO_DIR/.env"; set +a
for v in CAMERA_URL VIEWER_USER VIEWER_PASS; do
  if [ -z "${!v:-}" ]; then echo "$v belum diisi di .env" >&2; exit 1; fi
  case "${!v}" in *"'"*) echo "$v tidak boleh berisi tanda kutip tunggal (')" >&2; exit 1;; esac
done
if printf '%s' "$VIEWER_USER$VIEWER_PASS" | LC_ALL=C grep -q '[^][A-Za-z0-9!$()*+.;<=>^_,@#&-]'; then
  echo "VIEWER_USER/VIEWER_PASS hanya boleh huruf, angka, dan simbol ! \$ ( ) * + . ; < = > [ ] ^ _ - , @ # &" >&2; exit 1
fi
case "$VIEWER_PASS" in ganti-*) echo "Ganti VIEWER_PASS di .env dengan password sendiri." >&2; exit 1;; esac

# 2. Pasang MediaMTX lewat Homebrew
# Cari Homebrew walau belum ada di PATH (Apple Silicon: /opt/homebrew, Intel: /usr/local)
for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
  if ! command -v brew >/dev/null 2>&1 && [ -x "$b" ]; then eval "$("$b" shellenv)"; fi
done
if ! command -v brew >/dev/null 2>&1; then
  echo "Homebrew belum terpasang. Pasang dulu dari https://brew.sh lalu jalankan skrip ini lagi." >&2
  exit 1
fi
if ! command -v mediamtx >/dev/null 2>&1; then
  echo "Memasang MediaMTX..."
  brew install mediamtx
fi
MTX_BIN="$(command -v mediamtx)"

# 3. Buat konfigurasi dari template (disimpan di luar repo, hanya bisa dibaca user ini)
mkdir -p "$APP_DIR" "$LOG_DIR"
umask 077
perl -pe 's/\$\{(\w+)\}/$ENV{$1}/g' "$REPO_DIR/mediamtx/mediamtx.template.yml" > "$CONFIG"
chmod 600 "$CONFIG"

# 4. Jalankan otomatis saat login (LaunchAgent), restart sendiri kalau mati
cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$MTX_BIN</string><string>$CONFIG</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$LOG_DIR/mediamtx.log</string>
  <key>StandardErrorPath</key><string>$LOG_DIR/mediamtx.log</string>
</dict>
</plist>
PLIST
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

# 5. Info hasil
sleep 2
IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo IP-MAC-INI)"
echo
echo "MediaMTX berjalan. Buka dari HP/laptop yang tersambung ke Wi-Fi kantor:"
echo "  WebRTC (latensi rendah): http://$IP:8889/cam1"
echo "  HLS:                     http://$IP:8888/cam1"
echo "Login dengan VIEWER_USER / VIEWER_PASS dari file .env."
echo "Log: $LOG_DIR/mediamtx.log"
echo
echo "Supaya Mac tidak tidur (perlu password admin):  sudo pmset -a sleep 0 disksleep 0"
