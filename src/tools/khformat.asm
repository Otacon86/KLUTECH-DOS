; ============================================================================
; KLUTECH-DOS - Datentraeger-Formatierungsprogramm (KHFORMAT.COM)
; Stil: MS-DOS 6.0 - 6.22 FORMAT (inkl. /Q, /U, /F, /V, /S, /?)
; Raw-Binary (.COM) ueber BIOS INT 10h / INT 16h / INT 13h / INT 1Ah
; ============================================================================

NAME khformat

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

    ; Standardlaufwerk aus DL uebernehmen (sonst A:)
    mov byte ptr [target_drv_idx], 0
    cmp dl, 01h
    je short set_d_b
    cmp dl, 80h
    je short set_d_c
    cmp dl, 81h
    je short set_d_d
    jmp short init_label
set_d_b:
    mov byte ptr [target_drv_idx], 1
    jmp short init_label
set_d_c:
    mov byte ptr [target_drv_idx], 2
    jmp short init_label
set_d_d:
    mov byte ptr [target_drv_idx], 3

init_label:
    call clear_vol_label
    call probe_target_drive

main_menu:
    call clear_screen
    mov si, offset msg_title
    call print_asciiz

    call print_current_config

    mov si, offset msg_menu
    call print_asciiz

menu_wait:
    xor ah, ah
    int 16h
    cmp al, 1Bh
    je near ptr do_exit
    cmp al, '0'
    je near ptr do_exit
    cmp al, '1'
    je near ptr opt_select_drive
    cmp al, '2'
    je near ptr opt_toggle_quick
    cmp al, '3'
    je near ptr opt_select_size
    cmp al, '4'
    je near ptr opt_set_label
    cmp al, '5'
    je near ptr opt_toggle_sys
    cmp al, '6'
    je near ptr opt_start_format
    cmp al, '?'
    je near ptr opt_help
    call to_upper_al
    cmp al, 'H'
    je near ptr opt_help
    jmp short menu_wait

; ----------------------------------------------------------------------------
; Option 1: Ziellaufwerk A: / B: / C: / D: waehlen
; ----------------------------------------------------------------------------
opt_select_drive:
    call clear_screen
    mov si, offset msg_sel_drv
    call print_asciiz
osd_wait:
    xor ah, ah
    int 16h
    cmp al, 1Bh
    je near ptr main_menu
    call to_upper_al
    cmp al, 'A'
    jb short osd_wait
    cmp al, 'D'
    ja short osd_wait
    sub al, 'A'
    mov byte ptr [target_drv_idx], al
    call probe_target_drive
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 2: Modus umschalten (/Q Schnell vs. /U Vollstaendig)
; ----------------------------------------------------------------------------
opt_toggle_quick:
    xor byte ptr [opt_quick], 1
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 3: Diskettenformat (/F:360 / 720 / 1.2 / 1.44) waehlen
; ----------------------------------------------------------------------------
opt_select_size:
    call clear_screen
    mov si, offset msg_sel_size
    call print_asciiz
oss_wait:
    xor ah, ah
    int 16h
    cmp al, 1Bh
    je near ptr main_menu
    cmp al, '0'
    je near ptr main_menu
    cmp al, '1'
    je short oss_360
    cmp al, '2'
    je short oss_720
    cmp al, '3'
    je short oss_12
    cmp al, '4'
    je short oss_144
    jmp short oss_wait
oss_360:
    mov byte ptr [fmt_preset], 1
    jmp short oss_apply
oss_720:
    mov byte ptr [fmt_preset], 2
    jmp short oss_apply
oss_12:
    mov byte ptr [fmt_preset], 3
    jmp short oss_apply
oss_144:
    mov byte ptr [fmt_preset], 4
oss_apply:
    call apply_floppy_preset
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 4: Datentraegerbezeichnung (/V:Label, max. 11 Zeichen)
; ----------------------------------------------------------------------------
opt_set_label:
    call clear_screen
    mov si, offset msg_ask_label
    call print_asciiz
    call read_vol_label
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 5: System-Bootflag (/S) umschalten
; ----------------------------------------------------------------------------
opt_toggle_sys:
    xor byte ptr [opt_sys], 1
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option H / ?: MS-DOS 6.0 - 6.22 FORMAT-Beispiele
; ----------------------------------------------------------------------------
opt_help:
    call clear_screen
    mov si, offset msg_help_screen
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

; ----------------------------------------------------------------------------
; Option 6: Formatierung ausfuehren
; ----------------------------------------------------------------------------
opt_start_format:
    call clear_screen
    mov si, offset msg_hdr_run
    call print_asciiz

    call probe_target_drive
    cmp byte ptr [drv_ready], 1
    je short osf_drv_ok
    mov si, offset msg_drv_not_ready
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

