#!/usr/bin/env python3
import os

keyboard_asm = """; KEYBOARD.ASM - Grundlegender Tastaturtreiber für KLUTECH-DOS
; MS-DOS 6 Stil: KEYB GR,,KEYBOARD.SYS
;
; Dieser Modul stellt die Basis für die Tastaturunterstützung bereit.
; Liest Tastatureingaben über BIOS Port 0x60 und liefert Scancodes zurück.
;
; Build mit: wasm -0 keyboard.asm und wlink format raw bin name KEYBOARD.SYS file keyboard.obj

 .386
 _TEXT SEGMENT USE16 PARA PUBLIC "CODE"
 ASSUME CS:_TEXT, DS:_TEXT, ES:_TEXT, SS:_TEXT
 ORG 0000h

; Tastatur-Status-Flaggen
 KEYB_KEY_AVAILABLE equ 0x01

start:
    ; Initialisierung des Tastatur-Treibers
    push ax
    push bx

    ; Tastatur-Controller aktivieren
    mov al, 0xAE
    out 0x64, al

    ; Tastatur-Status prüfen
    call taste_prüfen

    ; Wenn Taste verfügbar, Scancode lesen
    test al, KEYB_KEY_AVAILABLE
    jz short $+2
    in al, 0x60

    ; Zurück zur Hauptschleife
    jmp short start

halt_loop:
    cli
halt_label:
    hlt
    jmp short halt_label

; -------------------------------------------------------
; taste_prüfen - Prüft, ob eine Taste verfügbar ist
; Returns: AL = 0x00 wenn keine Taste, 0x01 wenn Taste verfügbar
; -------------------------------------------------------
taste_prüfen proc near
    pushf
    push ax

    ; Tastatur-Status-Byte an Adresse 0x417 lesen
    mov al, byte ptr [0x417]

    ; Bit 0 = 1 bedeutet, Taste ist im Puffer
    test al, 0x01
    jz short taste_nicht_vorhanden

    mov al, 0x01        ; Taste verfügbar
    jmp short taste_fertig

taste_nicht_vorhanden:
    xor al, al          ; Keine Taste verfügbar

taste_fertig:
    popf
    pop ax
    ret
taste_prüfen endp

; -------------------------------------------------------
; taste_lesen - Liest einen Scancode von der Tastatur
; Returns: AL = Scancode, AH = 00h
; -------------------------------------------------------
taste_lesen proc near
    push ax

 Wiederholung:
    call taste_prüfen
    test al, al
    jz short Wiederholung

    ; Scancode von Port 0x60 lesen
    in al, 0x60

    pop ax
    ret
taste_lesen endp

_TEXT ENDS
END start
"""

# Write the file
target_path = r'd:\DEV\KLUTECH-DOS\src\khdos\KEYBOARD.ASM'
with open(target_path, 'w', encoding='utf-8') as f:
    f.write(keyboard_asm)

print(f"KEYBOARD.ASM geschrieben: {os.path.getsize(target_path)} Bytes")