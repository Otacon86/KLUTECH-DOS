; ============================================================================
; KLUTECH-DOS v0.2701 - Hardware-/E/A-Lader (KHIO.SYS)
; Zieladresse: 1000h:0000h -> laedt KHDOS.SYS nach 2000h:0000h
; ============================================================================

.386
_TEXT SEGMENT USE16 PARA PUBLIC 'CODE'
    ASSUME CS:_TEXT, DS:_TEXT, ES:_TEXT, SS:_TEXT
    ORG 0000h

KHIO_SEG   EQU 1000h
KHDOS_SEG  EQU 2000h
KHDOS_OFF  EQU 0000h

start:
    cli
    mov ax, KHIO_SEG
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0FFF0h
    sti

    cmp dl, 80h
    jae short default_drive
    mov byte ptr [boot_drive], dl
    jmp short drive_ok

default_drive:
    mov byte ptr [boot_drive], 00h

drive_ok:
    mov si, offset msg_khio_start
    call print_asciiz

    call khio_load_khdos
    jc short khio_fail

    mov si, offset msg_khio_jump
    call print_asciiz

    cli
    mov dl, byte ptr [boot_drive]
    mov ax, KHDOS_SEG
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0FFF0h
    sti

    push KHDOS_SEG
    push KHDOS_OFF
    retf

khio_fail:
    mov si, offset msg_khio_err
    call print_asciiz

halt_loop:
    cli
halt_label:
    hlt
    jmp short halt_label

khio_load_khdos proc near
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
    call read_lba_khio
    jc short khdos_err_exit

    mov ax, 19
    mov cx, 14
    mov bx, offset root_buf
    call read_lba_khio
    jc short khdos_err_exit

    mov cx, 224
    mov di, offset root_buf

search_loop:
    push cx
    push di
    mov si, offset khdos_filename
    mov cx, 11
    repe cmpsb
    pop di
    pop cx
    je short found_entry

    add di, 32
    loop search_loop
    jmp short khdos_err_exit

found_entry:
    mov ax, word ptr [di + 1Ah]
    cmp ax, 0002h
    jb short khdos_err_exit

    mov dx, KHDOS_SEG
    mov es, dx
    mov bx, KHDOS_OFF

cluster_loop:
    cmp ax, 0FF8h
    jae short khdos_done

    push ax
    sub ax, 2
    add ax, 33
    mov cx, 1
    call read_lba_es
    pop ax
    jc short khdos_err_exit

    add bx, 512
    jnc short no_seg_wrap
    xor bx, bx
    mov dx, es
    add dx, 1000h
    mov es, dx

no_seg_wrap:
    call next_fat12_cluster
    jmp short cluster_loop

khdos_done:
    clc
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

khdos_err_exit:
    stc
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
khio_load_khdos endp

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

read_lba_khio proc near
    push es
    push ax
    mov ax, KHIO_SEG
    mov es, ax
    pop ax
    call read_lba_es
    pop es
    ret
read_lba_khio endp

; read_lba_es: AX = LBA, CX = Anzahl, ES:BX = Puffer (BX wird pro Sektor um 512 erhoeht)
read_lba_es proc near
    push ax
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

    mov dl, byte ptr [boot_drive]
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
    pop ax
    ret
read_lba_es endp

print_asciiz proc near
    push ax
    push bx
    push si
    xor bx, bx

p_loop:
    lodsb
    test al, al
    jz short p_done
    mov ah, 0Eh
    mov bh, 00h
    int 10h
    jmp short p_loop

p_done:
    pop si
    pop bx
    pop ax
    ret
print_asciiz endp

boot_drive      db 00h
khdos_filename  db "KHDOS   SYS"
msg_khio_start  db "KHIO.SYS v0.2701 initialisiert...", 0Dh, 0Ah, 0
msg_khio_jump   db "Lade KHDOS.SYS...", 0Dh, 0Ah, 0
msg_khio_err    db "Fehler: KHDOS.SYS konnte nicht geladen werden!", 0Dh, 0Ah, 0

fat_buf         db 4608 dup(0)
root_buf        db 7168 dup(0)

_TEXT ENDS
END start