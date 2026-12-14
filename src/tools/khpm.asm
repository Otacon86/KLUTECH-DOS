; ============================================================================
; KLUTECH-DOS - Festplatten-Konfigurationsprogramm (KHPM.COM)
; Stil: MS-DOS 6.0 - 6.22 FDISK
; Raw-Binary (.COM) ueber BIOS INT 10h / INT 16h / INT 13h
; ============================================================================

NAME khpm

.386
_TEXT SEGMENT USE16 PARA PUBLIC 'CODE'
    ASSUME CS:_TEXT, DS:_TEXT, ES:_TEXT, SS:_TEXT
    ORG 0100h

start:
    cli
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0FFF0h
    sti
    cld

    mov byte ptr [cur_hdd_dl], 80h
    cmp dl, 81h
    jne short init_disk
    mov byte ptr [cur_hdd_dl], 81h

init_disk:
    call probe_hdd_count
    call load_current_mbr

main_menu:
    call clear_screen
    mov si, offset msg_title
    call print_asciiz

    call print_disk_header

    mov si, offset msg_menu
    call print_asciiz

menu_wait:
    xor ah, ah
    int 16h

    cmp al, 1Bh                 ; ESC
    je near ptr do_exit
    cmp al, '0'
    je near ptr do_exit
    cmp al, '1'
    je near ptr menu_create
    cmp al, '2'
    je near ptr menu_active
    cmp al, '3'
    je near ptr menu_delete
    cmp al, '4'
    je near ptr menu_info
    cmp al, '5'
    je near ptr menu_switch_disk
    cmp al, '6'
    je near ptr menu_mbr_repair
    cmp al, '?'
    je near ptr menu_help
    call to_upper_al
    cmp al, 'H'
    je near ptr menu_help
    jmp short menu_wait

; ----------------------------------------------------------------------------
; Option 1: DOS-Partition erstellen (MS-DOS 6.x FDISK Stil)
; ----------------------------------------------------------------------------
menu_create:
    call clear_screen
    mov si, offset msg_hdr_create
    call print_asciiz
    call print_disk_header

    cmp byte ptr [mbr_loaded], 1
    je short mc_ok_mbr
    mov si, offset msg_no_mbr_warn
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

mc_ok_mbr:
    mov si, offset msg_create_sub
    call print_asciiz

mc_sub_wait:
    xor ah, ah
    int 16h
    cmp al, 1Bh
    je near ptr main_menu
    cmp al, '0'
    je near ptr main_menu
    cmp al, '1'
    je short mc_prim
    cmp al, '2'
    je short mc_ext
    jmp short mc_sub_wait

mc_prim:
    mov byte ptr [new_part_kind], 1
    jmp short mc_find_slot
mc_ext:
    mov byte ptr [new_part_kind], 2

mc_find_slot:
    call find_free_mbr_slot
    jnc short mc_has_slot
    mov si, offset msg_no_free_slot
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

mc_has_slot:
    mov byte ptr [target_slot], bl
    call calc_free_lba_range    ; setzt free_start_lba und free_max_mb
    cmp dword ptr [free_max_mb], 0
    jne short mc_has_space
    mov si, offset msg_no_space
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

mc_has_space:
    mov si, offset msg_avail_mb
    call print_asciiz
    mov eax, dword ptr [free_max_mb]
    call print_dec_u32
    mov si, offset msg_mb_crlf
    call print_asciiz

    mov si, offset msg_ask_mb
    call print_asciiz
    call read_uint32_line
    jc near ptr main_menu        ; ESC gedrueckt
    test eax, eax
    jnz short mc_chk_max
    mov eax, dword ptr [free_max_mb]
mc_chk_max:
    cmp eax, dword ptr [free_max_mb]
    jbe short mc_size_ok
    mov eax, dword ptr [free_max_mb]
mc_size_ok:
    mov dword ptr [req_mb], eax

    ; Sektoren = MB * 2048 (begrenzt auf verfuegbare LBA-Sektoren)
    shl eax, 11
    mov ebx, dword ptr [disk_total_lba]
    sub ebx, dword ptr [free_start_lba]
    cmp eax, ebx
    jbe short mc_sec_ok
    mov eax, ebx
