#!/bin/bash
# Hentikan dan hapus layanan MediaMTX yang dipasang oleh setup-mac.sh.
set -euo pipefail
LABEL="com.cctv.mediamtx"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Library/Application Support/cctv"
echo "Layanan MediaMTX dihentikan. (MediaMTX tetap terpasang; hapus dengan: brew uninstall mediamtx)"
