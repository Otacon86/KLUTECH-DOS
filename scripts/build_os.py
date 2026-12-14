"""
KLUTECH-DOS v0.2701 - Build-Skript fuer boot.bin, KHIO.SYS, KHDOS.SYS und KHCOMMAND.COM
Assembliert mit Open Watcom wasm.exe (-0), linkt mit wlink.exe und erstellt das FAT12-Image via mkfat12.py.
"""

import datetime
import os
import shutil
import subprocess
import sys
import time


SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_ROOT = os.path.abspath(os.path.join(SCRIPT_DIR, ".."))


def resolve_watcom_tool(exe_name: str, default_path: str) -> str:
    if os.path.isfile(default_path):
        return default_path
    watcom_env = os.environ.get("WATCOM")
    if watcom_env:
        candidate = os.path.join(watcom_env, "BINNT", exe_name)
        if os.path.isfile(candidate):
            return candidate
    found = shutil.which(exe_name)
    return found if found else default_path


WASM_PATH = resolve_watcom_tool("wasm.exe", r"D:\watcom\binnt\wasm.exe")
WLINK_PATH = resolve_watcom_tool("wlink.exe", r"D:\watcom\binnt\wlink.exe")
MKFAT_SCRIPT = os.path.join(SCRIPT_DIR, "mkfat12.py")

SRC_DIR = os.path.join(PROJECT_ROOT, "src")
OBJ_DIR = os.path.join(PROJECT_ROOT, "obj")
BUILD_DIR = os.path.join(PROJECT_ROOT, "build")
IMG_DIR = os.path.join(PROJECT_ROOT, "img")
IMG_PATH = os.path.join(IMG_DIR, "klutech_dos_02701_144m.img")

SECTOR_SIZE = 512

TARGETS = [
    (os.path.join(SRC_DIR, "boot", "boot.asm"), "boot.obj", "boot.bin", True),
    (os.path.join(SRC_DIR, "tools", "khformat.asm"), "khformat.obj", "KHFORMAT.COM", False),
    (os.path.join(SRC_DIR, "tools", "khpm.asm"), "khpm.obj", "KHPM.COM", False),
    (os.path.join(SRC_DIR, "khio", "khio.asm"), "khio.obj", "KHIO.SYS", False),
    (os.path.join(SRC_DIR, "khdos", "khdos.asm"), "khdos.obj", "KHDOS.SYS", False),
    (os.path.join(SRC_DIR, "khcommand", "khcommand.asm"), "khcommand.obj", "KHCOMMAND.COM", False),
    (os.path.join(SRC_DIR, "khkeyb", "khkeyb.asm"), "khkeyb.obj", "KHKEYB.COM", False),
    (os.path.join(SRC_DIR, "khdos", "KEYBOARD.ASM"), "keyboard.obj", "KEYBOARD.SYS", False),
]


def ensure_dirs() -> None:
    os.makedirs(OBJ_DIR, exist_ok=True)
    os.makedirs(BUILD_DIR, exist_ok=True)
    os.makedirs(IMG_DIR, exist_ok=True)


def move_stray_obj_files(obj_name: str) -> str:
    """Sammelt .obj-Dateien aus Projekt-Root oder build/ ein und legt sie in obj/ ab."""
    target_obj = os.path.join(OBJ_DIR, obj_name)
    search_dirs = [PROJECT_ROOT, BUILD_DIR]

    for folder in search_dirs:
        if not os.path.isdir(folder):
            continue
        for fname in os.listdir(folder):
            if fname.lower().endswith(".obj"):
                src_candidate = os.path.join(folder, fname)
                dst_candidate = os.path.join(OBJ_DIR, fname)
                if os.path.abspath(src_candidate) == os.path.abspath(dst_candidate):
                    continue
                if os.path.exists(dst_candidate):
                    os.remove(dst_candidate)
                shutil.move(src_candidate, dst_candidate)
                print(f"  Verschoben: {fname} -> {dst_candidate}")

    if not os.path.isfile(target_obj):
        raise FileNotFoundError(f".obj-Datei nicht gefunden nach wasm: {target_obj}")

    return target_obj


def assemble_asm(src_asm: str, obj_name: str) -> str:
    """Assembliert eine .asm-Datei mit wasm.exe im Arbeitsverzeichnis obj/."""
    if not os.path.isfile(src_asm):
        raise FileNotFoundError(f"Quell-ASM nicht gefunden: {src_asm}")

    cmd = [WASM_PATH, "-0", src_asm]
    print(f"  WASM: {subprocess.list2cmdline(cmd)} (cwd={OBJ_DIR})")

    result = subprocess.run(cmd, cwd=OBJ_DIR, capture_output=True, text=True)
    if result.stdout and result.stdout.strip():
        for line in result.stdout.strip().splitlines():
            print(f"    {line}")

    if result.returncode != 0:
        err_out = (result.stderr or result.stdout or "kein Fehlerausgang").strip()
        raise RuntimeError(
            f"wasm.exe fehlgeschlagen fuer {src_asm} (code {result.returncode}):\n{err_out}"
        )

    return move_stray_obj_files(obj_name)


def build_lnk_content(output_path: str, obj_path: str) -> str:
    """Erzeugt den Inhalt einer .lnk-Steuerdatei fuer Open Watcom wlink."""
    out_win = output_path.replace("/", "\\")
    obj_win = obj_path.replace("/", "\\")

    lines = [
        "format raw bin",
        "option quiet",
        f"name {out_win}",
        f"file {obj_win}",
    ]
    return "\r\n".join(lines) + "\r\n"