mc_sec_ok:
    mov dword ptr [new_sec_cnt], eax

    ; Partitionseintrag in mbr_buf fuellen
    movzx bx, byte ptr [target_slot]
    shl bx, 4
    add bx, offset mbr_buf + 1BEh

    mov byte ptr [bx + 0], 00h  ; noch nicht aktiv (oder 80h wenn erste primaere)
    cmp byte ptr [new_part_kind], 2
    je short mc_type_ext

    ; Typ anhand Groesse: <16 MB -> 01h FAT12, <32 MB -> 04h FAT16, sonst 06h BIGDOS
    cmp dword ptr [req_mb], 16
    jb short mc_type_f12
    cmp dword ptr [req_mb], 32
    jb short mc_type_f16
    mov byte ptr [bx + 4], 06h
    jmp short mc_type_done
mc_type_f12:
    mov byte ptr [bx + 4], 01h
    jmp short mc_type_done
mc_type_f16:
    mov byte ptr [bx + 4], 04h
    jmp short mc_type_done
mc_type_ext:
    mov byte ptr [bx + 4], 05h

mc_type_done:
    ; Start-LBA und Sektoranzahl eintragen
    mov eax, dword ptr [free_start_lba]
    mov dword ptr [bx + 8], eax
    mov ecx, dword ptr [new_sec_cnt]
    mov dword ptr [bx + 12], ecx

    ; Start-CHS
    push bx
    call lba_to_chs
    pop bx
    mov byte ptr [bx + 1], dh
    mov byte ptr [bx + 2], cl
    mov byte ptr [bx + 3], ch

    ; End-CHS
    mov eax, dword ptr [free_start_lba]
    add eax, dword ptr [new_sec_cnt]
    dec eax
    push bx
    call lba_to_chs
    pop bx
    mov byte ptr [bx + 5], dh
    mov byte ptr [bx + 6], cl
    mov byte ptr [bx + 7], ch

    mov word ptr [mbr_buf + 1FEh], 0AA55h

    mov si, offset msg_confirm_write
    call print_asciiz
    call ask_yes_no
    jnc short mc_abort

    call write_current_mbr
    jc short mc_wr_err
    mov si, offset msg_part_created
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

mc_wr_err:
    mov si, offset msg_disk_io_err
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

mc_abort:
    call load_current_mbr
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 2: Aktive Partition festlegen
; ----------------------------------------------------------------------------
menu_active:
    call clear_screen
    mov si, offset msg_hdr_active
    call print_asciiz
    call print_partition_table

    mov si, offset msg_ask_part_num
    call print_asciiz
    call read_part_digit
    jc near ptr main_menu

    movzx bx, al
    dec bx
    shl bx, 4
    add bx, offset mbr_buf + 1BEh

    mov al, byte ptr [bx + 4]
    test al, al
    jz short ma_invalid
    cmp al, 05h
    je short ma_invalid
    cmp al, 0Fh
    je short ma_invalid

    ; Alle 4 Eintraege auf 00h setzen, gewaehlten auf 80h
    push bx
    mov byte ptr [mbr_buf + 1BEh], 00h
    mov byte ptr [mbr_buf + 1CEh], 00h
    mov byte ptr [mbr_buf + 1DEh], 00h
    mov byte ptr [mbr_buf + 1EEh], 00h
    pop bx
    mov byte ptr [bx + 0], 80h

    call write_current_mbr
    jc short ma_wr_err
    mov si, offset msg_active_done
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

ma_invalid:
    mov si, offset msg_invalid_part
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

ma_wr_err:
    mov si, offset msg_disk_io_err
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 3: Partition loeschen
; ----------------------------------------------------------------------------
menu_delete:
    call clear_screen
    mov si, offset msg_hdr_delete
    call print_asciiz
    call print_partition_table

    mov si, offset msg_ask_del_num
    call print_asciiz
    call read_part_digit
    jc near ptr main_menu

    movzx bx, al
    dec bx
    shl bx, 4
    add bx, offset mbr_buf + 1BEh

    cmp byte ptr [bx + 4], 00h
    jne short md_confirm
    mov si, offset msg_invalid_part
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

