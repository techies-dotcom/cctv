"""Memeriksa hasil uji otomatis aplikasi Mac (status.json dari SelfTest.swift)."""
import json
import sys

status = json.load(open(sys.argv[1]))
slots = {s["slot"]: s for s in status["slots"]}
print(json.dumps(status, indent=2))
print("::notice title=selftest::" + json.dumps(status["slots"][:2]))

h264 = slots[0]
errors = []
if h264.get("state") != "playing":
    errors.append(f"H264 tidak live: {h264.get('state')}")
if h264.get("isLocal") is not False:
    errors.append("Seharusnya pindah ke alamat luar karena alamat kantor mati")
if h264.get("brightness", 0) < 20:
    errors.append(f"Gambar H264 hitam/kosong: {h264.get('brightness')}")

h265 = slots[1]
if h265.get("state") != "playing":
    print(f"::warning title=H265::Kamera H.265 tidak live: {h265.get('state')}")

if errors:
    for e in errors:
        print(f"::error title=selftest::{e}")
    sys.exit(1)
print("Uji lolos")