osf_drv_ok:
    cmp byte ptr [target_drv_idx], 2
    jae short osf_hdd_warn

    ; Diskette: EINGABE abwarten wie MS-DOS FORMAT
    mov si, offset msg_insert_disk1
    call print_asciiz
    mov al, byte ptr [target_drv_idx]
    add al, 'A'
    call putc_bios
    mov si, offset msg_insert_disk2
    call print_asciiz
osf_wait_enter:
    xor ah, ah
    int 16h
    cmp al, 1Bh
    je near ptr main_menu
    cmp al, 0Dh
    jne short osf_wait_enter
    mov si, offset msg_crlf
    call print_asciiz
    jmp short osf_do_it

osf_hdd_warn:
    cmp byte ptr [part_found], 1
    je short osf_hdd_confirm
    mov si, offset msg_no_part
    call print_asciiz
    call wait_key
    jmp near ptr main_menu

osf_hdd_confirm:
    mov si, offset msg_hdd_warn1
    call print_asciiz
    mov al, byte ptr [target_drv_idx]
    add al, 'A'
    call putc_bios
    mov si, offset msg_hdd_warn2
    call print_asciiz
    call ask_yes_no
    jnc near ptr main_menu

osf_do_it:
    call execute_format
    jc short osf_failed

    call print_format_summary
    call wait_key
    jmp near ptr main_menu

osf_failed:
    mov si, offset msg_fmt_failed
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
; Laufwerksparameter ueber BIOS INT 13h ermitteln
; ----------------------------------------------------------------------------
probe_target_drive proc near
    push eax
    push ebx
    push cx
    push dx
    push di
    push es

    mov byte ptr [drv_ready], 0
    mov byte ptr [part_found], 0
    mov dword ptr [part_start_lba], 0

    call get_bios_dl            ; DL = 00h, 01h, 80h, 81h
    push dx
    xor ax, ax
    mov es, ax
    xor di, di
    mov ah, 08h
    int 13h
    pop ax                      ; AL = urspruengliches DL
    jc near ptr ptd_fail

    cmp al, 80h
    jae short ptd_hdd

    ; Floppy: BL = Laufwerkstyp (1=360K, 2=1.2M, 3=720K, 4=1.44M)
    cmp bl, 1
    je short ptd_f360
    cmp bl, 2
    je short ptd_f12
    cmp bl, 3
    je short ptd_f720
    mov byte ptr [fmt_preset], 4
    jmp short ptd_fapply
ptd_f360:
    mov byte ptr [fmt_preset], 1
    jmp short ptd_fapply
ptd_f720:
    mov byte ptr [fmt_preset], 2
    jmp short ptd_fapply
ptd_f12:
    mov byte ptr [fmt_preset], 3
ptd_fapply:
    call apply_floppy_preset
    mov byte ptr [drv_ready], 1
    jmp near ptr ptd_done

ptd_hdd:
    ; Festplattenanzahl in DL pruefen
    test dl, dl
    jz near ptr ptd_fail
    sub al, 80h
    cmp al, dl
    jae near ptr ptd_fail

    ; Geometrie aus CH/CL/DH sichern
    movzx ax, cl
    and ax, 003Fh
    mov word ptr [geo_spt], ax
    movzx ax, dh
    inc ax
    mov word ptr [geo_heads], ax

    ; MBR lesen und erste DOS-Partition suchen
    call get_bios_dl
    mov ax, ds
    mov es, ax
    mov bx, offset sec_buf
    mov cx, 0001h
    xor dh, dh
    mov ax, 0201h
    int 13h
    jc short ptd_fail

    mov byte ptr [drv_ready], 1
    cmp word ptr [sec_buf + 1FEh], 0AA55h
    jne short ptd_done

    mov si, offset sec_buf + 1BEh
    mov cx, 4
ptd_p_loop:
    mov al, byte ptr [si + 4]
    cmp al, 01h
    je short ptd_p_found
    cmp al, 04h
    je short ptd_p_found
    cmp al, 06h
    je short ptd_p_found
    cmp al, 0Eh
    je short ptd_p_found
    add si, 16
    loop ptd_p_loop
    jmp short ptd_done

ptd_p_found:
    mov eax, dword ptr [si + 8]
    mov dword ptr [part_start_lba], eax
    mov eax, dword ptr [si + 12]
    mov dword ptr [fmt_total_secs], eax
    call setup_hdd_fat_params
    mov byte ptr [part_found], 1
    jmp short ptd_done

ptd_fail:
    mov byte ptr [drv_ready], 0

ptd_done:
    pop es
    pop di
    pop dx
    pop cx
    pop ebx
    pop eax
    ret
probe_target_drive endp