md_confirm:
    push bx
    mov si, offset msg_confirm_del
    call print_asciiz
    call ask_yes_no
    pop bx
    jnc near ptr main_menu

    mov cx, 16
    mov di, bx
    xor al, al
    rep stosb

    call write_current_mbr
    jc short md_wr_err
    mov si, offset msg_part_deleted
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

md_wr_err:
    mov si, offset msg_disk_io_err
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 4: Partitionierungsdaten anzeigen (FDISK /STATUS)
; ----------------------------------------------------------------------------
menu_info:
    call clear_screen
    mov si, offset msg_hdr_info
    call print_asciiz
    call print_disk_header
    call print_partition_table
    call wait_key
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 5: Aktuelle Festplatte wechseln
; ----------------------------------------------------------------------------
menu_switch_disk:
    cmp byte ptr [hdd_count], 2
    jae short msd_has_two
    call clear_screen
    mov si, offset msg_only_one_hdd
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

msd_has_two:
    cmp byte ptr [cur_hdd_dl], 80h
    je short msd_to_81
    mov byte ptr [cur_hdd_dl], 80h
    jmp short msd_reload
msd_to_81:
    mov byte ptr [cur_hdd_dl], 81h
msd_reload:
    call load_current_mbr
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 6: MBR-Signatur / Standard-Boot-Stub reparieren (FDISK /MBR Stil)
; ----------------------------------------------------------------------------
menu_mbr_repair:
    call clear_screen
    mov si, offset msg_hdr_mbr
    call print_asciiz
    mov si, offset msg_confirm_mbr
    call print_asciiz
    call ask_yes_no
    jnc near ptr main_menu

    ; Bootcode-Bereich (0..1BDh) auf HLT-Schleife setzen, Partitionstabelle behalten
    mov di, offset mbr_buf
    mov cx, 1BEh
    mov al, 0F4h                ; HLT
    rep stosb
    mov word ptr [mbr_buf + 1FEh], 0AA55h

    call write_current_mbr
    jc short mmr_err
    mov si, offset msg_mbr_repaired
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

mmr_err:
    mov si, offset msg_disk_io_err
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option ? / H: MS-DOS 6.x FDISK Beispiele & Hilfe
; ----------------------------------------------------------------------------
menu_help:
    call clear_screen
    mov si, offset msg_help_screen
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

do_exit:
    call clear_screen
    mov si, offset msg_exit
    call print_asciiz
exit_halt:
    cli
    hlt
    jmp short exit_halt

; ----------------------------------------------------------------------------
; BIOS Festplatten-Routinen (INT 13h)
; ----------------------------------------------------------------------------
probe_hdd_count proc near
    push ax
    push bx
    push cx
    push dx
    push di
    push es

    mov byte ptr [hdd_count], 0
    xor ax, ax
    mov es, ax
    xor di, di
    mov dl, 80h
    mov ah, 08h
    int 13h
    jc short phc_done
    mov byte ptr [hdd_count], dl

phc_done:
    pop es
    pop di
    pop dx
    pop cx
    pop bx
    pop ax
    ret
probe_hdd_count endp

load_current_mbr proc near
    push ax
    push bx
    push cx
    push dx
    push di
    push es

    mov byte ptr [mbr_loaded], 0
    mov dword ptr [disk_total_lba], 0
    mov dword ptr [disk_total_mb], 0

    cmp byte ptr [hdd_count], 0
    je near ptr lcm_fail

    ; Geometrie ueber INT 13h AH=08h abfragen
    xor ax, ax
    mov es, ax
    xor di, di
    mov dl, byte ptr [cur_hdd_dl]
    mov ah, 08h
    int 13h
    jc near ptr lcm_fail

    mov al, cl
    and al, 3Fh
    mov byte ptr [disk_spt], al

    mov al, dh
    inc al
    movzx ax, al
    mov word ptr [disk_heads], ax

    mov al, ch
    mov ah, cl
    shr ah, 6
    inc ax
    mov word ptr [disk_cyls], ax

    ; Gesamtsektoren = cyls * heads * spt
    movzx eax, word ptr [disk_cyls]
    movzx ebx, word ptr [disk_heads]
    mul ebx
    movzx ebx, byte ptr [disk_spt]
    mul ebx
    mov dword ptr [disk_total_lba], eax
    shr eax, 11
    mov dword ptr [disk_total_mb], eax

    ; MBR Sektor 1 (C=0, H=0, S=1) lesen
    mov ax, ds
    mov es, ax
    mov bx, offset mbr_buf
    mov cx, 0001h
    xor dh, dh
    mov dl, byte ptr [cur_hdd_dl]
    mov ax, 0201h
    int 13h
    jc short lcm_fail

    mov byte ptr [mbr_loaded], 1
    jmp short lcm_done