def link_binary(obj_path: str, output_name: str) -> str:
    """Linkt eine .obj-Datei mit wlink.exe direkt nach build/<output_name>."""
    output_path = os.path.join(BUILD_DIR, output_name)
    lnk_path = os.path.join(OBJ_DIR, f"{output_name}.lnk")

    lnk_content = build_lnk_content(output_path, obj_path)
    with open(lnk_path, "w", encoding="ascii", newline="") as f:
        f.write(lnk_content)

    cmd = [WLINK_PATH, f"@{lnk_path}"]
    print(f"  WLINK: {subprocess.list2cmdline(cmd)}")

    result = subprocess.run(cmd, cwd=OBJ_DIR, capture_output=True, text=True)
    if result.stdout and result.stdout.strip():
        for line in result.stdout.strip().splitlines():
            print(f"    {line}")

    if result.returncode != 0:
        err_out = (result.stderr or result.stdout or "kein Fehlerausgang").strip()
        raise RuntimeError(
            f"wlink.exe fehlgeschlagen fuer {output_name} (code {result.returncode}):\n{err_out}"
        )

    if not os.path.isfile(output_path):
        raise FileNotFoundError(f"Ziel-Binary nicht erzeugt: {output_path}")

    return output_path


def normalize_boot_sector(boot_path: str) -> int:
    """Stellt sicher, dass boot.bin exakt 512 Bytes gross ist."""
    with open(boot_path, "rb") as f:
        data = f.read()

    size = len(data)
    if size == SECTOR_SIZE:
        return size

    if size < SECTOR_SIZE:
        raise ValueError(f"boot.bin ist zu klein ({size} Bytes, erwartet {SECTOR_SIZE} Bytes).")

    tail = data[SECTOR_SIZE:]
    sig = data[510:512]
    print(f"  WARNUNG: boot.bin hat {size} Bytes (+{len(tail)} Bytes Ueberhang). Signatur[510:512]={sig.hex()}")
    if any(b != 0 for b in tail):
        print(f"  HINWEIS: Ueberhang-Bytes sind nicht null: {tail.hex()}")

    trimmed = data[:SECTOR_SIZE]
    with open(boot_path, "wb") as f:
        f.write(trimmed)

    print(f"  boot.bin auf exakt {SECTOR_SIZE} Bytes gekuerzt.")
    return SECTOR_SIZE


def run_mkfat12(boot_bin: str) -> None:
    """Erstellt das 1,44-MB-FAT12-Image ueber mkfat12.py."""
    if not os.path.isfile(MKFAT_SCRIPT):
        raise FileNotFoundError(f"mkfat12.py nicht gefunden: {MKFAT_SCRIPT}")
    if not os.path.isfile(boot_bin):
        raise FileNotFoundError(f"boot.bin nicht gefunden: {boot_bin}")

    cmd = [sys.executable, MKFAT_SCRIPT, BUILD_DIR, IMG_PATH, boot_bin]
    print(f"  MKFAT12: {subprocess.list2cmdline(cmd)}")

    result = subprocess.run(cmd, cwd=PROJECT_ROOT, capture_output=True, text=True)
    if result.stdout and result.stdout.strip():
        for line in result.stdout.strip().splitlines():
            print(f"    {line}")

    if result.returncode != 0:
        err_out = (result.stderr or result.stdout or "kein Fehlerausgang").strip()
        raise RuntimeError(
            f"mkfat12.py fehlgeschlagen (code {result.returncode}):\n{err_out}"
        )


def apply_final_timestamps(paths: list[str]) -> None:
    """Setzt Aenderungs- und Zugriffszeit auf 28.05.1986 01:31:00 (lokale Zeit)."""
    dt = datetime.datetime(1986, 5, 28, 1, 31, 0)
    ts = time.mktime(dt.timetuple())
    for p in paths:
        if os.path.isfile(p):
            os.utime(p, (ts, ts))


def main() -> int:
    print("=" * 60)
    print("KLUTECH-DOS v0.2701 - Build")
    print("=" * 60)

    ensure_dirs()

    print("\n[1/4] Assemblieren mit wasm.exe...")
    assembled = {}
    for src_asm, obj_name, out_name, is_boot in TARGETS:
        obj_path = assemble_asm(src_asm, obj_name)
        assembled[out_name] = (obj_path, is_boot)

    print("\n[2/4] Linken mit wlink.exe nach build/...")
    built_files = {}
    for _, _, out_name, _ in TARGETS:
        obj_path, _ = assembled[out_name]
        out_path = link_binary(obj_path, out_name)
        built_files[out_name] = out_path
        print(f"  Erstellt: {out_path} ({os.path.getsize(out_path)} Bytes)")

    print("\n[3/4] Pruefe Bootsektor boot.bin...")
    boot_path = built_files["boot.bin"]
    boot_size = normalize_boot_sector(boot_path)
    print(f"  boot.bin Groesse: {boot_size} Bytes")

    # Kopiere CONFIG.SYS in das Build-Verzeichnis, damit mkfat12.py es im Root-Verzeichnis aufnimmt
    config_src = os.path.join(SRC_DIR, "khdos", "CONFIG.SYS")
    config_dst = os.path.join(BUILD_DIR, "CONFIG.SYS")
    if os.path.isfile(config_src):
        shutil.copy2(config_src, config_dst)
        print(f"  Kopiert: CONFIG.SYS -> {config_dst}")
    else:
        print(f"  Hinweis: CONFIG.SYS nicht gefunden unter {config_src}")

    print("\n[4/4] Erstelle 1.44-MB-FAT12-Image...")
    run_mkfat12(boot_path)

    apply_final_timestamps([IMG_PATH, *built_files.values()])

    print("\nFERTIG!")
    print(f"Image: {IMG_PATH}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print(f"\nFEHLER: {exc}", file=sys.stderr)
        sys.exit(1)