apply_floppy_preset proc near
    mov al, byte ptr [fmt_preset]
    cmp al, 1
    je short afp_360
    cmp al, 2
    je short afp_720
    cmp al, 3
    je afp_12

    ; 1.44 MB
    mov dword ptr [fmt_total_secs], 2880
    mov word ptr [geo_spt], 18
    mov word ptr [geo_heads], 2
    mov byte ptr [bpb_spc], 1
    mov word ptr [bpb_root_cnt], 224
    mov byte ptr [bpb_media], 0F0h
    mov word ptr [bpb_fat_secs], 9
    mov byte ptr [is_fat16], 0
    ret
afp_360:
    mov dword ptr [fmt_total_secs], 720
    mov word ptr [geo_spt], 9
    mov word ptr [geo_heads], 2
    mov byte ptr [bpb_spc], 2
    mov word ptr [bpb_root_cnt], 112
    mov byte ptr [bpb_media], 0FDh
    mov word ptr [bpb_fat_secs], 2
    mov byte ptr [is_fat16], 0
    ret
afp_720:
    mov dword ptr [fmt_total_secs], 1440
    mov word ptr [geo_spt], 9
    mov word ptr [geo_heads], 2
    mov byte ptr [bpb_spc], 2
    mov word ptr [bpb_root_cnt], 112
    mov byte ptr [bpb_media], 0F9h
    mov word ptr [bpb_fat_secs], 3
    mov byte ptr [is_fat16], 0
    ret
afp_12:
    mov dword ptr [fmt_total_secs], 2400
    mov word ptr [geo_spt], 15
    mov word ptr [geo_heads], 2
    mov byte ptr [bpb_spc], 1
    mov word ptr [bpb_root_cnt], 224
    mov byte ptr [bpb_media], 0F9h
    mov word ptr [bpb_fat_secs], 7
    mov byte ptr [is_fat16], 0
    ret
apply_floppy_preset endp

setup_hdd_fat_params proc near
    mov eax, dword ptr [fmt_total_secs]
    mov byte ptr [bpb_media], 0F8h
    mov word ptr [bpb_root_cnt], 512

    cmp eax, 32680
    jae short shf_fat16
    mov byte ptr [is_fat16], 0
    mov byte ptr [bpb_spc], 4
    jmp short shf_calc_fat

shf_fat16:
    mov byte ptr [is_fat16], 1
    mov byte ptr [bpb_spc], 4
    cmp eax, 262144             ; > 128 MB -> 8 Sektoren/Cluster
    jb short shf_calc_fat
    mov byte ptr [bpb_spc], 8
    cmp eax, 524288             ; > 256 MB -> 16 Sektoren/Cluster
    jb short shf_calc_fat
    mov byte ptr [bpb_spc], 16
    cmp eax, 1048576            ; > 512 MB -> 32 Sektoren/Cluster
    jb short shf_calc_fat
    mov byte ptr [bpb_spc], 32

shf_calc_fat:
    ; Cluster = total_secs / spc; FAT-Sektoren grob = (Cluster * 2 + 511) / 512
    movzx ebx, byte ptr [bpb_spc]
    xor edx, edx
    div ebx
    cmp byte ptr [is_fat16], 1
    je short shf_f16_sz
    ; FAT12: (Cluster * 3 / 2 + 511) / 512
    mov ebx, eax
    shr ebx, 1
    add eax, ebx
    add eax, 515
    shr eax, 9
    mov word ptr [bpb_fat_secs], ax
    ret
shf_f16_sz:
    shl eax, 1
    add eax, 515
    shr eax, 9
    mov word ptr [bpb_fat_secs], ax
    ret
setup_hdd_fat_params endp

; ----------------------------------------------------------------------------
; Eigentliche Formatierung (Vollstaendig / Schnell + Bootsektor + FAT + Root)
; Ausgang: CF=0 Erfolg, CF=1 Fehler
; ----------------------------------------------------------------------------
execute_format proc near
    push eax
    push ebx
    push ecx
    push edx
    push si
    push di

    ; Seriennummer aus BIOS-Timer (INT 1Ah AH=00h) generieren
    xor ah, ah
    int 1Ah
    shl ecx, 16
    mov cx, dx
    mov dword ptr [vol_serial], ecx

    ; Bei Vollstaendiger Formatierung (/U): Metadaten + Datenbereich mit 0F6h fuellen
    cmp byte ptr [opt_quick], 1
    je near ptr ef_skip_wipe

    mov di, offset sec_buf
    mov cx, 512
    mov al, 0F6h
    rep stosb

    mov si, offset msg_formatting
    call print_asciiz

    xor ecx, ecx                ; relative LBA-Zaehler
    mov ebx, dword ptr [fmt_total_secs]
    ; Auf max. 2880 oder 4096 Schreib-Schritte Fortschritt begrenzen?
    ; Alle Sektoren der Diskette / Partition schreiben (mit %-Anzeige alle 64 Sektoren)
