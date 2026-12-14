@echo off
setlocal enabledelayedexpansion

set "ROOT_DIR=%~dp0"
if "%ROOT_DIR:~-1%"=="\" set "ROOT_DIR=%ROOT_DIR:~0,-1%"

set "WATCOM=D:\WATCOM"
set "PATH=%WATCOM%\BINNT;%WATCOM%\BINW;C:\Windows\System32;C:\Windows;%PATH%"

set "SRC_DIR=%ROOT_DIR%\src"
set "SCRIPTS_DIR=%ROOT_DIR%\scripts"
set "OBJ_DIR=%ROOT_DIR%\obj"
set "BUILD_DIR=%ROOT_DIR%\build"
set "IMG_DIR=%ROOT_DIR%\img"
set "IMG_OUT=%IMG_DIR%\klutech_dos_02701_144m.img"
set "BUILD_PY=%SCRIPTS_DIR%\build_os.py"

if not exist "%OBJ_DIR%" mkdir "%OBJ_DIR%"
if not exist "%BUILD_DIR%" mkdir "%BUILD_DIR%"
if not exist "%IMG_DIR%" mkdir "%IMG_DIR%"

echo [1/2] Starte Python-Build (%BUILD_PY%)...
python "%BUILD_PY%"
if errorlevel 1 goto :error

echo [2/2] Setze Final-Zeitstempel auf 28.05.1986 01:31...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ts = Get-Date -Year 1986 -Month 5 -Day 28 -Hour 1 -Minute 31 -Second 0;" ^
  "$targets = @('%IMG_OUT%', '%BUILD_DIR%\boot.bin', '%BUILD_DIR%\KHIO.SYS', '%BUILD_DIR%\KHDOS.SYS', '%BUILD_DIR%\KHCOMMAND.COM');" ^
  "foreach ($p in $targets) { if (Test-Path -LiteralPath $p) { $item = Get-Item -LiteralPath $p; $item.CreationTime = $ts; $item.LastWriteTime = $ts; $item.LastAccessTime = $ts } }"
if errorlevel 1 goto :error

echo Build und Zeitstempel (28.05.1986 01:31) erfolgreich abgeschlossen: "%IMG_OUT%"
exit /b 0

:error
echo FEHLER: Build oder Zeitstempel abgebrochen.
exit /b 1
```[cite: 11]

Läuft `./build.bat` damit fehlerfrei durch und zeigt `check_image.py` anschließend bei allen Einträgen `28.05.1986 01:31:00`?