lcm_fail:
    mov byte ptr [mbr_loaded], 0

lcm_done:
    pop es
    pop di
    pop dx
    pop cx
    pop bx
    pop ax
    ret
load_current_mbr endp

write_current_mbr proc near
    push bx
    push cx
    push dx
    push es

    mov ax, ds
    mov es, ax
    mov bx, offset mbr_buf
    mov cx, 0001h
    xor dh, dh
    mov dl, byte ptr [cur_hdd_dl]
    mov ax, 0301h
    int 13h

    pop es
    pop dx
    pop cx
    pop bx
    ret
write_current_mbr endp

; Eingang: EAX = LBA -> Ausgang: CH=Cyl[7:0], CL=(Cyl[9:8]<<6)|Sec, DH=Head
lba_to_chs proc near
    push eax
    push ebx
    push dx

    movzx ebx, byte ptr [disk_spt]
    test ebx, ebx
    jnz short l2c_div1
    mov bl, 63
l2c_div1:
    xor edx, edx
    div ebx                     ; EAX = temp, EDX = sec - 1
    mov cl, dl
    inc cl
    and cl, 3Fh

    movzx ebx, word ptr [disk_heads]
    test ebx, ebx
    jnz short l2c_div2
    mov bx, 16
l2c_div2:
    xor edx, edx
    div ebx                     ; EAX = cyl, EDX = head
    mov dh, dl
    cmp eax, 1023
    jbe short l2c_cyl_ok
    mov eax, 1023
l2c_cyl_ok:
    mov ch, al
    shl ah, 6
    or cl, ah

    pop bx                      ; altes DX nach BX holen -> nur DL restaurieren
    mov dl, bl
    pop ebx
    pop eax
    ret
lba_to_chs endp

find_free_mbr_slot proc near
    push bx
    xor bl, bl
ffm_loop:
    movzx si, bl
    shl si, 4
    add si, offset mbr_buf + 1BEh
    cmp byte ptr [si + 4], 00h
    je short ffm_found
    inc bl
    cmp bl, 4
    jb short ffm_loop
    pop bx
    stc
    ret
ffm_found:
    mov al, bl
    pop bx
    mov bl, al
    clc
    ret
find_free_mbr_slot endp

calc_free_lba_range proc near
    push eax
    push ebx
    push cx
    push si

    movzx eax, byte ptr [disk_spt]
    test eax, eax
    jnz short cfl_init
    mov eax, 63
cfl_init:
    mov dword ptr [free_start_lba], eax

    mov si, offset mbr_buf + 1BEh
    mov cx, 4
cfl_loop:
    cmp byte ptr [si + 4], 00h
    je short cfl_next
    mov eax, dword ptr [si + 8]
    add eax, dword ptr [si + 12]
    cmp eax, dword ptr [free_start_lba]
    jbe short cfl_next
    mov dword ptr [free_start_lba], eax
cfl_next:
    add si, 16
    loop cfl_loop

    mov eax, dword ptr [disk_total_lba]
    cmp eax, dword ptr [free_start_lba]
    jbe short cfl_zero
    sub eax, dword ptr [free_start_lba]
    shr eax, 11
    mov dword ptr [free_max_mb], eax
    jmp short cfl_done

cfl_zero:
    mov dword ptr [free_max_mb], 0

cfl_done:
    pop si
    pop cx
    pop ebx
    pop eax
    ret
calc_free_lba_range endp

