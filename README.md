KLUTECH-DOS v0.2701

Modulares 16-Bit-386-Betriebssystem im Stil von MS-DOS 6.0 bis 6.22, 
assembliert mit Open Watcom v2 (wasm.exe, wlink.exe) und 
getestet in 86Box auf einem 1,44-MB-FAT12-Diskettenimage.

Projektstruktur

src/boot/boot.asm – Bootsektor (boot.bin, 512 Bytes, Videomodus 03h)

src/khio/khio.asm – Basis-I/O-Schicht (KHIO.SYS)

src/khdos/khdos.asm – Kernel-Schicht und CONFIG.SYS-Grundgerüst (KHDOS.SYS)

src/khcommand/khcommand.asm – Befehlsinterpreter (KHCOMMAND.COM)

src/khkeyb/ – Tastaturunterstützung (GR, KEYBOARD.SYS / Übergang zu KHKEYB.COM als TSR)

src/tools/khformat.asm – Formatier-Werkzeug (KHFORMAT.COM)

src/tools/khpm.asm – Partitions-/Datenträger-Werkzeug (KHPM.COM)

scripts/build_os.py – Build-Pipeline (wasm.exe + wlink.exe mit format raw bin)

scripts/mkfat12.py – Erzeugt img/klutech_dos_02701_144m.img (1,44 MB FAT12)

scripts/check_image.py – Prüft Struktur und Dateien im FAT12-Image

build.bat – Startet den kompletten Build unter Windows

Voraussetzungen & Build

Windows mit Open Watcom v2 (D:\watcom\binnt\wasm.exe und wlink.exe oder über WATCOM / PATH)

Python 3

86Box zum Testen des Diskettenimages

.\build.bat
python scripts\check_image.py


Das erzeugte Image liegt anschließend unter img\klutech_dos_02701_144m.img.

Aktueller Stand

Bootkette (boot.bin -> KHIO.SYS -> KHDOS.SYS -> KHCOMMAND.COM) startet sauber bis zum Prompt A:\>.

Grundgerüst für CONFIG.SYS, KEYBOARD.SYS und Tastaturanpassung ist angelegt.

DIR (inklusive /P-Seitenpause und CHS-Lesen ab LBA 19 für 1,44-MB-FAT12) ist in Überarbeitung.

Bekannte Fehler & offene Baustellen (KHFORMAT & KHPM)

KHFORMAT (src/tools/khformat.asm -> KHFORMAT.COM)

Build-/Image-Einbindung: Muss als Target in scripts/build_os.py (TARGETS) und in scripts/mkfat12.py eingetragen 
sein, damit KHFORMAT.COM automatisch gebaut und im FAT12-Root abgelegt wird.

.COM-Startlayout: Als .COM-Programm muss ORG 0100h sowie CS = DS = ES eingehalten werden; 
Abweichungen zu ORG 0000h (wie bei .SYS/.BIN-Modulen) führen zu falschen Text- und Daten-Offsets.

Rücksprung & Laufwerkszugriff: Sauberes Beenden zurück zu KHCOMMAND.COM sowie 
abgesicherte INT 13h-Schreib-/Leseprüfungen (inklusive Fehlercode-Ausgabe bei Carry-Flag) 
stehen noch zur Verifikation in 86Box aus.

KHPM (src/tools/khpm.asm -> KHPM.COM)

Build-/Image-Einbindung: Muss analog zu KHFORMAT.COM in scripts/build_os.py 
und scripts/mkfat12.py aufgenommen werden (Dateiendung im Repo ist .asm, nicht .ash).

.COM-Startlayout & Segmente: Ebenfalls ORG 0100h und konsistente Segmentregister prüfen, 
bevor Zugriffe auf Sektorpuffer erfolgen.

MBR-/Partitionszugriff (DL=80h): Beim Testen auf Festplattenimages in 86Box müssen INT 13h-Fehlercodes sauber 
abgefangen werden, falls keine HDD eingebunden oder noch keine Partitionstabelle vorhanden ist.

Weitere offene Punkte

KHKEYB: Umbau vom Stub hin zu einem residenten KHKEYB.COM (TSR) mit deutschem Layout (GR) und Auswertung von KEYBOARD.SYS.

KHCOMMAND.COM: Vollständige FAT12-Verzeichnisausgabe für DIR und DIR /P sowie weitere interne MS-DOS-6.22-Befehle.