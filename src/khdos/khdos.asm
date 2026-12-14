; ============================================================================
; KLUTECH-DOS v0.2701 - DOS-Kern (KHDOS.SYS)
; Zielsegment: 2000h (erhaelt Startlaufwerk in DL von KHIO.SYS)
; Laedt KHCOMMAND.COM nach 3000h:0000h und uebergibt Steuerung mit DL
; ============================================================================

NAME khdos

.386
_TEXT SEGMENT USE16 PARA PUBLIC 'CODE'
    ASSUME CS:_TEXT, DS:_TEXT, ES:_TEXT, SS:_TEXT
    ORG 0000h

KHDOS_SEG    EQU 2000h
KHCMD_SEG    EQU 3000h
KHCMD_OFF    EQU 0000h

start:
    cli
    mov ax, KHDOS_SEG
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0FFF0h
    sti
    cld

    cmp dl, 80h
    jae short default_drive
    mov byte ptr [current_drive], dl
    jmp short drive_ready

default_drive:
    mov byte ptr [current_drive], 00h

drive_ready:
    mov si, offset msg_banner
    call print_asciiz

    call khdos_load_khcommand
    jc short khcmd_fail

    mov si, offset msg_start_cmd
    call print_asciiz

    cli
    mov dl, byte ptr [current_drive]
    mov ax, KHCMD_SEG
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0FFF0h
    sti

    push KHCMD_SEG
    push KHCMD_OFF
    retf

khcmd_fail:
    mov si, offset msg_no_cmd
    call print_asciiz

halt_loop:
    cli
halt_label:
    hlt
    jmp short halt_label

khdos_load_khcommand proc near
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es

    mov ax, 1
    mov cx, 9
    mov bx, offset fat_buf
    call read_lba_khdos
    jc short cmd_err_exit

    mov ax, 19
    mov cx, 14
    mov bx, offset root_buf
    call read_lba_khdos
    jc short cmd_err_exit

    mov cx, 224
    mov di, offset root_buf

search_cmd_loop:
    push cx
    push di
    mov si, offset khcmd_filename
    mov cx, 11
    repe cmpsb
    pop di
    pop cx
    je short found_cmd_entry

    add di, 32
    loop search_cmd_loop
    jmp short cmd_err_exit

found_cmd_entry:
    mov ax, word ptr [di + 1Ah]
    cmp ax, 0002h
    jb short cmd_err_exit

    mov dx, KHCMD_SEG
    mov es, dx
    mov bx, KHCMD_OFF

cmd_cluster_loop:
    cmp ax, 0FF8h
    jae short cmd_load_done
    cmp ax, 0FF7h
    je short cmd_err_exit
    cmp ax, 0002h
    jb short cmd_err_exit

    push ax
    sub ax, 2
    add ax, 33
    mov cx, 1
    call read_lba_es
    pop ax
    jc short cmd_err_exit

    add bx, 512
    jnc short no_cmd_seg_wrap
    xor bx, bx
    mov dx, es
    add dx, 1000h
    mov es, dx

no_cmd_seg_wrap:
    call next_fat12_cluster
    jmp short cmd_cluster_loop

cmd_load_done:
    clc
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

cmd_err_exit:
    stc
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
khdos_load_khcommand endp

next_fat12_cluster proc near
    push bx
    push cx
    push si

    mov cx, ax
    mov bx, ax
    shr bx, 1
    add bx, cx
    mov si, offset fat_buf
    mov ax, word ptr [si + bx]

    test cx, 1
    jz short fat_even
    shr ax, 4
    jmp short fat_out

fat_even:
    and ax, 0FFFh

fat_out:
    pop si
    pop cx
    pop bx
    ret
next_fat12_cluster endp

read_lba_khdos proc near
    push es
    push ax
    mov ax, KHDOS_SEG     ; 2000h
    mov es, ax
    pop ax
    call read_lba_es
    pop es
    ret
read_lba_khdos endp

read_lba_es proc near
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push bp

    mov di, cx
    mov si, ax

sec_loop:
    test di, di
    jz short sec_ok

    mov ax, si
    xor dx, dx
    push bx
    mov bx, 18
    div bx
    pop bx
    inc dl
    mov cl, dl

    xor dx, dx
    push bx
    mov bx, 2
    div bx
    pop bx
    mov ch, al
    mov dh, dl

    mov dl, byte ptr [current_drive]
    mov ax, 0201h
    mov bp, 3

sec_retry:
    push ax
    push bx
    int 13h
    pop bx
    pop ax
    jnc short sec_step
    push ax
    push bx
    xor ah, ah
    int 13h
    pop bx
    pop ax
    dec bp
    jnz short sec_retry
    stc
    jmp short sec_exit

sec_step:
    add bx, 512
    inc si
    dec di
    jmp short sec_loop

sec_ok:
    clc

sec_exit:
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
read_lba_es endp

print_asciiz proc near
    push ax
    push bx
    push si
    xor bx, bx

pa_loop:
    lodsb
    test al, al
    jz short pa_done
    mov ah, 0Eh
    mov bh, 00h
    int 10h
    jmp short pa_loop

pa_done:
    pop si
    pop bx
    pop ax
    ret
print_asciiz endp

current_drive   db 00h
khcmd_filename  db "KHCOMMANCOM"

msg_banner      db "KLUTECH-DOS v0.2701 [KHDOS.SYS]", 0Dh, 0Ah, 0
msg_start_cmd   db "Starte KHCOMMAND.COM...", 0Dh, 0Ah, 0
msg_no_cmd      db "Fehler: KHCOMMAND.COM nicht gefunden oder Lesefehler!", 0Dh, 0Ah, 0

fat_buf         db 4608 dup(0)
root_buf        db 7168 dup(0)

; ============================================================
; CONFIG.SYS Parser Grundgerüst (KHDOS.SYS)
; Erkannt: Kommentarzeilen (';' oder 'REM'), leere Zeilen,
; Schlüsselwörter COUNTRY=, DEVICE=, KEYB
; ============================================================

; Strings für die Ausgabe (liegen im Datenbereich von KHDOS.SYS)
msg_config_loaded db "CONFIG.SYS geladen", 0Dh, 0Ah, 0
msg_keyword_country db "Kommando COUNTRY= erkannt", 0Dh, 0Ah, 0
msg_keyword_device db "Kommando DEVICE= erkannt", 0Dh, 0Ah, 0
msg_keyword_keyb db "Kommando KEYB erkannt", 0Dh, 0Ah, 0

; Stub: Einfacher Parser-Einstieg
; Liefert zurück nach Aufruf zur Hauptroutine.
khdos_parse_config_stub proc near
    mov si, offset msg_config_loaded
    call print_asciiz
    ret
khdos_parse_config_stub endp

;================================================================
; Rest des Quelltextes folgt unten
;================================================================
_TEXT ENDS
END start