; ----------------------------------------------------------------------------
; Anzeige-Routinen
; ----------------------------------------------------------------------------
print_disk_header proc near
    push eax
    push si

    mov si, offset msg_disk_1
    call print_asciiz
    mov al, byte ptr [cur_hdd_dl]
    sub al, 7Fh                 ; 80h -> 1, 81h -> 2
    add al, '0'
    call putc_bios
    mov si, offset msg_disk_bios
    call print_asciiz
    mov al, byte ptr [cur_hdd_dl]
    call print_hex_u8
    mov si, offset msg_disk_size
    call print_asciiz

    cmp byte ptr [mbr_loaded], 1
    jne short pdh_no_disk
    mov eax, dword ptr [disk_total_mb]
    call print_dec_u32
    mov si, offset msg_disk_chs
    call print_asciiz
    movzx eax, word ptr [disk_cyls]
    call print_dec_u32
    mov al, '/'
    call putc_bios
    movzx eax, word ptr [disk_heads]
    call print_dec_u32
    mov al, '/'
    call putc_bios
    movzx eax, byte ptr [disk_spt]
    call print_dec_u32
    mov si, offset msg_paren_crlf
    call print_asciiz
    jmp short pdh_done

pdh_no_disk:
    mov si, offset msg_no_hdd
    call print_asciiz

pdh_done:
    pop si
    pop eax
    ret
print_disk_header endp

print_partition_table proc near
    push eax
    push bx
    push cx
    push si

    cmp byte ptr [mbr_loaded], 1
    je short ppt_hdr
    mov si, offset msg_no_mbr_warn
    call print_asciiz
    jmp near ptr ppt_done

ppt_hdr:
    mov si, offset msg_pt_hdr
    call print_asciiz

    cmp word ptr [mbr_buf + 1FEh], 0AA55h
    je short ppt_rows
    mov si, offset msg_no_sig
    call print_asciiz

ppt_rows:
    xor bx, bx
ppt_loop:
    mov si, bx
    shl si, 4
    add si, offset mbr_buf + 1BEh
    cmp byte ptr [si + 4], 00h
    je near ptr ppt_next

    mov al, ' '
    call putc_bios
    mov al, ' '
    call putc_bios
    mov al, bl
    add al, '1'
    call putc_bios
    mov si, offset msg_pt_sp1
    call print_asciiz

    ; Status (A / -)
    mov si, bx
    shl si, 4
    add si, offset mbr_buf + 1BEh
    cmp byte ptr [si + 0], 80h
    je short ppt_act
    mov al, '-'
    jmp short ppt_stat_emit
ppt_act:
    mov al, 'A'
ppt_stat_emit:
    call putc_bios
    mov si, offset msg_pt_sp2
    call print_asciiz

    ; Typname
    mov si, bx
    shl si, 4
    add si, offset mbr_buf + 1BEh
    mov al, byte ptr [si + 4]
    call print_part_type

    ; Groesse in MB
    mov si, bx
    shl si, 4
    add si, offset mbr_buf + 1BEh
    mov eax, dword ptr [si + 12]
    shr eax, 11
    call print_dec_u32
    mov si, offset msg_mb_crlf
    call print_asciiz

ppt_next:
    inc bx
    cmp bx, 4
    jb near ptr ppt_loop

ppt_done:
    pop si
    pop cx
    pop bx
    pop eax
    ret
print_partition_table endp

print_part_type proc near
    push si
    cmp al, 01h
    je short ppt_t01
    cmp al, 04h
    je short ppt_t04
    cmp al, 05h
    je short ppt_t05
    cmp al, 06h
    je short ppt_t06
    cmp al, 07h
    je short ppt_t07
    cmp al, 0Bh
    je short ppt_t0b
    cmp al, 0Ch
    je short ppt_t0b
    cmp al, 0Eh
    je short ppt_t06
    cmp al, 0Fh
    je short ppt_t05

    mov si, offset t_other
    call print_asciiz
    call print_hex_u8
    mov si, offset t_pad_hex
    call print_asciiz
    pop si
    ret

ppt_t01:
    mov si, offset t_fat12
    jmp short ppt_emit
ppt_t04:
    mov si, offset t_fat16
    jmp short ppt_emit
ppt_t05:
    mov si, offset t_ext
    jmp short ppt_emit
ppt_t06:
    mov si, offset t_pri_dos
    jmp short ppt_emit
