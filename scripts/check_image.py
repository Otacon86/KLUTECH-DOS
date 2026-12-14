#!/usr/bin/env python3
"""KLUTECH-DOS v0.2701 - FAT12 IMAGE VALIDATION"""

import os
import struct
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
PROJECT_ROOT = SCRIPT_DIR.parent
IMG_PATH = PROJECT_ROOT / "img" / "klutech_dos_02701_144m.img"

SECTOR = 512
TOTAL_SECTORS = 2880
ROOT_START = (1 + 2 * 9) * SECTOR   # LBA 19 = 9728
ROOT_SIZE = 14 * SECTOR            # 224 Eintraege * 32 Bytes = 7168

# Erwartete 11-Byte-8.3-Namen im FAT12-Root-Verzeichnis
TARGETS = {
    "KHIO.SYS": "KHIO    SYS",
    "KHDOS.SYS": "KHDOS   SYS",
    "KHCOMMAND.COM": "KHCOMMANCOM",
    "KHFORMAT.COM": "KHFORMATCOM",
    "KHPM.COM": "KHPM    COM",
}


def main() -> int:
    print("=" * 60)
    print("FAT12 IMAGE CHECK - ROOT DIRECTORY ENTRY VALIDATION")
    print("=" * 60)

    if not IMG_PATH.is_file():
        print(f"\x1b[91mFehler: Image nicht gefunden: {IMG_PATH}\x1b[0m")
        return 1

    with open(IMG_PATH, "rb") as f:
        data = bytearray(f.read())

    all_ok = True

    for label, expected_83 in TARGETS.items():
        target_bytes = expected_83.encode("ascii")
        found_offset = None

        for off in range(ROOT_START, ROOT_START + ROOT_SIZE, 32):
            entry = data[off : off + 32]
            first_byte = entry[0]
            if first_byte == 0x00:
                break
            if first_byte == 0xE5:
                continue
            if bytes(entry[0:11]) == target_bytes:
                found_offset = off
                break

        if found_offset is None:
            print(f"\x1b[91mFehler: {label} ({expected_83}) nicht im Root-Verzeichnis gefunden!\x1b[0m")
            all_ok = False
            continue

        entry = data[found_offset : found_offset + 32]
        name_83 = entry[0:11].decode("ascii", errors="replace")
        attrs = entry[11]
        fat_time = struct.unpack("<H", entry[22:24])[0]
        fat_date = struct.unpack("<H", entry[24:26])[0]
        first_cluster = struct.unpack("<H", entry[26:28])[0]
        size = struct.unpack("<I", entry[28:32])[0]

        ok = True
        if name_83 != expected_83:
            print(f"Fehler: 8.3-Name nicht korrekt (erwartet '{expected_83}', gefunden '{name_83}')")
            ok = False
            all_ok = False
        if first_cluster <= 1:
            print(f"Fehler: Startcluster {first_cluster} ist nicht > 1")
            ok = False
            all_ok = False
        if size <= 0:
            print(f"Fehler: Dateigroesse {size} ist nicht > 0")
            ok = False
            all_ok = False

        # FAT12-Datum und -Zeit dekodieren
        day = fat_date & 0x1F
        month = (fat_date >> 5) & 0x0F
        year = 1980 + ((fat_date >> 9) & 0x7F)
        sec = (fat_time & 0x1F) * 2
        minute = (fat_time >> 5) & 0x3F
        hour = (fat_time >> 11) & 0x1F
        ts_str = f"{day:02d}.{month:02d}.{year:04d} {hour:02d}:{minute:02d}:{sec:02d}"

        status = "\x1b[92mOK\x1b[0m" if ok else "\x1b[91mFEHLER\x1b[0m"
        print(
            f"{status} {label}: 8.3='{name_83}', Attr=0x{attrs:02X}, "
            f"Cluster={first_cluster}, Size={size}, TS={ts_str}"
        )

    # Bootsektor- und Image-Groesse pruefen
    boot = data[0:SECTOR]
    boot_sig = struct.unpack("<H", boot[510:512])[0]
    expected_img_size = SECTOR * TOTAL_SECTORS
    actual_img_size = os.path.getsize(IMG_PATH)

    print(f"\n\x1b[94mBootsektor:\x1b[0m {len(boot)} Bytes (erwartet: {SECTOR}), Signatur=0x{boot_sig:04X}")
    if len(boot) == SECTOR and boot_sig == 0xAA55:
        print("\x1b[92mBootsektor gueltig\x1b[0m")
    else:
        print("\x1b[91mBootsektor UNGUELTIG!\x1b[0m")
        all_ok = False

    print(f"\x1b[94mImage-Groesse:\x1b[0m {actual_img_size} Bytes ({actual_img_size // SECTOR} Sektoren)")
    if actual_img_size != expected_img_size:
        print(f"\x1b[91mErwartet: {expected_img_size} Bytes ({TOTAL_SECTORS} Sektoren)\x1b[0m")
        all_ok = False

    print("\n" + "=" * 60)
    if all_ok:
        print("ALLES IST IN ORDER - FAT12 IMAGE GUELTIG!")
        return 0
    else:
        print("FEHLER DETEKTIERT - Bitte neu bauen und testen.")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())