ef_wipe_loop:
    cmp ecx, ebx
    jae short ef_wipe_done

    mov eax, ecx
    add eax, dword ptr [part_start_lba]
    call bios_write_lba
    jc near ptr ef_fail

    test cl, 3Fh
    jnz short ef_wipe_next
    ; Prozent = (ecx * 100) / ebx
    push eax
    push ebx
    push ecx
    push edx
    mov eax, ecx
    mov edx, 100
    mul edx
    div ebx
    call print_pct_inline
    pop edx
    pop ecx
    pop ebx
    pop eax

ef_wipe_next:
    inc ecx
    jmp short ef_wipe_loop

ef_wipe_done:
    mov eax, 100
    call print_pct_inline
    mov si, offset msg_crlf
    call print_asciiz

ef_skip_wipe:
    ; 1. Bootsektor im Puffer aufbauen und schreiben
    call build_boot_sector
    mov eax, dword ptr [part_start_lba]
    call bios_write_lba
    jc near ptr ef_fail

    ; 2. FAT1 & FAT2 initialisieren
    mov si, offset msg_writing_fat
    call print_asciiz

    xor bx, bx
ef_fat_loop:
    cmp bx, word ptr [bpb_fat_secs]
    jae short ef_fat_done

    call zero_sec_buf
    test bx, bx
    jnz short ef_fat_wr
    mov al, byte ptr [bpb_media]
    mov byte ptr [sec_buf + 0], al
    mov byte ptr [sec_buf + 1], 0FFh
    mov byte ptr [sec_buf + 2], 0FFh
    cmp byte ptr [is_fat16], 1
    jne short ef_fat_wr
    mov byte ptr [sec_buf + 3], 0FFh

ef_fat_wr:
    ; FAT1 schreiben: start + 1 + bx
    movzx eax, bx
    inc eax
    add eax, dword ptr [part_start_lba]
    call bios_write_lba
    jc near ptr ef_fail

    ; FAT2 schreiben: start + 1 + bpb_fat_secs + bx
    movzx eax, word ptr [bpb_fat_secs]
    add ax, bx
    inc eax
    add eax, dword ptr [part_start_lba]
    call bios_write_lba
    jc near ptr ef_fail

    inc bx
    jmp short ef_fat_loop

ef_fat_done:
    ; 3. Root Directory Sektoren berechnen und schreiben
    movzx ecx, word ptr [bpb_root_cnt]
    shr ecx, 4                  ; 16 Eintraege pro 512-Byte-Sektor

    movzx edx, word ptr [bpb_fat_secs]
    shl edx, 1
    inc edx                     ; erster Root-Sektor relativ zu Partition

    xor bx, bx
ef_root_loop:
    cmp bx, cx
    jae short ef_ok

    call zero_sec_buf
    test bx, bx
    jnz short ef_root_wr

    ; Falls Volume Label nicht leer -> als 1. Dir-Eintrag (Attr 08h) schreiben
    cmp byte ptr [vol_label], ' '
    je short ef_root_wr
    push cx
    push si
    push di
    mov si, offset vol_label
    mov di, offset sec_buf
    mov cx, 11
    rep movsb
    mov byte ptr [sec_buf + 11], 08h    ; ATTR_VOLUME_ID
    pop di
    pop si
    pop cx

ef_root_wr:
    mov eax, edx
    movzx esi, bx
    add eax, esi
    add eax, dword ptr [part_start_lba]
    call bios_write_lba
    jc short ef_fail

    inc bx
    jmp short ef_root_loop

ef_ok:
    clc
    jmp short ef_exit

ef_fail:
    stc

ef_exit:
    pop di
    pop si
    pop edx
    pop ecx
    pop ebx
    pop eax
    ret
execute_format endp

build_boot_sector proc near
    push ax
    push cx
    push si
    push di

    call zero_sec_buf

    ; Jump + OEM-ID
    mov byte ptr [sec_buf + 0], 0EBh
    mov byte ptr [sec_buf + 1], 3Ch
    mov byte ptr [sec_buf + 2], 90h

    mov si, offset str_oem_id
    mov di, offset sec_buf + 3
    mov cx, 8
    rep movsb

    ; Standard-BPB
    mov word ptr [sec_buf + 0Bh], 512
    mov al, byte ptr [bpb_spc]
    mov byte ptr [sec_buf + 0Dh], al
    mov word ptr [sec_buf + 0Eh], 1
    mov byte ptr [sec_buf + 10h], 2
    mov ax, word ptr [bpb_root_cnt]
    mov word ptr [sec_buf + 11h], ax

    mov eax, dword ptr [fmt_total_secs]
    cmp eax, 65535
    ja short bbs_big_tot
    mov word ptr [sec_buf + 13h], ax
    mov dword ptr [sec_buf + 20h], 0
    jmp short bbs_media
bbs_big_tot:
    mov word ptr [sec_buf + 13h], 0
    mov dword ptr [sec_buf + 20h], eax