ppt_t07:
    mov si, offset t_ntfs
    jmp short ppt_emit
ppt_t0b:
    mov si, offset t_fat32
ppt_emit:
    call print_asciiz
    pop si
    ret
print_part_type endp

; ----------------------------------------------------------------------------
; Allgemeine BIOS-Hilfsfunktionen
; ----------------------------------------------------------------------------
read_part_digit proc near
rpd_wait:
    xor ah, ah
    int 16h
    cmp al, 1Bh
    je short rpd_cancel
    cmp al, '1'
    jb short rpd_wait
    cmp al, '4'
    ja short rpd_wait
    call putc_bios
    push ax
    mov si, offset msg_crlf
    call print_asciiz
    pop ax
    sub al, '0'
    clc
    ret
rpd_cancel:
    stc
    ret
read_part_digit endp

ask_yes_no proc near
ayn_wait:
    xor ah, ah
    int 16h
    call to_upper_al
    cmp al, 'J'
    je short ayn_yes
    cmp al, 'Y'
    je short ayn_yes
    cmp al, 'N'
    je short ayn_no
    cmp al, 1Bh
    je short ayn_no
    jmp short ayn_wait
ayn_yes:
    call putc_bios
    mov si, offset msg_crlf
    call print_asciiz
    stc
    ret
ayn_no:
    call putc_bios
    mov si, offset msg_crlf
    call print_asciiz
    clc
    ret
ask_yes_no endp

read_uint32_line proc near
    push ebx
    push ecx
    push edx
    xor ebx, ebx
    xor cx, cx

rul_next:
    xor ah, ah
    int 16h
    cmp al, 1Bh
    je near ptr rul_cancel
    cmp al, 0Dh
    je near ptr rul_done
    cmp al, 08h
    je short rul_bs
    cmp al, '0'
    jb short rul_next
    cmp al, '9'
    ja short rul_next
    cmp cx, 8
    jae short rul_next

    call putc_bios
    sub al, '0'
    movzx edx, al
    mov eax, ebx
    imul eax, 10
    add eax, edx
    mov ebx, eax
    inc cx
    jmp short rul_next

rul_bs:
    test cx, cx
    jz short rul_next
    dec cx
    mov eax, ebx
    xor edx, edx
    push ecx
    mov ecx, 10
    div ecx
    pop ecx
    mov ebx, eax
    mov al, 08h
    call putc_bios
    mov al, ' '
    call putc_bios
    mov al, 08h
    call putc_bios
    jmp near ptr rul_next

rul_done:
    mov si, offset msg_crlf
    call print_asciiz
    mov eax, ebx
    clc
    pop edx
    pop ecx
    pop ebx
    ret

rul_cancel:
    stc
    pop edx
    pop ecx
    pop ebx
    ret
read_uint32_line endp

wait_key proc near
    mov si, offset msg_press_key
    call print_asciiz
    xor ah, ah
    int 16h
    ret
wait_key endp

clear_screen proc near
    push ax
    push bx
    push cx
    push dx
    mov ax, 0600h
    mov bh, 07h
    xor cx, cx
    mov dx, 184Fh
    int 10h
    mov ah, 02h
    xor bh, bh
    xor dx, dx
    int 10h
    pop dx
    pop cx
    pop bx
    pop ax
    ret
clear_screen endp

to_upper_al proc near
    cmp al, 'a'
    jb short tu_done
    cmp al, 'z'
    ja short tu_done
    sub al, 20h
tu_done:
    ret
to_upper_al endp

putc_bios proc near
    push ax
    push bx
    mov ah, 0Eh
    xor bx, bx
    int 10h
    pop bx
    pop ax
    ret
putc_bios endp

print_asciiz proc near
    push ax
    push si
pa_loop:
    lodsb
    test al, al
    jz short pa_done
    call putc_bios
    jmp short pa_loop
pa_done:
    pop si
    pop ax
    ret
print_asciiz endp

print_dec_u32 proc near
    push eax
    push ebx
    push cx
    push dx
    xor cx, cx
    mov ebx, 10
pdu_div:
    xor edx, edx
    div ebx
    push dx
    inc cx
    test eax, eax
    jnz short pdu_div
