WATCOM := D:\WATCOM
WASM := $(WATCOM)\BINNT\wasm.exe
WLINK := $(WATCOM)\BINNT\wlink.exe
PYTHON := python

SRC_DIR := src
OBJ_DIR := obj
BUILD_DIR := build
IMG_DIR := img
SCRIPTS_DIR := scripts

IMG_OUT := $(IMG_DIR)\klutech_dos_02701_144m.img

.PHONY: all dirs img clean

all: img

dirs:
	@if not exist "$(OBJ_DIR)" mkdir "$(OBJ_DIR)"
	@if not exist "$(BUILD_DIR)" mkdir "$(BUILD_DIR)"
	@if not exist "$(IMG_DIR)" mkdir "$(IMG_DIR)"

$(OBJ_DIR)\boot.obj: $(SRC_DIR)\boot\boot.asm | dirs
	"$(WASM)" -0 -fo="$@" "$<"

$(BUILD_DIR)\boot.bin: $(OBJ_DIR)\boot.obj | dirs
	"$(WLINK)" format raw bin option quiet, offset=0x7C00 file "$<" name "$@"

$(OBJ_DIR)\khio.obj: $(SRC_DIR)\khio\khio.asm | dirs
	"$(WASM)" -0 -fo="$@" "$<"

$(BUILD_DIR)\KHIO.SYS: $(OBJ_DIR)\khio.obj | dirs
	"$(WLINK)" format raw bin option quiet file "$<" name "$@"

$(OBJ_DIR)\khdos.obj: $(SRC_DIR)\khdos\khdos.asm | dirs
	"$(WASM)" -0 -fo="$@" "$<"

$(BUILD_DIR)\KHDOS.SYS: $(OBJ_DIR)\khdos.obj | dirs
	"$(WLINK)" format raw bin option quiet file "$<" name "$@"

$(OBJ_DIR)\khcommand.obj: $(SRC_DIR)\khcommand\khcommand.asm | dirs
	"$(WASM)" -0 -fo="$@" "$<"

$(BUILD_DIR)\KHCOMMAND.COM: $(OBJ_DIR)\khcommand.obj | dirs
	"$(WLINK)" format raw bin option quiet file "$<" name "$@"

img: $(BUILD_DIR)\boot.bin $(BUILD_DIR)\KHIO.SYS $(BUILD_DIR)\KHDOS.SYS $(BUILD_DIR)\KHCOMMAND.COM | dirs
	$(PYTHON) "$(SCRIPTS_DIR)\mkfat12.py" "$(BUILD_DIR)" "$(IMG_OUT)" "$(BUILD_DIR)\boot.bin"

clean:
	@if exist "$(OBJ_DIR)\*.obj" del /Q "$(OBJ_DIR)\*.obj"
	@if exist "$(BUILD_DIR)\*.*" del /Q "$(BUILD_DIR)\*.*"
	@if exist "$(IMG_OUT)" del /Q "$(IMG_OUT)"