; ============================================================================
; KLUTECH-DOS v0.2701 - FAT12 Bootsektor (512 Bytes, 1.44 MB Floppy)
; Zieladresse: 0000h:7C00h -> laedt KHIO.SYS nach 1000h:0000h
; ============================================================================

.386
_TEXT SEGMENT USE16 PARA PUBLIC 'CODE'
    ASSUME CS:_TEXT, DS:_TEXT, ES:_TEXT, SS:_TEXT
    ORG 0000h

start:
    jmp short boot_entry
    nop

; --- FAT12 BIOS Parameter Block (BPB) fuer 3.5" 1.44 MB (2880 Sektoren) ---
bpb_oem_name        db "KLUTECH "
bpb_bytes_per_sec   dw 512
bpb_sec_per_clus    db 1
bpb_rsvd_sectors    dw 1
bpb_num_fats        db 2
bpb_root_entries    dw 224
bpb_total_sec16     dw 2880
bpb_media_desc      db 0F0h
bpb_fat_sectors     dw 9
bpb_sec_per_track   dw 18
bpb_num_heads       dw 2
bpb_hidden_sectors  dd 0
bpb_total_sec32     dd 0

ebpb_drive_num      db 00h
ebpb_reserved       db 00h
ebpb_boot_sig       db 29h
ebpb_volume_id      dd 27010101h
ebpb_volume_label   db "KLUTECH-DOS"
ebpb_fs_type        db "FAT12   "

boot_entry:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 7C00h
    
    ; Explicitly set video mode 03h (80x25 color) for consistent display
    mov ah, 00h
    mov al, 03h
    int 10h
    
    sti

    cmp dl, 80h
    jae short use_default_drive
    mov byte ptr [boot_drive + 7C00h], dl
    jmp short after_drive_init

use_default_drive:
    mov byte ptr [boot_drive + 7C00h], 00h

after_drive_init:
    mov si, offset msg_boot + 7C00h
    call print_str

    ; FAT1 (9 Sektoren ab LBA 1) nach 0000h:0600h laden
    mov ax, 1
    mov cx, 9
    mov bx, 0600h
    call read_sectors_lba
    jc short disk_err

    ; Root-Verzeichnis (14 Sektoren ab LBA 19) nach 0000h:1800h laden
    mov ax, 19
    mov cx, 14
    mov bx, 1800h
    call read_sectors_lba
    jc short disk_err

    ; Im Root-Verzeichnis nach 'KHIO    SYS' suchen
    mov cx, 224
    mov di, 1800h

find_khio_loop:
    push cx
    push di
    mov si, offset khio_name + 7C00h
    mov cx, 11
    repe cmpsb
    pop di
    pop cx
    je short found_khio

    add di, 32
    loop find_khio_loop

    jmp short no_khio_err

found_khio:
    mov ax, word ptr [di + 1Ah]
    cmp ax, 0002h
    jb short no_khio_err

    ; Zielsegment 1000h fuer KHIO.SYS vorbereiten
    mov dx, 1000h
    mov es, dx
    xor bx, bx

load_cluster_loop:
    cmp ax, 0FF8h
    jae short khio_loaded

    ; LBA = data_start (33) + (cluster - 2) * 1
    push ax
    sub ax, 2
    add ax, 33
    mov cx, 1
    call read_sectors_lba_es
    pop ax
    jc short disk_err

    add bx, 512
    jnc short no_seg_wrap
    mov dx, es
    add dx, 1000h
    mov es, dx

no_seg_wrap:
    call get_next_fat12
    jmp short load_cluster_loop

khio_loaded:
    mov si, offset msg_khio_ok + 7C00h
    call print_str

    mov dl, byte ptr [boot_drive + 7C00h]
    mov ax, 1000h
    mov ds, ax
    mov es, ax
    push 1000h
    push 0000h
    retf

disk_err:
    mov si, offset msg_disk_err + 7C00h
    jmp short fatal_halt

no_khio_err:
    mov si, offset msg_no_khio + 7C00h

fatal_halt:
    call print_str
    cli
boot_halt_loop:
    hlt
    jmp short boot_halt_loop

get_next_fat12 proc near
    push bx
    push cx
    push ds

    xor bx, bx
    mov ds, bx

    mov cx, ax
    mov bx, ax
    shr bx, 1
    add bx, cx
    mov ax, word ptr [0600h + bx]

    test cx, 1
    jz short even_cluster
    shr ax, 4
    jmp short done_fat12

even_cluster:
    and ax, 0FFFh

done_fat12:
    pop ds
    pop cx
    pop bx
    ret
get_next_fat12 endp

read_sectors_lba proc near
    push es
    xor dx, dx
    mov es, dx
    call read_sectors_lba_es
    pop es
    ret
read_sectors_lba endp

; read_sectors_lba_es: AX = LBA, CX = Anzahl, ES:BX = Puffer (BX wird pro Sektor um 512 erhoeht)
read_sectors_lba_es proc near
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

    mov dl, byte ptr [07C00h + offset boot_drive]
    mov ax, 0201h
    mov bp, 3

sec_retry:
    push ax
    push bx
    int 13h
    pop bx
    pop ax
    jnc short sec_next
    push ax
    push bx
    xor ah, ah
    int 13h
    pop bx
    pop ax
    dec bp
    jnz short sec_retry
    stc
    jmp short sec_done

sec_next:
    add bx, 512
    inc si
    dec di
    jmp short sec_loop

sec_ok:
    clc

sec_done:
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop ax
    ret
read_sectors_lba_es endp

print_str proc near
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
print_str endp

boot_drive      db 00h
khio_name       db "KHIO    SYS"
msg_boot        db 0Dh, 0Ah, "KLUTECH-DOS v0.2701 bootet...", 0Dh, 0Ah, 0
msg_khio_ok     db "Lade KHIO.SYS...", 0Dh, 0Ah, 0
msg_disk_err    db "Floppy-Lesefehler!", 0Dh, 0Ah, 0
msg_no_khio     db "KHIO.SYS nicht gefunden!", 0Dh, 0Ah, 0

    ORG 510
    dw 0AA55h

_TEXT ENDS
END start