pdu_out:
    pop ax
    add al, '0'
    call putc_bios
    loop pdu_out
    pop dx
    pop cx
    pop ebx
    pop eax
    ret
print_dec_u32 endp

print_hex_u8 proc near
    push ax
    push cx
    mov ah, al
    shr al, 4
    call nibble_out
    mov al, ah
    and al, 0Fh
    call nibble_out
    pop cx
    pop ax
    ret
nibble_out:
    add al, '0'
    cmp al, '9'
    jbe short nb_emit
    add al, 7
nb_emit:
    call putc_bios
    ret
print_hex_u8 endp

; --- Variablen ---
cur_hdd_dl      db 80h
hdd_count       db 0
mbr_loaded      db 0
new_part_kind   db 1
target_slot     db 0
disk_spt        db 63
disk_heads      dw 16
disk_cyls       dw 0
disk_total_lba  dd 0
disk_total_mb   dd 0
free_start_lba  dd 0
free_max_mb     dd 0
req_mb          dd 0
new_sec_cnt     dd 0

; --- Meldungen & MS-DOS 6.x FDISK Texte ---
msg_title       db "KLUTECH-DOS Festplatten-Konfigurationsprogramm (KHPM / FDISK)", 0Dh, 0Ah
                db "==============================================================", 0Dh, 0Ah, 0
msg_disk_1      db "Aktuelle Festplatte: ", 0
msg_disk_bios   db " (BIOS ", 0
msg_disk_size   db "h)  Groesse: ", 0
msg_disk_chs    db " MB  (CHS ", 0
msg_paren_crlf  db ")", 0Dh, 0Ah, 0Dh, 0Ah, 0
msg_no_hdd      db "Nicht vorhanden / nicht lesbar)", 0Dh, 0Ah, 0Dh, 0Ah, 0

msg_menu        db "Waehlen Sie eine der folgenden Optionen:", 0Dh, 0Ah, 0Dh, 0Ah
                db "  1. DOS-Partition erstellen (Primaer / Erweitert)", 0Dh, 0Ah
                db "  2. Aktive Partition festlegen", 0Dh, 0Ah
                db "  3. Partition loeschen", 0Dh, 0Ah
                db "  4. Partitionierungsdaten anzeigen", 0Dh, 0Ah
                db "  5. Aktuelle Festplatte wechseln", 0Dh, 0Ah
                db "  6. MBR-Signatur / Boot-Stub reparieren (/MBR)", 0Dh, 0Ah
                db "  H. Hilfe & MS-DOS 6.x FDISK-Beispiele (?)", 0Dh, 0Ah
                db "  0. KHPM beenden (ESC)", 0Dh, 0Ah, 0Dh, 0Ah
                db "Ihre Auswahl: ", 0

msg_hdr_create  db "DOS-Partition erstellen", 0Dh, 0Ah, "-----------------------", 0Dh, 0Ah, 0
msg_create_sub  db "  1. Primaere DOS-Partition erstellen", 0Dh, 0Ah
                db "  2. Erweiterte DOS-Partition erstellen", 0Dh, 0Ah
                db "  0. Zurueck (ESC)", 0Dh, 0Ah, 0Dh, 0Ah
                db "Auswahl: ", 0
msg_hdr_active  db "Aktive Partition festlegen", 0Dh, 0Ah, "--------------------------", 0Dh, 0Ah, 0
msg_hdr_delete  db "Partition loeschen", 0Dh, 0Ah, "------------------", 0Dh, 0Ah, 0
msg_hdr_info    db "Partitionierungsdaten anzeigen", 0Dh, 0Ah, "------------------------------", 0Dh, 0Ah, 0
msg_hdr_mbr     db "MBR reparieren (FDISK /MBR Stil)", 0Dh, 0Ah, "--------------------------------", 0Dh, 0Ah, 0

msg_pt_hdr      db "Partition  Status  Typ             Groesse", 0Dh, 0Ah
                db "---------  ------  --------------  -------", 0Dh, 0Ah, 0
msg_pt_sp1      db "          ", 0
msg_pt_sp2      db "       ", 0
msg_no_sig      db "Hinweis: Keine gueltige MBR-Signatur (55AAh) gefunden.", 0Dh, 0Ah, 0

