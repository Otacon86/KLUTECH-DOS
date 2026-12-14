import os
import sys

SECTOR_SIZE = 512
TOTAL_SECTORS = 2880          # 1.44 MB (80 Tracks * 2 Heads * 18 Sectors)
RESERVED_SECTORS = 1
NUM_FATS = 2
ROOT_ENTRIES = 224
FAT_SECTORS = 9
ROOT_DIR_SECTORS = (ROOT_ENTRIES * 32 + SECTOR_SIZE - 1) // SECTOR_SIZE  # 14
DATA_START_SECTOR = RESERVED_SECTORS + NUM_FATS * FAT_SECTORS + ROOT_DIR_SECTORS  # 33
CLUSTER_SIZE = SECTOR_SIZE    # 1 Sektor pro Cluster

# 01:31:00 -> (1 << 11) | (31 << 5) | 0 = 0x0BE0
DOS_TIME_0131 = ((1 & 0x1F) << 11) | ((31 & 0x3F) << 5) | (0 & 0x1F)
# 1986-05-28 -> ((1986 - 1980) << 9) | (5 << 5) | 28 = 0x0CBA
DOS_DATE_19860528 = (((1986 - 1980) & 0x7F) << 9) | ((5 & 0x0F) << 5) | (28 & 0x1F)


def to_83_name(filename: str) -> bytes:
    base, ext = os.path.splitext(filename.upper())
    base_clean = "".join(c for c in base if c.isalnum() or c in "_-")[:8].ljust(8)
    ext_clean = "".join(c for c in ext.lstrip(".") if c.isalnum() or c in "_-")[:3].ljust(3)
    return (base_clean + ext_clean).encode("ascii")


def set_fat12_entry(fat: bytearray, cluster: int, value: int) -> None:
    offset = (cluster * 3) // 2
    val = value & 0x0FFF
    if cluster % 2 == 0:
        fat[offset] = val & 0xFF
        fat[offset + 1] = (fat[offset + 1] & 0xF0) | ((val >> 8) & 0x0F)
    else:
        fat[offset] = (fat[offset] & 0x0F) | ((val << 4) & 0xF0)
        fat[offset + 1] = (val >> 4) & 0xFF


def build_image(src_dir: str, out_img: str, boot_bin: str) -> None:
    if not os.path.isfile(boot_bin):
        raise FileNotFoundError(f"Boot-Binary nicht gefunden: {boot_bin}")

    with open(boot_bin, "rb") as f:
        boot_data = f.read()
    if len(boot_data) != SECTOR_SIZE:
        raise ValueError(f"boot.bin muss exakt {SECTOR_SIZE} Bytes haben, hat aber {len(boot_data)} Bytes.")

    out_abs = os.path.abspath(out_img)
    os.makedirs(os.path.dirname(out_abs), exist_ok=True)
    img = bytearray(SECTOR_SIZE * TOTAL_SECTORS)

    # Bootsektor (LBA 0) schreiben und BPB-Werte auf 1.44 MB FAT12 setzen
    img[0:512] = boot_data
    img[11:13] = SECTOR_SIZE.to_bytes(2, "little")
    img[13:14] = bytes([1])
    img[14:16] = RESERVED_SECTORS.to_bytes(2, "little")
    img[16:17] = bytes([NUM_FATS])
    img[17:19] = ROOT_ENTRIES.to_bytes(2, "little")
    img[19:21] = TOTAL_SECTORS.to_bytes(2, "little")
    img[21:22] = bytes([0xF0])
    img[22:24] = FAT_SECTORS.to_bytes(2, "little")
    img[24:26] = (18).to_bytes(2, "little")
    img[26:28] = (2).to_bytes(2, "little")

    fat = bytearray(SECTOR_SIZE * FAT_SECTORS)
    fat[0] = 0xF0
    fat[1] = 0xFF
    fat[2] = 0xFF

    root_dir = bytearray(SECTOR_SIZE * ROOT_DIR_SECTORS)
    data_area = bytearray(SECTOR_SIZE * (TOTAL_SECTORS - DATA_START_SECTOR))

    next_cluster = 2
    root_idx = 0
    boot_abs = os.path.abspath(boot_bin)

    files = sorted(
        f for f in os.listdir(src_dir)
        if os.path.isfile(os.path.join(src_dir, f))
    )

    for fname in files:
        fpath = os.path.join(src_dir, fname)
        if os.path.abspath(fpath) == boot_abs:
            continue

        if root_idx >= ROOT_ENTRIES:
            raise RuntimeError("Root-Verzeichnis voll (max. 224 Eintraege).")

        with open(fpath, "rb") as f:
            data = f.read()
        size = len(data)
        name83 = to_83_name(fname)

        clusters_needed = 0 if size == 0 else ((size + CLUSTER_SIZE - 1) // CLUSTER_SIZE)
        first_cluster = next_cluster if size > 0 else 0

        for i in range(clusters_needed):
            cur = next_cluster
            next_cluster += 1
            nxt = 0xFFF if (i == clusters_needed - 1) else next_cluster

            set_fat12_entry(fat, cur, nxt)

            chunk = data[i * CLUSTER_SIZE:(i + 1) * CLUSTER_SIZE]
            data_offset = (cur - 2) * CLUSTER_SIZE
            data_area[data_offset:data_offset + len(chunk)] = chunk

        entry = bytearray(32)
        entry[0:11] = name83
        entry[11] = 0x20  # Archiv-Attribut
        entry[22:24] = DOS_TIME_0131.to_bytes(2, "little")
        entry[24:26] = DOS_DATE_19860528.to_bytes(2, "little")
        entry[26:28] = first_cluster.to_bytes(2, "little")
        entry[28:32] = size.to_bytes(4, "little")

        root_dir[root_idx * 32:(root_idx + 1) * 32] = entry
        root_idx += 1

    # FAT1 und FAT2 schreiben
    fat1_start = RESERVED_SECTORS * SECTOR_SIZE
    fat2_start = (RESERVED_SECTORS + FAT_SECTORS) * SECTOR_SIZE
    root_start = (RESERVED_SECTORS + 2 * FAT_SECTORS) * SECTOR_SIZE
    data_start = DATA_START_SECTOR * SECTOR_SIZE

    img[fat1_start:fat1_start + len(fat)] = fat
    img[fat2_start:fat2_start + len(fat)] = fat
    img[root_start:root_start + len(root_dir)] = root_dir
    img[data_start:data_start + len(data_area)] = data_area

    with open(out_abs, "wb") as f:
        f.write(img)


def main() -> int:
    if len(sys.argv) != 4:
        print("Verwendung: python scripts\\mkfat12.py <floppy_dir> <output_img> <boot_bin>")
        return 1

    build_image(sys.argv[1], sys.argv[2], sys.argv[3])
    print("FAT12-Image erfolgreich erstellt:", sys.argv[2])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())