bbs_media:
    mov al, byte ptr [bpb_media]
    mov byte ptr [sec_buf + 15h], al
    mov ax, word ptr [bpb_fat_secs]
    mov word ptr [sec_buf + 16h], ax
    mov ax, word ptr [geo_spt]
    mov word ptr [sec_buf + 18h], ax
    mov ax, word ptr [geo_heads]
    mov word ptr [sec_buf + 1Ah], ax
    mov eax, dword ptr [part_start_lba]
    mov dword ptr [sec_buf + 1Ch], eax

    ; Extended BPB
    call get_bios_dl
    mov byte ptr [sec_buf + 24h], dl
    mov byte ptr [sec_buf + 26h], 29h
    mov eax, dword ptr [vol_serial]
    mov dword ptr [sec_buf + 27h], eax

    mov si, offset vol_label
    mov di, offset sec_buf + 2Bh
    mov cx, 11
    rep movsb

    mov si, offset str_fs_fat12
    cmp byte ptr [is_fat16], 1
    jne short bbs_fs_cp
    mov si, offset str_fs_fat16
bbs_fs_cp:
    mov di, offset sec_buf + 36h
    mov cx, 8
    rep movsb

    ; Kleiner Boot-Stub (falls ohne Systemdateien gebootet wird)
    mov si, offset boot_stub_code
    mov di, offset sec_buf + 3Eh
    mov cx, offset boot_stub_end - offset boot_stub_code
    rep movsb

    mov word ptr [sec_buf + 1FEh], 0AA55h

    pop di
    pop si
    pop cx
    pop ax
    ret
build_boot_sector endp

; Kleiner Bootsektor-Meldungsstub (Offset 3Eh im Bootsektor)
boot_stub_code:
    db 0FAh                     ; cli
    db 33h, 0C0h                ; xor ax, ax
    db 8Eh, 0D8h                ; mov ds, ax
    db 0FBh                     ; sti
    db 0BEh, 58h, 7Ch           ; mov si, 7C58h (Text nach Stub)
    db 0ACh                     ; lodsb
    db 84h, 0C0h                ; test al, al
    db 74h, 06h                 ; jz +6
    db 0B4h, 0Eh                ; mov ah, 0Eh
    db 0CDh, 10h                ; int 10h
    db 0EBh, 0F5h               ; jmp -11
    db 32h, 0E4h                ; xor ah, ah
    db 0CDh, 16h                ; int 16h
    db 0CDh, 19h                ; int 19h
    db "KLUTECH-DOS: Kein Systemdatentraeger. Taste druecken...", 0Dh, 0Ah, 0
boot_stub_end:

; ----------------------------------------------------------------------------
; BIOS Sektor-Schreiben (LBA in EAX -> sec_buf), bis zu 3 Versuche
; ----------------------------------------------------------------------------
bios_write_lba proc near
    push eax
    push bx
    push cx
    push edx
    push si
    push es

    call lba_to_chs             ; setzt CH, CL, DH
    call get_bios_dl            ; setzt DL

    mov si, 3                   ; 3 Versuche
bwl_retry:
    push ax
    mov ax, ds
    mov es, ax
    mov bx, offset sec_buf
    mov ax, 0301h
    int 13h
    pop ax
    jnc short bwl_ok

    push ax
    xor ah, ah
    int 13h                     ; BIOS Disk Reset
    pop ax
    dec si
    jnz short bwl_retry
    stc
    jmp short bwl_done

bwl_ok:
    clc

bwl_done:
    pop es
    pop si
    pop edx
    pop cx
    pop bx
    pop eax
    ret
bios_write_lba endp

; Eingang: EAX = LBA -> Ausgang: CH=Cyl[7:0], CL=(Cyl[9:8]<<6)|Sec, DH=Head
lba_to_chs proc near
    push eax
    push ebx
    push dx

    movzx ebx, word ptr [geo_spt]
    test ebx, ebx
    jnz short l2c_d1
    mov bx, 18
l2c_d1:
    xor edx, edx
    div ebx
    mov cl, dl
    inc cl
    and cl, 3Fh

    movzx ebx, word ptr [geo_heads]
    test ebx, ebx
    jnz short l2c_d2
    mov bx, 2
l2c_d2:
    xor edx, edx
    div ebx
    mov dh, dl
    cmp eax, 1023
    jbe short l2c_cyl
    mov eax, 1023
l2c_cyl:
    mov ch, al
    shl ah, 6
    or cl, ah

    pop bx
    mov dl, bl
    pop ebx
    pop eax
    ret
lba_to_chs endp

get_bios_dl proc near
    mov dl, byte ptr [target_drv_idx]
    cmp dl, 0
    je short gbd_00
    cmp dl, 1
    je short gbd_01
    cmp dl, 2
    je short gbd_80
    mov dl, 81h
    ret