t_fat12         db "PRI DOS FAT12   ", 0
t_fat16         db "PRI DOS FAT16   ", 0
t_pri_dos       db "PRI DOS BIGDOS  ", 0
t_ext           db "EXT DOS         ", 0
t_ntfs          db "HPFS / NTFS     ", 0
t_fat32         db "FAT32           ", 0
t_other         db "Typ 0x", 0
t_pad_hex       db "        ", 0

msg_avail_mb    db "Maximal verfuegbarer Speicherplatz: ", 0
msg_mb_crlf     db " MB", 0Dh, 0Ah, 0
msg_ask_mb      db "Partitionsgroesse in MB (EINGABE = Maximum, ESC = Abbruch): ", 0
msg_confirm_write db "Partition in MBR schreiben? (J/N): ", 0
msg_part_created  db "Partition erfolgreich erstellt. Danach KHFORMAT ausfuehren!", 0Dh, 0Ah, 0
msg_no_free_slot  db "Kein freier MBR-Eintrag (max. 4 Partitionen) verfuegbar.", 0Dh, 0Ah, 0
msg_no_space      db "Kein freier Speicherplatz mehr auf dieser Festplatte.", 0Dh, 0Ah, 0
msg_no_mbr_warn   db "Festplatte nicht verfuegbar oder MBR nicht lesbar.", 0Dh, 0Ah, 0
msg_ask_part_num  db "Nummer der zu aktivierenden Partition (1-4, ESC=Abbruch): ", 0
msg_active_done   db "Aktive Partition wurde aktualisiert.", 0Dh, 0Ah, 0
msg_ask_del_num   db "Nummer der zu loeschenden Partition (1-4, ESC=Abbruch): ", 0
msg_confirm_del   db "WARNUNG! Daten der Partition gehen verloren! Loeschen? (J/N): ", 0
msg_part_deleted  db "Partition wurde aus dem MBR geloescht.", 0Dh, 0Ah, 0
msg_invalid_part  db "Ungueltige oder nicht loeschbare/aktivierbare Partition.", 0Dh, 0Ah, 0
msg_only_one_hdd  db "Es wurde nur eine (oder keine) BIOS-Festplatte erkannt.", 0Dh, 0Ah, 0
msg_confirm_mbr   db "MBR-Bootbereich und Signatur 55AAh neu schreiben? (J/N): ", 0
msg_mbr_repaired  db "MBR erfolgreich aktualisiert.", 0Dh, 0Ah, 0
msg_disk_io_err   db "BIOS-Schreib-/Lesefehler auf Festplatte (INT 13h).", 0Dh, 0Ah, 0
msg_press_key     db 0Dh, 0Ah, "Weiter mit beliebiger Taste . . .", 0
msg_crlf          db 0Dh, 0Ah, 0
msg_exit          db "KHPM beendet. Bitte System ggf. neu starten.", 0Dh, 0Ah, 0

msg_help_screen db "KHPM / FDISK - Beispiele im Stil von MS-DOS 6.0 bis 6.22", 0Dh, 0Ah
                db "========================================================", 0Dh, 0Ah, 0Dh, 0Ah
                db "  FDISK              Startet die interaktive Partitionierung", 0Dh, 0Ah
                db "  FDISK /STATUS      Zeigt Partitionen ohne Aenderungen an (Option 4)", 0Dh, 0Ah
                db "  FDISK /MBR         Erneuert Master Boot Record / 55AAh (Option 6)", 0Dh, 0Ah
                db "  FDISK /X           Ignoriert erweiterte INT-13h-Erweiterungen", 0Dh, 0Ah, 0Dh, 0Ah
                db "Typische Reihenfolge ab MS-DOS 6.0:", 0Dh, 0Ah
                db "  1. Primaere DOS-Partition erstellen (Option 1)", 0Dh, 0Ah
                db "  2. Partition als aktiv markieren (Option 2)", 0Dh, 0Ah
                db "  3. Neustart und danach mit KHFORMAT (FORMAT C: /S) formatieren", 0Dh, 0Ah, 0

; --- 512-Byte MBR-Sektorpuffer ---
mbr_buf         db 512 dup(0)

_TEXT ENDS
END start
