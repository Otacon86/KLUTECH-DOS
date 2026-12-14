; KEYBOARD.ASM - Grundlegender Tastaturtreiber f?r KLUTECH-DOS
; MS-DOS 6 Stil: KEYB GR,,KEYBOARD.SYS
;
; Dieser Modul stellt die Basis f?r die Tastaturunterst?tzung bereit.
; Sp?ter soll er das Lesen von Tastatureingaben und das Laden von
; KEYBOARD.SYS erm?glichen.
;
; Build mit: wasm -0 keyboard.asm und wlink format raw bin name KEYBOARD.SYS file keyboard.obj

 .386
 _TEXT SEGMENT USE16 PARA PUBLIC 'CODE'
 ASSUME CS:_TEXT, DS:_TEXT, ES:_TEXT, SS:_TEXT
 ORG 0000h

start:
    ; TODO: Initialisierung der Tastatur
    ; Sp?ter: Installierung von INT 16h Handler, Laden von KEYBOARD.SYS

halt_loop:
    cli
halt_label:
    hlt
    jmp short halt_label

_TEXT ENDS
END start