gbd_00:
    mov dl, 00h
    ret
gbd_01:
    mov dl, 01h
    ret
gbd_80:
    mov dl, 80h
    ret
get_bios_dl endp

zero_sec_buf proc near
    push ax
    push cx
    push di
    mov di, offset sec_buf
    mov cx, 256
    xor ax, ax
    rep stosw
    pop di
    pop cx
    pop ax
    ret
zero_sec_buf endp

; ----------------------------------------------------------------------------
; UI-Ausgabe & Zusammenfassung (MS-DOS 6.22 FORMAT-Stil)
; ----------------------------------------------------------------------------
print_current_config proc near
    push eax
    push si

    mov si, offset msg_cfg_drv
    call print_asciiz
    mov al, byte ptr [target_drv_idx]
    add al, 'A'
    call putc_bios
    mov al, ':'
    call putc_bios
    cmp byte ptr [drv_ready], 1
    je short pcc_rdy
    mov si, offset msg_cfg_nr
    call print_asciiz
    jmp short pcc_mode
pcc_rdy:
    mov si, offset msg_cfg_ok
    call print_asciiz

pcc_mode:
    mov si, offset msg_cfg_mode
    call print_asciiz
    cmp byte ptr [opt_quick], 1
    je short pcc_q
    mov si, offset msg_mode_u
    jmp short pcc_m_out
pcc_q:
    mov si, offset msg_mode_q
pcc_m_out:
    call print_asciiz

    mov si, offset msg_cfg_size
    call print_asciiz
    mov eax, dword ptr [fmt_total_secs]
    shr eax, 1                  ; Sektoren / 2 = KB
    call print_dec_u32
    mov si, offset msg_kb_crlf
    call print_asciiz

    mov si, offset msg_cfg_lbl
    call print_asciiz
    mov si, offset vol_label
    mov cx, 11
pcc_lbl_lp:
    lodsb
    call putc_bios
    loop pcc_lbl_lp
    mov si, offset msg_crlf
    call print_asciiz

    mov si, offset msg_cfg_sys
    call print_asciiz
    cmp byte ptr [opt_sys], 1
    je short pcc_s_on
    mov si, offset msg_off
    jmp short pcc_s_out
pcc_s_on:
    mov si, offset msg_on
pcc_s_out:
    call print_asciiz

    pop si
    pop eax
    ret
print_current_config endp

print_format_summary proc near
    push eax
    push ebx
    push edx
    push si

    mov si, offset msg_sum_hdr
    call print_asciiz

    ; Gesamtbytes = fmt_total_secs * 512
    mov eax, dword ptr [fmt_total_secs]
    shl eax, 9
    call print_dec_u32
    mov si, offset msg_sum_tot
    call print_asciiz

    ; Nutzbare Daten-Sektoren berechnen
    movzx ebx, word ptr [bpb_fat_secs]
    shl ebx, 1
    inc ebx                     ; + Bootsektor
    movzx edx, word ptr [bpb_root_cnt]
    shr edx, 4
    add ebx, edx
    mov eax, dword ptr [fmt_total_secs]
    sub eax, ebx
    mov dword ptr [tmp_data_secs], eax

    shl eax, 9
    call print_dec_u32
    mov si, offset msg_sum_avail
    call print_asciiz

    ; Bytes pro Zuordnungseinheit
    movzx eax, byte ptr [bpb_spc]
    shl eax, 9
    call print_dec_u32
    mov si, offset msg_sum_clusz
    call print_asciiz

    ; Anzahl Zuordnungseinheiten
    mov eax, dword ptr [tmp_data_secs]
    movzx ebx, byte ptr [bpb_spc]
    xor edx, edx
    div ebx
    call print_dec_u32
    mov si, offset msg_sum_clucnt
    call print_asciiz

    ; Datentraegernummer XXXX-XXXX
    mov si, offset msg_sum_serial
    call print_asciiz
    mov ax, word ptr [vol_serial + 2]
    call print_hex_u16
    mov al, '-'
    call putc_bios
    mov ax, word ptr [vol_serial + 0]
    call print_hex_u16
    mov si, offset msg_crlf
    call print_asciiz

    cmp byte ptr [opt_sys], 1
    jne short pfs_done
    mov si, offset msg_sys_note
    call print_asciiz

pfs_done:
    pop si
    pop edx
    pop ebx
    pop eax
    ret
print_format_summary endp

; ----------------------------------------------------------------------------
; Allgemeine Hilfsfunktionen
; ----------------------------------------------------------------------------
clear_vol_label proc near
    push ax
    push cx
    push di
    mov di, offset vol_label
    mov cx, 11
    mov al, ' '
    rep stosb
    pop di
    pop cx
    pop ax
    ret
clear_vol_label endp

read_vol_label proc near
    call clear_vol_label
    mov di, offset vol_label
    xor cx, cx
