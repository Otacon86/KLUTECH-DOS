; ============================================================================
; KHKEYB.COM - German keyboard TSR (Terminate and Stay Resident)
; ORG 0100h - COM-Programm, startet bei 0100h
; Ziel: Deutsches Tastaturlayout (Y/Z-Tausch, deutsche Zeichen),
; Hook des Tastatur-Interrupts (INT 9) und residenter Verbleib im Speicher.
; Assembler: Open Watcom wasm.exe (-0), Linker: wlink format raw bin.
; ============================================================================
.386
_TEXT SEGMENT USE16 PARA PUBLIC 'CODE'
ASSUME CS:_TEXT, DS:_TEXT, ES:_TEXT, SS:_TEXT
ORG 0100h

start:
    cli
    ; ----- Speichern des originalen INT 9 Vectors -----
    push es
    mov ax, 3509h          ; DOS: Get interrupt vector (function 35h, subfunction 09h)
    int 21h
    pop es
    ; Jetzt: ES:BX zeigt auf den ursprünglichen INT-9-Handler
    mov [old_seg], es
    mov [old_off], bx

    ; ----- Installieren des neuen INT 9 Handlers -----
    cli
    mov dx, offset kh9_handler
    mov ax, 2509h          ; DOS: Set interrupt vector (function 25h, subfunction 09h)
    int 21h
    sti

    ; ----- Resident bleiben (Terminate and Stay Resident) -----
    ; AH=31h, CX = Anzahl der zu behaltenden Paragraphen (1 Paragraph = 16 Bytes)
    mov ah, 31h
    mov cx, 1              ; 1 Paragraph behalten
    int 21h

    ; Sollten wir hier ankommen (sollte nicht passieren), Prozess beenden
    hlt
    jmp short $

; ==============================================================================
; Neuer Tastatur-Interrupt-Handler (INT 9)
; ==============================================================================
kh9_handler:
    pushf
    push ax
    push bx
    push cx
    push dx
    push es
    push ds

    ; Tastatur-Statuswort einlesen (Port 60h)
    in al, 60h

    ; --- Einfacher Y/Z-Tausch (Scan-Codes) ---
    ; Scan-Code 0x1A = Y (US), 0x2C = Z (US)
    ; Im Deutschen sind Y und Z vertauscht.
    cmp al, 0x1A
    jz map_y_to_z
    cmp al, 0x2C
    jz map_z_to_y

    ; Fuer alle anderen Scan-Codes: unbehandelt lassen (durchreichen)
    jmp short return_handler

map_y_to_z:
    mov al, 0x2C          ; Z-Scan-Code zurueckgeben
    jmp short return_handler

map_z_to_y:
    mov al, 0x1A          ; Y-Scan-Code zurueckgeben
    jmp short return_handler

return_handler:
    ; Register wiederherstellen
    pop ds
    pop es
    pop dx
    pop cx
    pop bx
    pop ax
    popf
    iret

; ==============================================================================
; Datenbereich
; ==============================================================================
old_seg   dw ?   ; Segment des ursprünglichen INT 9
old_off   dw ?   ; Offset des ursprünglichen INT 9

; Deutsches Scan-Code zu ASCII Mapping (Teilmenge)
; Format: Scan-Code -> ASCII-Byte (0 wenn unverändert)
german_map db 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0 ; placeholder

_TEXT ENDS
END start