rvl_next:
    xor ah, ah
    int 16h
    cmp al, 0Dh
    je short rvl_done
    cmp al, 1Bh
    je short rvl_done
    cmp al, 08h
    je short rvl_bs
    cmp al, 20h
    jb short rvl_next
    cmp cx, 11
    jae short rvl_next
    call to_upper_al
    mov byte ptr [di], al
    call putc_bios
    inc di
    inc cx
    jmp short rvl_next
rvl_bs:
    test cx, cx
    jz short rvl_next
    dec di
    dec cx
    mov byte ptr [di], ' '
    mov al, 08h
    call putc_bios
    mov al, ' '
    call putc_bios
    mov al, 08h
    call putc_bios
    jmp short rvl_next
rvl_done:
    mov si, offset msg_crlf
    call print_asciiz
    ret
read_vol_label endp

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

print_pct_inline proc near
    push ax
    push si
    mov al, 0Dh
    call putc_bios
    mov si, offset msg_pct_prefix
    call print_asciiz
    call print_dec_u32
    mov si, offset msg_pct_suffix
    call print_asciiz
    pop si
    pop ax
    ret
print_pct_inline endp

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

print_hex_u16 proc near
    push ax
    push bx
    push cx
    mov bx, ax
    mov cx, 4
phu_lp:
    rol bx, 4
    mov al, bl
    and al, 0Fh
    add al, '0'
    cmp al, '9'
    jbe short phu_out
    add al, 7
phu_out:
    call putc_bios
    loop phu_lp
    pop cx
    pop bx
    pop ax
    ret
print_hex_u16 endp

; --- Variablen ---
target_drv_idx  db 0
drv_ready       db 0
part_found      db 0
opt_quick       db 1
opt_sys         db 0
fmt_preset      db 4
is_fat16        db 0
bpb_spc         db 1
bpb_media       db 0F0h
bpb_root_cnt    dw 224
bpb_fat_secs    dw 9
geo_spt         dw 18
geo_heads       dw 2
part_start_lba  dd 0
fmt_total_secs  dd 2880
tmp_data_secs   dd 0
vol_serial      dd 0
vol_label       db 11 dup(' ')

; --- Konstanten & Meldungen (MS-DOS 6.x FORMAT Stil) ---
str_oem_id      db "KLUTECH6"
str_fs_fat12    db "FAT12   "
str_fs_fat16    db "FAT16   "

msg_title       db "KLUTECH-DOS Datentraeger-Formatierung (KHFORMAT / FORMAT)", 0Dh, 0Ah
                db "=========================================================", 0Dh, 0Ah, 0
msg_cfg_drv     db "  Ziellaufwerk:          ", 0
msg_cfg_ok      db " (BIOS bereit)", 0Dh, 0Ah, 0
msg_cfg_nr      db " (nicht vorhanden / nicht bereit)", 0Dh, 0Ah, 0
msg_cfg_mode    db "  Formatiermodus:        ", 0
msg_mode_q      db "Schnellformatierung (/Q)", 0Dh, 0Ah, 0
msg_mode_u      db "Vollstaendig (/U - Sektoren ueberschreiben)", 0Dh, 0Ah, 0
msg_cfg_size    db "  Kapazitaet:            ", 0
msg_kb_crlf     db " KB", 0Dh, 0Ah, 0
msg_cfg_lbl     db "  Datentraegername (/V): ", 0
msg_cfg_sys     db "  System-Flag (/S):      ", 0
msg_on          db "EIN (System-Hinweis nach Formatierung)", 0Dh, 0Ah, 0
msg_off         db "AUS", 0Dh, 0Ah, 0

msg_menu        db 0Dh, 0Ah, "Optionen:", 0Dh, 0Ah
                db "  1. Ziellaufwerk waehlen (A: / B: / C: / D:)", 0Dh, 0Ah
                db "  2. Modus wechseln (/Q Schnell <-> /U Vollstaendig)", 0Dh, 0Ah
                db "  3. Diskettengroesse waehlen (/F:360/720/1.2/1.44)", 0Dh, 0Ah
                db "  4. Datentraegerbezeichnung setzen (/V:Label)", 0Dh, 0Ah
                db "  5. Systemdatei-Option (/S) umschalten", 0Dh, 0Ah
                db "  6. Formatierung JETZT starten", 0Dh, 0Ah
                db "  H. Hilfe & MS-DOS 6.x FORMAT-Beispiele (?)", 0Dh, 0Ah
                db "  0. KHFORMAT beenden (ESC)", 0Dh, 0Ah, 0Dh, 0Ah
                db "Ihre Auswahl: ", 0

msg_sel_drv     db "Ziellaufwerk waehlen (A, B, C, D oder ESC fuer Zurueck): ", 0
msg_sel_size    db "Diskettenformat waehlen (/F):", 0Dh, 0Ah
                db "  1. 360 KB  (5.25 Zoll DD)", 0Dh, 0Ah
                db "  2. 720 KB  (3.5  Zoll DD)", 0Dh, 0Ah
                db "  3. 1.2 MB  (5.25 Zoll HD)", 0Dh, 0Ah
                db "  4. 1.44 MB (3.5  Zoll HD)", 0Dh, 0Ah
                db "  0. Zurueck (ESC)", 0Dh, 0Ah, 0Dh, 0Ah
                db "Auswahl: ", 0
msg_ask_label   db "Datentraegerbezeichnung (max. 11 Zeichen, EINGABE = ohne): ", 0

msg_hdr_run     db "Formatierung vorbereiten", 0Dh, 0Ah
                db "------------------------", 0Dh, 0Ah, 0
msg_drv_not_ready db "Laufwerk nicht vorhanden oder nicht bereit.", 0Dh, 0Ah, 0
msg_no_part     db "Keine primaere DOS-Partition gefunden! Bitte zuerst KHPM ausfuehren.", 0Dh, 0Ah, 0
msg_insert_disk1 db "Legen Sie eine neue Diskette in Laufwerk ", 0
msg_insert_disk2 db ": ein,", 0Dh, 0Ah
                db "und druecken Sie die EINGABETASTE (ESC = Abbruch)...", 0
msg_hdd_warn1   db "WARNUNG: ALLE DATEN AUF FESTPLATTE ", 0
msg_hdd_warn2   db ": GEHEN VERLOREN!", 0Dh, 0Ah
                db "Formatierung fortsetzen (J/N)? ", 0

msg_formatting  db "Sektoren werden formatiert...", 0Dh, 0Ah, 0
msg_pct_prefix  db "  Fortschritt: ", 0
msg_pct_suffix  db " %   ", 0
msg_writing_fat db "Schreibe Bootsektor, FAT1/FAT2 und Stammverzeichnis...", 0Dh, 0Ah, 0
msg_fmt_failed  db "Formatierung wegen BIOS-Schreibfehler abgebrochen.", 0Dh, 0Ah, 0

msg_sum_hdr     db 0Dh, 0Ah, "Formatierung abgeschlossen.", 0Dh, 0Ah, "  ", 0
msg_sum_tot     db " Bytes Speicherplatz gesamt", 0Dh, 0Ah, "  ", 0
msg_sum_avail   db " Bytes auf Datentraeger verfuegbar", 0Dh, 0Ah, 0Dh, 0Ah, "  ", 0
msg_sum_clusz   db " Bytes in jeder Zuordnungseinheit", 0Dh, 0Ah, "  ", 0
msg_sum_clucnt  db " Zuordnungseinheiten verfuegbar", 0Dh, 0Ah, 0Dh, 0Ah, 0
msg_sum_serial  db "Datentraegernummer: ", 0
msg_sys_note    db "Hinweis (/S): Systemdateien (IO/KERNEL/KHCOMMAND) ueber SYS-Tool kopieren.", 0Dh, 0Ah, 0

msg_press_key   db 0Dh, 0Ah, "Weiter mit beliebiger Taste . . .", 0
msg_crlf        db 0Dh, 0Ah, 0
msg_exit        db "KHFORMAT beendet.", 0Dh, 0Ah, 0

msg_help_screen db "KHFORMAT / FORMAT - Beispiele im Stil von MS-DOS 6.0 bis 6.22", 0Dh, 0Ah
                db "==============================================================", 0Dh, 0Ah, 0Dh, 0Ah
                db "  FORMAT A:             Standardformatierung einer Diskette", 0Dh, 0Ah
                db "  FORMAT A: /Q          Schnellformatierung (FAT/Root loeschen)", 0Dh, 0Ah
                db "  FORMAT A: /U          Vollstaendige Formatierung ohne Sicherung", 0Dh, 0Ah
                db "  FORMAT A: /F:720      Formatiert 3.5-Zoll-Diskette auf 720 KB", 0Dh, 0Ah
                db "  FORMAT A: /F:1.44     Formatiert 3.5-Zoll-Diskette auf 1.44 MB", 0Dh, 0Ah
                db "  FORMAT A: /V:DATEN    Vergibt Datentraegerbezeichnung 'DATEN'", 0Dh, 0Ah
                db "  FORMAT C: /S          Formatiert Festplatte C: (nach KHPM)", 0Dh, 0Ah, 0Dh, 0Ah
                db "Hinweis: Bei C:/D: wird automatisch der Startsektor der ersten", 0Dh, 0Ah
                db "primaeren DOS-Partition aus dem MBR verwendet.", 0Dh, 0Ah, 0

; --- 512-Byte Sektorpuffer ---
sec_buf         db 512 dup(0)

_TEXT ENDS
END start
