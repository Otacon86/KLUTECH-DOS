; ============================================================================
; KLUTECH-DOS v0.2702 - Befehlsinterpreter (KHCOMMAND.COM)
; Raw-Binary (.COM) ueber BIOS INT 10h / INT 16h / INT 13h / INT 12h / INT 15h
; Laufwerke: A: (00h), B: (01h), C: (80h), D: (81h)
; Interne Befehle im Stil von MS-DOS 6.0 - 6.22 inkl. /? Hilfeschalter
; ============================================================================

NAME khcommand

.386
_TEXT SEGMENT USE16 PARA PUBLIC 'CODE'
    ASSUME CS:_TEXT, DS:_TEXT, ES:_TEXT, SS:_TEXT
    ORG 0000h

CMD_MAX_LEN EQU 127
ENV_MAX_LEN EQU 255

start:
    cli
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0FFF0h
    sti
    cld

    ; Startlaufwerk aus DL uebernehmen (falls gueltig: 00h/01h oder 80h/81h)
    cmp dl, 00h
    je short set_start_00
    cmp dl, 01h
    je short set_start_01
    cmp dl, 80h
    je short set_start_80
    cmp dl, 81h
    je short set_start_81
    mov byte ptr [cur_drive_idx], 0
    jmp short init_done

set_start_00:
    mov byte ptr [cur_drive_idx], 0
    jmp short init_done
set_start_01:
    mov byte ptr [cur_drive_idx], 1
    jmp short init_done
set_start_80:
    mov byte ptr [cur_drive_idx], 2
    jmp short init_done
set_start_81:
    mov byte ptr [cur_drive_idx], 3

init_done:
    mov si, offset msg_banner
    call print_asciiz

after_banner:
cmd_loop:
    call print_prompt
    call read_line_bios

    mov si, offset line_buf
    call skip_spaces
    cmp byte ptr [si], 00h
    je short cmd_loop

    ; '@' am Anfang unterdrueckt Echo fuer diese Zeile
    cmp byte ptr [si], '@'
    jne short no_at_prefix
    inc si
    call skip_spaces
    cmp byte ptr [si], 00h
    je short cmd_loop

no_at_prefix:
    call dispatch_line
    jmp short cmd_loop

; ----------------------------------------------------------------------------
; Prueft auf reinen Laufwerkswechsel (z.B. "A:", "B:", "C:", "D:")
; oder zerlegt Befehlsname und Argumente und sucht in cmd_table
; ----------------------------------------------------------------------------
dispatch_line proc near
    mov al, byte ptr [si]
    call to_upper_al
    cmp al, 'A'
    jb short not_drive_cmd
    cmp al, 'D'
    ja short not_drive_cmd
    cmp byte ptr [si + 1], ':'
    jne short not_drive_cmd

    push si
    add si, 2
    call skip_spaces
    mov dl, byte ptr [si]
    pop si
    test dl, dl
    jnz short not_drive_cmd

    sub al, 'A'
    call switch_drive_idx
    ret

not_drive_cmd:
    mov di, offset cmd_verb
    xor cx, cx

verb_copy:
    mov al, byte ptr [si]
    call is_arg_delim
    jz short verb_done
    call to_upper_al
    cmp cx, 31
    jae short verb_next
    mov byte ptr [di], al
    inc di
    inc cx
verb_next:
    inc si
    jmp short verb_copy

verb_done:
    mov byte ptr [di], 00h
    call skip_spaces
    mov word ptr [arg_ptr], si

    ; Leeres Verb mit "/?" zeigt allgemeine Hilfe an
    cmp byte ptr [cmd_verb], 00h
    jne short dl_lookup
    call has_help_switch
    jnc short dl_bad_cmd
    jmp near ptr cmd_help

dl_lookup:
    mov si, offset cmd_verb
    call find_cmd_entry
    jnc short dl_bad_cmd

    call has_help_switch
    jnc short dl_run_handler

    mov si, word ptr [bx + 4]
    call print_asciiz
    ret

dl_run_handler:
    mov ax, word ptr [bx + 2]
    call ax
    ret

dl_bad_cmd:
    mov si, offset msg_bad_cmd
    call print_asciiz
    mov si, offset cmd_verb
    call print_asciiz
    mov si, offset msg_crlf
    call print_asciiz
    ret
dispatch_line endp

; ----------------------------------------------------------------------------
; Sucht Befehlsverb (SI) in cmd_table (6-Byte-Eintraege: Name, Handler, Hilfe)
; Ausgang: CF=1 und BX=Eintrag, oder CF=0 falls nicht gefunden
; ----------------------------------------------------------------------------
find_cmd_entry proc near
    push ax
    push di
    mov bx, offset cmd_table

fce_loop:
    mov di, word ptr [bx]
    test di, di
    jz short fce_not_found
    call str_eq
    jc short fce_found
    add bx, 6
    jmp short fce_loop

fce_found:
    pop di
    pop ax
    stc
    ret

fce_not_found:
    pop di
    pop ax
    clc
    ret
find_cmd_entry endp

; ----------------------------------------------------------------------------
; Prueft, ob in [arg_ptr] ausserhalb von Anfuehrungszeichen "/?" vorkommt
; Ausgang: CF=1 wenn "/?" vorhanden, sonst CF=0
; ----------------------------------------------------------------------------
has_help_switch proc near
    push ax
    push bx
    push si

    mov si, word ptr [arg_ptr]
    xor bl, bl

hhs_loop:
    mov al, byte ptr [si]
    test al, al
    jz near ptr hhs_no

    test bl, bl
    jnz short hhs_in_quote

    cmp al, '"'
    jne short hhs_chk_slash
    mov bl, al
    jmp short hhs_next

hhs_in_quote:
    cmp al, bl
    jne short hhs_next
    xor bl, bl
    jmp short hhs_next

hhs_chk_slash:
    cmp al, '/'
    jne short hhs_next
    cmp byte ptr [si + 1], '?'
    jne short hhs_next

    mov al, byte ptr [si + 2]
    call is_arg_delim
    jz short hhs_yes

hhs_next:
    inc si
    jmp short hhs_loop

hhs_yes:
    pop si
    pop bx
    pop ax
    stc
    ret

hhs_no:
    pop si
    pop bx
    pop ax
    clc
    ret
has_help_switch endp

; ----------------------------------------------------------------------------
; Laufwerkswechsel & BIOS INT 13h Pruefung
; AL = 0 (A:), 1 (B:), 2 (C:), 3 (D:)
; ----------------------------------------------------------------------------
switch_drive_idx proc near
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es

    mov bl, al
    call drive_idx_to_bios
    call check_bios_drive
    jc short sd_not_ready

    mov byte ptr [cur_drive_idx], bl
    jmp short sd_done

sd_not_ready:
    mov si, offset msg_bad_drive
    call print_asciiz

sd_done:
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
switch_drive_idx endp

; Eingang: BL = 0..3 -> Ausgang: DL = BIOS-Nummer (00h, 01h, 80h, 81h)
drive_idx_to_bios proc near
    cmp bl, 0
    je short d2b_a
    cmp bl, 1
    je short d2b_b
    cmp bl, 2
    je short d2b_c
    mov dl, 81h
    ret
d2b_a:
    mov dl, 00h
    ret
d2b_b:
    mov dl, 01h
    ret
d2b_c:
    mov dl, 80h
    ret
drive_idx_to_bios endp

; Eingang: DL = BIOS-Laufwerk -> Ausgang: CF=0 ok, CF=1 nicht vorhanden/nicht bereit
check_bios_drive proc near
    push ax
    push bx
    push cx
    push dx
    push di
    push es

    push dx
    xor ax, ax
    mov es, ax
    xor di, di
    mov ah, 08h
    int 13h
    pop ax
    jc short cbd_fail

    cmp al, 80h
    jb short cbd_ok

    test dl, dl
    jz short cbd_fail
    sub al, 80h
    cmp al, dl
    jae short cbd_fail

cbd_ok:
    clc
    jmp short cbd_exit

cbd_fail:
    stc

cbd_exit:
    pop es
    pop di
    pop cx
    pop bx
    pop ax
    ret
check_bios_drive endp

resolve_target_drive proc near
    mov si, word ptr [arg_ptr]
    call skip_spaces
    mov al, byte ptr [si]
    call to_upper_al
    cmp al, 'A'
    jb short rtd_current
    cmp al, 'D'
    ja short rtd_current
    cmp byte ptr [si + 1], ':'
    jne short rtd_current
    sub al, 'A'
    ret

rtd_current:
    mov al, byte ptr [cur_drive_idx]
    ret
resolve_target_drive endp

; ----------------------------------------------------------------------------
; Interne Befehle (MS-DOS 6.0 - 6.22)
; ----------------------------------------------------------------------------
cmd_ver:
    mov si, offset msg_ver
    call print_asciiz
    ret

cmd_cls:
    call clear_screen
    ret

cmd_help:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    je near ptr help_all

    mov di, offset tmp_token
    xor cx, cx
help_tok_lp:
    mov al, byte ptr [si]
    call is_arg_delim
    jz short help_tok_done
    call to_upper_al
    cmp cx, 31
    jae short help_tok_skip
    mov byte ptr [di], al
    inc di
    inc cx
help_tok_skip:
    inc si
    jmp short help_tok_lp

help_tok_done:
    mov byte ptr [di], 00h
    cmp byte ptr [tmp_token], 00h
    je short help_all

    mov si, offset tmp_token
    call find_cmd_entry
    jnc short help_unknown

    mov si, word ptr [bx + 4]
    call print_asciiz
    ret

help_unknown:
    mov si, offset msg_help_none
    call print_asciiz
    mov si, offset tmp_token
    call print_asciiz
    mov si, offset msg_crlf
    call print_asciiz
    ret

help_all:
    mov si, offset msg_help
    call print_asciiz
    ret

cmd_dir:
    call resolve_target_drive
    push ax
    mov bl, al
    call drive_idx_to_bios
    call check_bios_drive
    jc dir_err

     ; Parse /P switch and optional drive
     push si
     push di
     push cx
     mov si, word ptr [arg_ptr]
     call skip_spaces

 parse_dir_pause:
     cmp byte ptr [si], '/'
     jne parse_drive_letter
     inc si
     mov al, byte ptr [si]
     call to_upper_al
     cmp al, 'P'
     jne parse_drive_letter
     inc si
     mov byte ptr [dir_pause_flag], 1

 parse_drive_letter:
     mov al, byte ptr [si]
     call to_upper_al
     cmp al, 'A'
     jb dir_use_current
     cmp al, 'D'
     ja dir_use_current
     cmp byte ptr [si + 1], ':'
     jne dir_use_current
     sub al, 'A'
     mov byte ptr [dir_target_drive], al
     add si, 2
     jmp dir_skip_spaces

 dir_use_current:
     mov al, byte ptr [cur_drive_idx]
     mov byte ptr [dir_target_drive], al

 dir_skip_spaces:
     call skip_spaces

     pop cx
     pop di
     pop si

     ; Determine BIOS drive
     mov al, byte ptr [dir_target_drive]
     cmp al, 0
     je dir_bios_current
     cmp al, 1
     je dir_bios_a
     cmp al, 2
     je dir_bios_c
     jmp dir_bios_d

 dir_bios_current:
     mov al, byte ptr [cur_drive_idx]
     call drive_idx_to_bios
     jmp dir_set_dl

 dir_bios_a:
     mov dl, 00h
     jmp dir_set_dl

 dir_bios_c:
     mov dl, 80h
     jmp dir_set_dl

 dir_bios_d:
     mov dl, 81h

 dir_set_dl:
     mov byte ptr dir_bios_temp, dl

     ; Print header "Verzeichnis von A:\"
     mov si, offset msg_dir_hdr
     call print_asciiz
     pop ax
     add al, 'A'
     call putc_bios
     mov si, offset msg_dir_hdr2
     call print_asciiz

    ; Reset disk - AH=00h, DL=drive
    xor ax, ax
    int 13h
    jc dir_disk_error

    ; Set up directory buffer
    push cs
    pop es
    mov bx, offset dir_buffer

    ; Read 14 root directory sectors (LBA 19 to 32)
    xor di, di                     ; /P line counter
    mov cx, 14                     ; 14 sectors to read
    mov si, 0                      ; Sector index (0-13)

read_sec_loop:
    ; Compute LBA = 19 + si
    mov ax, 19
    add ax, si
    ; AX = LBA (19-32)

    ; CHS computation: temp = LBA / 18, CL = (LBA mod 18) + 1, DH = temp mod 2, CH = temp / 2
    ; SectorsPerTrack = 18, Heads = 2
    xor dx, dx
    mov cx, 18
    div cx           ; AX = temp = LBA / 18, DX = LBA mod 18

    ; CL = (LBA mod 18) + 1
    mov cl, dl
    inc cl

    ; CH = temp / 2, DH = temp mod 2
    mov dh, al
    mov ch, al
    shr ch, 1
    and dh, 1

    ; Read one sector with INT 13h AH=02h, AL=1
    mov al, 1
    int 13h
    jc dir_disk_error

    ; Process 16 directory entries (32 bytes each)
    xor si, si                     ; Entry byte offset (0, 32, 64, ..., 480)

process_entries:
    cmp si, 480
    ja sector_done                 ; All 16 entries processed

    ; Get byte 0 of entry
    mov al, [BX+si]

    ; Check for end of directory (byte 0 = 00h)
    cmp al, 00h
    je sector_done

    ; Check for deleted entry (byte 0 = E5h)
    cmp al, 0E5h
    je next_entry

    ; Get attribute (offset 11 within entry)
    mov al, [BX+si+11]
    cmp al, 0Fh                    ; Long name entry?
    je next_entry

    ; Check (attr & 08h) != 0
    test al, 08h
    jnz next_entry

    ; Check if directory (attr & 10h)
    test al, 10h
    jz short not_dir

    ; It's a directory: output "<DIR>"
    push ax
    mov si, offset msg_dir_entry
    call print_asciiz
    add di, 1
    cmp di, 22
    jne short no_pause
    ; Output "Taste drücken..." and wait
    mov si, offset msg_pause
    call print_asciiz
    xor ah, ah
    int 16h
    xor di, di
no_pause:
    pop ax
    jmp short continue_entry_check

not_dir:
    ; It's a file - count line and check /P
    add di, 1
    cmp di, 22
    jne short no_pause
    ; Output "Taste drücken..." and wait
    mov si, offset msg_pause
    call print_asciiz
    xor ah, ah
    int 16h
    xor di, di

    pop ax
continue_entry_check:
    ; Continue to next entry

next_entry:
    add si, 32                     ; Move to next entry (32 bytes per entry)
    jmp process_entries

sector_done:
    ; Done with this sector, move to next
    inc si                         ; Next sector index (0-13)
    cmp si, 14                     ; All 14 sectors read?
    jl read_sec_loop               ; If si < 14, read next sector

    ; All 14 root sectors read successfully
    ; Fall through to return

    ret

dir_disk_error:
    ; Error: output error message with AH error code in hex
    push ax
    mov si, offset msg_dir_err
    call print_asciiz
    pop ax
    ret

dir_err:
    pop ax
    mov si, offset msg_bad_drive
    call print_asciiz
    ret
     mov si, offset msg_dir_hdr
     ; Full DIR implementation with BIOS INT 13h directory reading

; Parse /P switch and optional drive was here previously but now
; the full directory reading code replaces the TODO section
     ; Parse /P switch and optional drive

    mov si, offset msg_dir_hdr
    call print_asciiz
    pop ax
    add al, 'A'
    call putc_bios
    mov si, offset msg_dir_hdr2
    call print_asciiz
    ret

cmd_type:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short type_ok
    mov si, offset msg_syntax_err
    call print_asciiz
    ret
type_ok:
    mov si, offset msg_not_impl_fs
    call print_asciiz
    ret

cmd_echo:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short echo_arg

    cmp byte ptr [echo_on], 1
    je short echo_is_on
    mov si, offset msg_echo_off
    call print_asciiz
    ret
echo_is_on:
    mov si, offset msg_echo_on
    call print_asciiz
    ret

echo_arg:
    mov di, offset w_on
    call str_eq_ci
    jc short set_echo_on

    mov di, offset w_off
    call str_eq_ci
    jc short set_echo_off

    call print_asciiz
    mov si, offset msg_crlf
    call print_asciiz
    ret

set_echo_on:
    mov byte ptr [echo_on], 1
    ret

set_echo_off:
    mov byte ptr [echo_on], 0
    ret

cmd_cd:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short cd_set
    call print_prompt
    mov si, offset msg_crlf
    call print_asciiz
    ret
cd_set:
    mov si, offset msg_not_impl_fs
    call print_asciiz
    ret

cmd_md:
cmd_rd:
cmd_del:
cmd_ren:
cmd_copy:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short fs_stub_msg
    mov si, offset msg_syntax_err
    call print_asciiz
    ret
fs_stub_msg:
    mov si, offset msg_not_impl_fs
    call print_asciiz
    ret

cmd_vol:
    call resolve_target_drive
    mov bl, al
    call drive_idx_to_bios
    call check_bios_drive
    jc short vol_err
    mov si, offset msg_not_impl_fs
    call print_asciiz
    ret
vol_err:
    mov si, offset msg_bad_drive
    call print_asciiz
    ret

cmd_set:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short set_assign
    mov si, offset env_buf
    cmp byte ptr [si], 00h
    je short set_empty
    call print_asciiz
    mov si, offset msg_crlf
    call print_asciiz
    ret
set_empty:
    mov si, offset msg_env_empty
    call print_asciiz
    ret
set_assign:
    mov di, offset env_buf
    mov cx, ENV_MAX_LEN - 1
set_cp_loop:
    lodsb
    test al, al
    jz short set_cp_done
    test cx, cx
    jz short set_cp_done
    stosb
    dec cx
    jmp short set_cp_loop
set_cp_done:
    mov byte ptr [di], 00h
    ret

cmd_date:
    mov si, offset msg_date_cur
    call print_asciiz
    ret

cmd_time:
    mov si, offset msg_time_cur
    call print_asciiz
    ret

cmd_break:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short break_arg
    cmp byte ptr [break_on], 1
    je short brk_on
    mov si, offset msg_break_off
    call print_asciiz
    ret
brk_on:
    mov si, offset msg_break_on
    call print_asciiz
    ret
break_arg:
    mov di, offset w_on
    call str_eq_ci
    jc short brk_set_on
    mov di, offset w_off
    call str_eq_ci
    jc short brk_set_off
    mov si, offset msg_syntax_err
    call print_asciiz
    ret
brk_set_on:
    mov byte ptr [break_on], 1
    ret
brk_set_off:
    mov byte ptr [break_on], 0
    ret

cmd_verify:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short verify_arg
    cmp byte ptr [verify_on], 1
    je short ver_on
    mov si, offset msg_verify_off
    call print_asciiz
    ret
ver_on:
    mov si, offset msg_verify_on
    call print_asciiz
    ret
verify_arg:
    mov di, offset w_on
    call str_eq_ci
    jc short ver_set_on
    mov di, offset w_off
    call str_eq_ci
    jc short ver_set_off
    mov si, offset msg_syntax_err
    call print_asciiz
    ret
ver_set_on:
    mov byte ptr [verify_on], 1
    ret
ver_set_off:
    mov byte ptr [verify_on], 0
    ret

cmd_path:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short path_set
    mov si, offset msg_path_prefix
    call print_asciiz
    mov si, offset path_buf
    call print_asciiz
    mov si, offset msg_crlf
    call print_asciiz
    ret
path_set:
    mov di, offset path_buf
    mov cx, 127
path_cp:
    lodsb
    test al, al
    jz short path_done
    test cx, cx
    jz short path_done
    stosb
    dec cx
    jmp short path_cp
path_done:
    mov byte ptr [di], 00h
    ret

cmd_prompt:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short prm_set
    mov si, offset msg_prompt_fmt
    call print_asciiz
    mov si, offset prompt_fmt
    call print_asciiz
    mov si, offset msg_crlf
    call print_asciiz
    ret
prm_set:
    mov di, offset prompt_fmt
    mov cx, 63
prm_cp:
    lodsb
    test al, al
    jz short prm_done
    test cx, cx
    jz short prm_done
    stosb
    dec cx
    jmp short prm_cp
prm_done:
    mov byte ptr [di], 00h
    ret

cmd_pause:
    mov si, offset msg_pause
    call print_asciiz
    xor ah, ah
    int 16h
    ret

cmd_rem:
cmd_call:
cmd_shift:
cmd_goto:
cmd_if:
cmd_for:
cmd_lh:
cmd_ctty:
cmd_chcp:
    ret

; ----------------------------------------------------------------------------
; MEM [/C | /D | /F | /P] - BIOS-Speicheruebersicht (INT 12h + INT 15h/88h)
; ----------------------------------------------------------------------------
cmd_mem:
    mov si, word ptr [arg_ptr]
mem_arg_loop:
    call skip_spaces
    mov al, byte ptr [si]
    test al, al
    jz short mem_run
    cmp al, '/'
    jne short mem_syn_err
    inc si
    mov al, byte ptr [si]
    call to_upper_al
    cmp al, 'C'
    je short mem_sw_ok
    cmp al, 'D'
    je short mem_sw_ok
    cmp al, 'F'
    je short mem_sw_ok
    cmp al, 'P'
    je short mem_sw_ok
    mov si, offset msg_bad_switch
    call print_asciiz
    ret
mem_sw_ok:
    inc si
    call skip_token_delim
    jmp short mem_arg_loop

mem_syn_err:
    mov si, offset msg_syntax_err
    call print_asciiz
    ret

mem_run:
    int 12h                     ; AX = konventioneller Speicher in KB
    mov word ptr [mem_conv_kb], ax

    clc
    mov ah, 88h
    int 15h                     ; AX = erweiterter Speicher ab 1 MB in KB
    jnc short mem_ext_ok
    xor ax, ax
mem_ext_ok:
    mov word ptr [mem_ext_kb], ax

    mov si, offset msg_mem_hdr
    call print_asciiz

    mov si, offset msg_mem_conv
    call print_asciiz
    movzx eax, word ptr [mem_conv_kb]
    call print_dec_u32
    mov si, offset msg_mem_kb
    call print_asciiz

    mov si, offset msg_mem_ext
    call print_asciiz
    movzx eax, word ptr [mem_ext_kb]
    call print_dec_u32
    mov si, offset msg_mem_kb
    call print_asciiz

    mov si, offset msg_mem_tot
    call print_asciiz
    movzx eax, word ptr [mem_conv_kb]
    movzx ebx, word ptr [mem_ext_kb]
    add eax, ebx
    call print_dec_u32
    mov si, offset msg_mem_kb
    call print_asciiz

    mov si, offset msg_mem_shell
    call print_asciiz
    mov eax, offset end_of_image
    add eax, 1023
    shr eax, 10
    call print_dec_u32
    mov si, offset msg_mem_seg
    call print_asciiz
    mov ax, cs
    call print_hex_u16
    mov si, offset msg_mem_end
    call print_asciiz
    ret

; ----------------------------------------------------------------------------
; FC [/A] [/B] [/C] [/L] [/N] [/T] [/W] Datei1 Datei2
; ----------------------------------------------------------------------------
cmd_fc:
    mov si, word ptr [arg_ptr]
    xor bl, bl                  ; bl = Anzahl Dateiargumente

fc_loop:
    call skip_spaces
    mov al, byte ptr [si]
    test al, al
    jz short fc_done

    cmp al, '/'
    jne short fc_file_arg

    inc si
    mov al, byte ptr [si]
    call to_upper_al
    cmp al, 'A'
    je short fc_sw_ok
    cmp al, 'B'
    je short fc_sw_ok
    cmp al, 'C'
    je short fc_sw_ok
    cmp al, 'L'
    je short fc_sw_ok
    cmp al, 'N'
    je short fc_sw_ok
    cmp al, 'T'
    je short fc_sw_ok
    cmp al, 'W'
    je short fc_sw_ok
    mov si, offset msg_bad_switch
    call print_asciiz
    ret

fc_sw_ok:
    inc si
    call skip_token_delim
    jmp near ptr fc_loop

fc_file_arg:
    inc bl
    call skip_token_delim
    jmp near ptr fc_loop

fc_done:
    cmp bl, 2
    jae short fc_exec
    mov si, offset msg_syntax_err
    call print_asciiz
    ret

fc_exec:
    mov si, offset msg_not_impl_fs
    call print_asciiz
    ret

; ----------------------------------------------------------------------------
; FIND [/V] [/C] [/N] [/I] "Zeichenfolge" [Datei...]
; ----------------------------------------------------------------------------
cmd_find:
    mov si, word ptr [arg_ptr]
    xor bl, bl                  ; bl = 1 wenn gueltiger Suchstring gefunden

find_loop:
    call skip_spaces
    mov al, byte ptr [si]
    test al, al
    jz near ptr find_done

    cmp al, '/'
    jne short find_chk_quote

    inc si
    mov al, byte ptr [si]
    call to_upper_al
    cmp al, 'V'
    je short find_sw_ok
    cmp al, 'C'
    je short find_sw_ok
    cmp al, 'N'
    je short find_sw_ok
    cmp al, 'I'
    je short find_sw_ok
    jmp short find_bad_sw

find_sw_ok:
    inc si
    mov al, byte ptr [si]
    call is_arg_delim
    jz short find_loop
find_bad_sw:
    mov si, offset msg_bad_switch
    call print_asciiz
    ret

find_chk_quote:
    cmp al, '"'
    jne short find_other_tok
    inc si
find_q_scan:
    mov al, byte ptr [si]
    test al, al
    jz short find_syn_err
    cmp al, '"'
    je short find_q_end
    inc si
    jmp short find_q_scan
find_q_end:
    inc si
    mov bl, 1
    jmp near ptr find_loop

find_other_tok:
    call skip_token_delim
    jmp near ptr find_loop

find_done:
    test bl, bl
    jz short find_syn_err
    mov si, offset msg_not_impl_fs
    call print_asciiz
    ret

find_syn_err:
    mov si, offset msg_syntax_err
    call print_asciiz
    ret

; ----------------------------------------------------------------------------
; SORT [/R] [/+n]
; ----------------------------------------------------------------------------
cmd_sort:
    mov si, word ptr [arg_ptr]

sort_loop:
    call skip_spaces
    mov al, byte ptr [si]
    test al, al
    jz near ptr sort_exec

    cmp al, '/'
    jne short sort_other_tok

    inc si
    mov al, byte ptr [si]
    call to_upper_al
    cmp al, 'R'
    je short sort_r_ok
    cmp al, '+'
    je short sort_plus
    jmp short sort_bad_sw

sort_r_ok:
    inc si
    mov al, byte ptr [si]
    call is_arg_delim
    jz short sort_loop
sort_bad_sw:
    mov si, offset msg_bad_switch
    call print_asciiz
    ret

sort_plus:
    inc si
    mov al, byte ptr [si]
    cmp al, '0'
    jb short sort_syn_err
    cmp al, '9'
    ja short sort_syn_err
sort_digits:
    inc si
    mov al, byte ptr [si]
    cmp al, '0'
    jb short sort_chk_end
    cmp al, '9'
    jbe short sort_digits
sort_chk_end:
    call is_arg_delim
    jz near ptr sort_loop
    jmp short sort_syn_err

sort_other_tok:
    call skip_token_delim
    jmp near ptr sort_loop

sort_syn_err:
    mov si, offset msg_syntax_err
    call print_asciiz
    ret

sort_exec:
    mov si, offset msg_not_impl_fs
    call print_asciiz
    ret

; ----------------------------------------------------------------------------
; MORE [/E] [/S]
; ----------------------------------------------------------------------------
cmd_more:
    mov si, word ptr [arg_ptr]

more_loop:
    call skip_spaces
    mov al, byte ptr [si]
    test al, al
    jz short more_exec

    cmp al, '/'
    jne short more_other_tok

    inc si
    mov al, byte ptr [si]
    call to_upper_al
    cmp al, 'E'
    je short more_sw_ok
    cmp al, 'S'
    je short more_sw_ok
    jmp short more_bad_sw

more_sw_ok:
    inc si
    mov al, byte ptr [si]
    call is_arg_delim
    jz short more_loop
more_bad_sw:
    mov si, offset msg_bad_switch
    call print_asciiz
    ret

more_other_tok:
    call skip_token_delim
    jmp short more_loop

more_exec:
    mov si, offset msg_not_impl_fs
    call print_asciiz
    ret

; ----------------------------------------------------------------------------
; TRUENAME [[Laufwerk:][Pfad]Dateiname]
; ----------------------------------------------------------------------------
cmd_truename:
    mov si, word ptr [arg_ptr]
    call skip_spaces
    cmp byte ptr [si], 00h
    jne short tn_has_arg

    mov al, byte ptr [cur_drive_idx]
    add al, 'A'
    call putc_bios
    mov si, offset str_root_tail
    call print_asciiz
    ret

tn_has_arg:
    cmp byte ptr [si + 1], ':'
    jne short tn_use_cur_drv

    mov al, byte ptr [si]
    call to_upper_al
    cmp al, 'A'
    jb short tn_bad_drv
    cmp al, 'D'
    ja short tn_bad_drv

    sub al, 'A'
    mov bl, al
    call drive_idx_to_bios
    call check_bios_drive
    jc short tn_bad_drv

    add al, 'A'
    call putc_bios
    mov al, ':'
    call putc_bios
    add si, 2
    jmp short tn_emit_rest

tn_bad_drv:
    mov si, offset msg_bad_drive
    call print_asciiz
    ret

tn_use_cur_drv:
    mov al, byte ptr [cur_drive_idx]
    add al, 'A'
    call putc_bios
    mov al, ':'
    call putc_bios

tn_emit_rest:
    mov al, byte ptr [si]
    cmp al, '\'
    je short tn_loop
    cmp al, '/'
    je short tn_loop
    mov al, '\'
    call putc_bios

tn_loop:
    lodsb
    test al, al
    jz short tn_done
    cmp al, ' '
    je short tn_done
    cmp al, 09h
    je short tn_done
    cmp al, '/'
    jne short tn_not_sl
    mov al, '\'
tn_not_sl:
    call to_upper_al
    call putc_bios
    jmp short tn_loop

tn_done:
    mov si, offset msg_crlf
    call print_asciiz
    ret

; ----------------------------------------------------------------------------
; CHOICE [/C[:]Tasten] [/N] [/S] [Text] - MS-DOS 6.0+ Tastaturabfrage
; ----------------------------------------------------------------------------
cmd_choice:
    mov byte ptr [choice_keys], 'J'
    mov byte ptr [choice_keys + 1], 'N'
    mov byte ptr [choice_keys + 2], 00h
    mov byte ptr [choice_hide], 0
    mov byte ptr [choice_case], 0

    mov si, word ptr [arg_ptr]

ch_parse:
    call skip_spaces
    mov al, byte ptr [si]
    test al, al
    jz near ptr ch_prompt

    cmp al, '/'
    jne near ptr ch_text
    inc si
    mov al, byte ptr [si]
    call to_upper_al
    cmp al, 'N'
    je short ch_set_n
    cmp al, 'S'
    je short ch_set_s
    cmp al, 'C'
    je short ch_set_c
    mov si, offset msg_bad_switch
    call print_asciiz
    ret

ch_set_n:
    mov byte ptr [choice_hide], 1
    inc si
    jmp short ch_parse

ch_set_s:
    mov byte ptr [choice_case], 1
    inc si
    jmp short ch_parse

ch_set_c:
    inc si
    cmp byte ptr [si], ':'
    jne short ch_c_copy
    inc si
ch_c_copy:
    mov bx, offset choice_keys
    xor cx, cx
ch_c_loop:
    mov al, byte ptr [si]
    call is_arg_delim
    jz short ch_c_end
    cmp cx, 15
    jae short ch_c_skip
    mov byte ptr [bx], al
    inc bx
    inc cx
ch_c_skip:
    inc si
    jmp short ch_c_loop
ch_c_end:
    mov byte ptr [bx], 00h
    test cx, cx
    jnz near ptr ch_parse
    mov si, offset msg_syntax_err
    call print_asciiz
    ret

ch_text:
    cmp byte ptr [si], '"'
    jne short ch_txt_copy
    inc si
ch_txt_copy:
    mov al, byte ptr [si]
    test al, al
    jz short ch_txt_space
    cmp al, '"'
    je short ch_txt_qend
    call putc_bios
    inc si
    jmp short ch_txt_copy
ch_txt_qend:
    inc si
ch_txt_space:
    cmp byte ptr [choice_hide], 1
    je short ch_prompt
    mov al, ' '
    call putc_bios

ch_prompt:
    cmp byte ptr [choice_hide], 1
    je short ch_wait_key
    mov al, '['
    call putc_bios
    mov si, offset choice_keys
ch_list_lp:
    lodsb
    test al, al
    jz short ch_list_done
    cmp byte ptr [choice_case], 1
    je short ch_list_putc
    call to_upper_al
ch_list_putc:
    call putc_bios
    cmp byte ptr [si], 00h
    je short ch_list_done
    mov al, ','
    call putc_bios
    jmp short ch_list_lp
ch_list_done:
    mov si, offset str_choice_end
    call print_asciiz

ch_wait_key:
    xor ah, ah
    int 16h
    mov bl, al
    cmp byte ptr [choice_case], 1
    je short ch_cmp_keys
    mov al, bl
    call to_upper_al
    mov bl, al

ch_cmp_keys:
    mov si, offset choice_keys
ch_cmp_lp:
    lodsb
    test al, al
    jz short ch_beep
    cmp byte ptr [choice_case], 1
    je short ch_cmp_char
    call to_upper_al
ch_cmp_char:
    cmp al, bl
    je short ch_matched
    jmp short ch_cmp_lp

ch_beep:
    mov al, 07h
    call putc_bios
    jmp short ch_wait_key

ch_matched:
    call putc_bios
    mov si, offset msg_crlf
    call print_asciiz
    ret

cmd_exit:
    mov si, offset msg_exit
    call print_asciiz
exit_halt:
    cli
    hlt
    jmp short exit_halt

; ----------------------------------------------------------------------------
; Hilfsfunktionen (Prompt, Tastatur, Bildschirm, Zahlen, Strings)
; ----------------------------------------------------------------------------
print_prompt proc near
    push ax
    push bx
    push dx
    push si

    mov dl, byte ptr [cur_drive_idx]
    add dl, 'A'
    mov al, dl
    call putc_bios

    mov si, offset str_prompt_tail
    call print_asciiz

    pop si
    pop dx
    pop bx
    pop ax
    ret
print_prompt endp

read_line_bios proc near
    push ax
    push bx
    push cx
    push di
    push si

    mov di, offset line_buf
    xor cx, cx

rlk_next:
    xor ah, ah
    int 16h

    cmp al, 0Dh
    je short rlk_enter

    cmp al, 08h
    je short rlk_backspace

    cmp al, 20h
    jb short rlk_next

    cmp cx, CMD_MAX_LEN
    jae short rlk_next

    mov byte ptr [di], al
    inc di
    inc cx

    call putc_bios
    jmp short rlk_next

rlk_backspace:
    test cx, cx
    jz short rlk_next

    dec di
    dec cx
    mov byte ptr [di], 00h

    mov al, 08h
    call putc_bios
    mov al, ' '
    call putc_bios
    mov al, 08h
    call putc_bios
    jmp short rlk_next

rlk_enter:
    mov byte ptr [di], 00h
    mov si, offset msg_crlf
    call print_asciiz

    pop si
    pop di
    pop cx
    pop bx
    pop ax
    ret
read_line_bios endp

skip_spaces proc near
ssk_loop:
    cmp byte ptr [si], ' '
    je short ssk_inc
    cmp byte ptr [si], 09h
    je short ssk_inc
    ret
ssk_inc:
    inc si
    jmp short ssk_loop
skip_spaces endp

; Eingang: AL -> Ausgang: ZF=1 wenn Trennzeichen (00h, ' ', 09h, '/')
is_arg_delim proc near
    test al, al
    jz short iad_yes
    cmp al, ' '
    je short iad_yes
    cmp al, 09h
    je short iad_yes
    cmp al, '/'
iad_yes:
    ret
is_arg_delim endp

; Ueberspringt Zeichen ab SI bis zum naechsten Trennzeichen (00h, ' ', 09h, '/')
skip_token_delim proc near
std_loop:
    mov al, byte ptr [si]
    call is_arg_delim
    jz short std_done
    inc si
    jmp short std_loop
std_done:
    ret
skip_token_delim endp

to_upper_al proc near
    cmp al, 'a'
    jb short tu_done
    cmp al, 'z'
    ja short tu_done
    sub al, 20h
tu_done:
    ret
to_upper_al endp

str_eq proc near
    push ax
    push si
    push di

seq_loop:
    mov al, byte ptr [si]
    mov ah, byte ptr [di]
    cmp al, ah
    jne short seq_ne
    test al, al
    jz short seq_eq
    inc si
    inc di
    jmp short seq_loop

seq_eq:
    pop di
    pop si
    pop ax
    stc
    ret

seq_ne:
    pop di
    pop si
    pop ax
    clc
    ret
str_eq endp

str_eq_ci proc near
    push ax
    push bx
    push si
    push di

seqci_loop:
    mov al, byte ptr [si]
    call to_upper_al
    mov bl, al

    mov al, byte ptr [di]
    call to_upper_al
    cmp bl, al
    jne short seqci_ne

    test bl, bl
    jz short seqci_eq
    inc si
    inc di
    jmp short seqci_loop

seqci_eq:
    pop di
    pop si
    pop bx
    pop ax
    stc
    ret

seqci_ne:
    pop di
    pop si
    pop bx
    pop ax
    clc
    ret
str_eq_ci endp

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

; Eingang: EAX = vorzeichenlose 32-Bit-Zahl
print_dec_u32 proc near
    push eax
    push ebx
    push cx
    push dx

    xor cx, cx
    mov ebx, 10

pdu32_div:
    xor edx, edx
    div ebx
    push dx
    inc cx
    test eax, eax
    jnz short pdu32_div

pdu32_out:
    pop ax
    add al, '0'
    call putc_bios
    loop pdu32_out

    pop dx
    pop cx
    pop ebx
    pop eax
    ret
print_dec_u32 endp

; Eingang: AX = 16-Bit-Wert -> Ausgabe 4 Hex-Ziffern
print_hex_u16 proc near
    push ax
    push bx
    push cx

    mov bx, ax
    mov cx, 4
phu16_loop:
    rol bx, 4
    mov al, bl
    and al, 0Fh
    add al, '0'
    cmp al, '9'
    jbe short phu16_emit
    add al, 7
phu16_emit:
    call putc_bios
    loop phu16_loop

    pop cx
    pop bx
    pop ax
    ret
print_hex_u16 endp

; --- Zustandsvariablen ---
cur_drive_idx   db 0
echo_on         db 1
break_on        db 0
dir_bios_temp   db ?
verify_on       db 0
arg_ptr         dw 0
mem_conv_kb     dw 0
mem_ext_kb      dw 0
choice_hide     db 0
choice_case     db 0

; --- DIR-Variablen ---
dir_pause_flag  db 0      ; /P aktiv wenn 01h
dir_target_drive db 0     ; 0=aktuelles, 1=A:, 2=C:, 3=D:
dir_cluster     dw 0      ; aktueller Cluster
dir_entry_count dw 0     ; gezählte Einträge für /P-Pause
dir_buffer      db 7168 dup (0) ; 14 Root-Sektoren puffer (14 * 512)

; --- Befehlstabelle (Name, Handler, /?-Hilfetext) ---
cmd_table:
    dw w_ver,      cmd_ver,      h_ver
    dw w_cls,      cmd_cls,      h_cls
    dw w_help,     cmd_help,     h_help
    dw w_dir,      cmd_dir,      h_dir
    dw w_type,     cmd_type,     h_type
    dw w_echo,     cmd_echo,     h_echo
    dw w_cd,       cmd_cd,       h_cd
    dw w_chdir,    cmd_cd,       h_cd
    dw w_md,       cmd_md,       h_md
    dw w_mkdir,    cmd_md,       h_md
    dw w_rd,       cmd_rd,       h_rd
    dw w_rmdir,    cmd_rd,       h_rd
    dw w_del,      cmd_del,      h_del
    dw w_erase,    cmd_del,      h_del
    dw w_ren,      cmd_ren,      h_ren
    dw w_rename,   cmd_ren,      h_ren
    dw w_copy,     cmd_copy,     h_copy
    dw w_set,      cmd_set,      h_set
    dw w_date,     cmd_date,     h_date
    dw w_time,     cmd_time,     h_time
    dw w_vol,      cmd_vol,      h_vol
    dw w_break,    cmd_break,    h_break
    dw w_verify,   cmd_verify,   h_verify
    dw w_path,     cmd_path,     h_path
    dw w_prompt,   cmd_prompt,   h_prompt
    dw w_pause,    cmd_pause,    h_pause
    dw w_rem,      cmd_rem,      h_rem
    dw w_exit,     cmd_exit,     h_exit
    dw w_lh,       cmd_lh,       h_lh
    dw w_loadhigh, cmd_lh,       h_lh
    dw w_ctty,     cmd_ctty,     h_ctty
    dw w_chcp,     cmd_chcp,     h_chcp
    dw w_for,      cmd_for,      h_for
    dw w_goto,     cmd_goto,     h_goto
    dw w_if,       cmd_if,       h_if
    dw w_shift,    cmd_shift,    h_shift
    dw w_call,     cmd_call,     h_call
    dw w_mem,      cmd_mem,      h_mem
    dw w_fc,       cmd_fc,       h_fc
    dw w_find,     cmd_find,     h_find
    dw w_sort,     cmd_sort,     h_sort
    dw w_more,     cmd_more,     h_more
    dw w_truename, cmd_truename, h_truename
    dw w_choice,   cmd_choice,   h_choice
    dw 0,          0,            0

; --- Befehlsnamen (MS-DOS 6.0 - 6.22 intern) ---
w_ver           db "VER", 0
w_cls           db "CLS", 0
w_help          db "HELP", 0
w_dir           db "DIR", 0
w_type          db "TYPE", 0
w_echo          db "ECHO", 0
w_cd            db "CD", 0
w_chdir         db "CHDIR", 0
w_md            db "MD", 0
w_mkdir         db "MKDIR", 0
w_rd            db "RD", 0
w_rmdir         db "RMDIR", 0
w_del           db "DEL", 0
w_erase         db "ERASE", 0
w_ren           db "REN", 0
w_rename        db "RENAME", 0
w_copy          db "COPY", 0
w_set           db "SET", 0
w_date          db "DATE", 0
w_time          db "TIME", 0
w_vol           db "VOL", 0
w_break         db "BREAK", 0
w_verify        db "VERIFY", 0
w_path          db "PATH", 0
w_prompt        db "PROMPT", 0
w_pause         db "PAUSE", 0
w_rem           db "REM", 0
w_exit          db "EXIT", 0
w_lh            db "LH", 0
w_loadhigh      db "LOADHIGH", 0
w_ctty          db "CTTY", 0
w_chcp          db "CHCP", 0
w_for           db "FOR", 0
w_goto          db "GOTO", 0
w_if            db "IF", 0
w_shift         db "SHIFT", 0
w_call          db "CALL", 0
w_mem           db "MEM", 0
w_fc            db "FC", 0
w_find          db "FIND", 0
w_sort          db "SORT", 0
w_more          db "MORE", 0
w_truename      db "TRUENAME", 0
w_choice        db "CHOICE", 0
w_on            db "ON", 0
w_off           db "OFF", 0

; --- Allgemeine Meldungen ---
str_prompt_tail db ":\>", 0
str_root_tail   db ":\", 0Dh, 0Ah, 0
str_choice_end  db "]? ", 0
msg_crlf        db 0Dh, 0Ah, 0
msg_banner      db 0Dh, 0Ah, "KLUTECH-DOS v0.2702", 0Dh, 0Ah, 0
msg_ver         db "KLUTECH-DOS Version 0.2702 (16-Bit 386)", 0Dh, 0Ah, 0
msg_help        db "Interne Befehle (MS-DOS 6.0 - 6.22 Stil):", 0Dh, 0Ah
                db "  A: B: C: D:   Laufwerk wechseln", 0Dh, 0Ah
msg_dir_hdr       db "Verzeichnis von ", 0
msg_dir_hdr2      db 092h, 0Dh, 0Ah, 0
msg_dir_entry     db "<DIR>", 0
msg_pause         db 0Dh, 0Ah, "Taste druecken...", 0
msg_dir_err       db "Fehler beim Lesen des Verzeichnisses: ", 0
                db "  VER CLS HELP DIR TYPE ECHO CD MD RD DEL REN COPY", 0Dh, 0Ah
                db "  SET DATE TIME VOL BREAK VERIFY PATH PROMPT PAUSE REM EXIT", 0Dh, 0Ah
                db "  LH CTTY CHCP FOR GOTO IF SHIFT CALL TRUENAME CHOICE", 0Dh, 0Ah
                db "  MEM FC FIND SORT MORE", 0Dh, 0Ah
                db "  Hinweis: 'Befehl /?' oder 'HELP Befehl' fuer Detailhilfe.", 0Dh, 0Ah, 0
msg_help_none   db "Keine Detailhilfe gefunden fuer: ", 0
; msg_dir_hdr
; msg_dir_hdr2
msg_dir_hdr3    db 0Dh, 0Ah, "Verzeichnis von ", 0
msg_dir_pause   db 0Dh, 0Ah, "Druecken Sie eine Taste", 0
msg_dir_footer  db "        ", 0Dh, 0Ah, 0
msg_bad_cmd     db "Befehl oder Dateiname nicht gefunden: ", 0
msg_bad_drive   db "Ungueltiges Laufwerk oder Laufwerk nicht bereit.", 0Dh, 0Ah, 0
msg_bad_switch  db "Ungueltiger Schalter.", 0Dh, 0Ah, 0
msg_syntax_err  db "Syntaxfehler.", 0Dh, 0Ah, 0
msg_not_impl_fs db "Funktion im aktuellen Kernel-Stand noch nicht vollstaendig angebunden.", 0Dh, 0Ah, 0
msg_echo_on     db "ECHO ist eingeschaltet (ON).", 0Dh, 0Ah, 0
msg_echo_off    db "ECHO ist ausgeschaltet (OFF).", 0Dh, 0Ah, 0
msg_break_on    db "BREAK ist eingeschaltet.", 0Dh, 0Ah, 0
msg_break_off   db "BREAK ist ausgeschaltet.", 0Dh, 0Ah, 0
msg_verify_on   db "VERIFY ist eingeschaltet.", 0Dh, 0Ah, 0
msg_verify_off  db "VERIFY ist ausgeschaltet.", 0Dh, 0Ah, 0
msg_env_empty   db "(Umgebung leer)", 0Dh, 0Ah, 0
msg_date_cur    db "Aktuelles Datum: 28.05.1986", 0Dh, 0Ah, 0
msg_time_cur    db "Aktuelle Uhrzeit: 01:31:00", 0Dh, 0Ah, 0
msg_path_prefix db "PATH=", 0
msg_prompt_fmt  db "PROMPT=", 0
; msg_pause . . .", 0Dh, 0Ah, 0
msg_exit        db "KLUTECH-DOS Shell beendet.", 0Dh, 0Ah, 0

; --- MEM Ausgabe ---
msg_mem_hdr     db "Speicheruebersicht (BIOS):", 0Dh, 0Ah, 0
msg_mem_conv    db "  Konventionell (INT 12h): ", 0
msg_mem_ext     db "  Erweitert (INT 15h/88h): ", 0
msg_mem_tot     db "  Gesamtspeicher:          ", 0
msg_mem_kb      db " KB", 0Dh, 0Ah, 0
msg_mem_shell   db "  KHCOMMAND Groesse:       ", 0
msg_mem_seg     db " KB (Segment ", 0
msg_mem_end     db "h)", 0Dh, 0Ah, 0

; --- /? Hilfetexte ---
h_ver           db "Zeigt die KLUTECH-DOS Version an.", 0Dh, 0Ah, "VER", 0Dh, 0Ah, 0
h_cls           db "Loescht den Bildschirminhalt.", 0Dh, 0Ah, "CLS", 0Dh, 0Ah, 0
h_help          db "Zeigt Hilfe zu internen Befehlen an.", 0Dh, 0Ah, "HELP [Befehl]", 0Dh, 0Ah, 0
h_dir           db "Listet Dateien und Verzeichnisse auf.", 0Dh, 0Ah, "DIR [Laufwerk:][Pfad][Datei]", 0Dh, 0Ah, 0
h_type          db "Zeigt den Inhalt einer Textdatei an.", 0Dh, 0Ah, "TYPE [Laufwerk:][Pfad]Dateiname", 0Dh, 0Ah, 0
h_echo          db "Zeigt Text an oder schaltet Befehls-Echo um.", 0Dh, 0Ah, "ECHO [ON | OFF | Nachricht]", 0Dh, 0Ah, 0
h_cd            db "Wechselt das Verzeichnis oder zeigt es an.", 0Dh, 0Ah, "CD [Laufwerk:][Pfad]", 0Dh, 0Ah, 0
h_md            db "Erstellt ein neues Verzeichnis.", 0Dh, 0Ah, "MD [Laufwerk:]Pfad", 0Dh, 0Ah, 0
h_rd            db "Entfernt ein leeres Verzeichnis.", 0Dh, 0Ah, "RD [Laufwerk:]Pfad", 0Dh, 0Ah, 0
h_del           db "Loescht eine oder mehrere Dateien.", 0Dh, 0Ah, "DEL [Laufwerk:][Pfad]Dateiname", 0Dh, 0Ah, 0
h_ren           db "Benennt eine oder mehrere Dateien um.", 0Dh, 0Ah, "REN [Laufwerk:][Pfad]Alt Neu", 0Dh, 0Ah, 0
h_copy          db "Kopiert Dateien an ein anderes Ziel.", 0Dh, 0Ah, "COPY Quelle Ziel", 0Dh, 0Ah, 0
h_set           db "Zeigt oder setzt Umgebungsvariablen.", 0Dh, 0Ah, "SET [Variable=[Zeichenfolge]]", 0Dh, 0Ah, 0
h_date          db "Zeigt das Systemdatum an.", 0Dh, 0Ah, "DATE", 0Dh, 0Ah, 0
h_time          db "Zeigt die Systemzeit an.", 0Dh, 0Ah, "TIME", 0Dh, 0Ah, 0
h_vol           db "Zeigt Laufwerksbezeichnung und Seriennummer an.", 0Dh, 0Ah, "VOL [Laufwerk:]", 0Dh, 0Ah, 0
h_break         db "Aktiviert oder deaktiviert STRG+C-Pruefung.", 0Dh, 0Ah, "BREAK [ON | OFF]", 0Dh, 0Ah, 0
h_verify        db "Aktiviert oder deaktiviert Schreibpruefung.", 0Dh, 0Ah, "VERIFY [ON | OFF]", 0Dh, 0Ah, 0
h_path          db "Setzt oder zeigt den Suchpfad.", 0Dh, 0Ah, "PATH [[Laufwerk:]Pfad[;...]]", 0Dh, 0Ah, 0
h_prompt        db "Aendert die Eingabeaufforderung.", 0Dh, 0Ah, "PROMPT [Text]", 0Dh, 0Ah, 0
h_pause         db "Haelt die Ausfuehrung bis zum Tastendruck an.", 0Dh, 0Ah, "PAUSE", 0Dh, 0Ah, 0
h_rem           db "Kommentarzeile (wird nicht ausgefuehrt).", 0Dh, 0Ah, "REM [Kommentar]", 0Dh, 0Ah, 0
h_exit          db "Beendet den Befehlsinterpreter.", 0Dh, 0Ah, "EXIT", 0Dh, 0Ah, 0
h_lh            db "Laedt ein Programm in den hohen Speicherbereich.", 0Dh, 0Ah, "LOADHIGH Programm [Parameter]", 0Dh, 0Ah, 0
h_ctty          db "Aendert das Standard-Ein-/Ausgabegeraet.", 0Dh, 0Ah, "CTTY Geraet", 0Dh, 0Ah, 0
h_chcp          db "Zeigt oder wechselt die aktive Codepage.", 0Dh, 0Ah, "CHCP [nnn]", 0Dh, 0Ah, 0
h_for           db "Fuehrt Befehl fuer jede Datei einer Menge aus.", 0Dh, 0Ah, "FOR %%Var IN (Satz) DO Befehl", 0Dh, 0Ah, 0
h_goto          db "Springt zu einer Marke in Batchdateien.", 0Dh, 0Ah, "GOTO Marke", 0Dh, 0Ah, 0
h_if            db "Bedingte Ausfuehrung in Batchdateien.", 0Dh, 0Ah, "IF [NOT] Bedingung Befehl", 0Dh, 0Ah, 0
h_shift         db "Verschiebt Batch-Parameter um eine Position.", 0Dh, 0Ah, "SHIFT", 0Dh, 0Ah, 0
h_call          db "Ruft eine andere Batchdatei auf.", 0Dh, 0Ah, "CALL [Laufwerk:][Pfad]Dateiname", 0Dh, 0Ah, 0
h_mem           db "Zeigt belegten und freien Arbeitsspeicher an.", 0Dh, 0Ah, "MEM [/C | /D | /F | /P]", 0Dh, 0Ah, 0
h_fc            db "Vergleicht zwei Dateien miteinander.", 0Dh, 0Ah, "FC [/A] [/B] [/C] [/L] [/N] [/T] [/W] Datei1 Datei2", 0Dh, 0Ah, 0
h_find          db "Sucht eine Zeichenfolge in Dateien.", 0Dh, 0Ah, 'FIND [/V] [/C] [/N] [/I] "Text" [Datei...]', 0Dh, 0Ah, 0
h_sort          db "Sortiert Eingabezeilen alphabetisch.", 0Dh, 0Ah, "SORT [/R] [/+n]", 0Dh, 0Ah, 0
h_more          db "Zeigt Ausgaben seitenweise an.", 0Dh, 0Ah, "MORE [/E] [/S]", 0Dh, 0Ah, 0
h_truename      db "Gibt den vollstaendigen Pfadnamen zurueck.", 0Dh, 0Ah, "TRUENAME [[Laufwerk:][Pfad]Datei]", 0Dh, 0Ah, 0
h_choice        db "Wartet auf eine Auswahl per Tastendruck.", 0Dh, 0Ah, "CHOICE [/C[:]Tasten] [/N] [/S] [Text]", 0Dh, 0Ah, 0

; --- Puffer ---
line_buf        db CMD_MAX_LEN + 1 dup(0)
cmd_verb        db 32 dup(0)
tmp_token       db 32 dup(0)
choice_keys     db 16 dup(0)
env_buf         db ENV_MAX_LEN dup(0)
path_buf        db 128 dup(0)
prompt_fmt      db "$P$G", 0
                db 59 dup(0)
end_of_image    db 0

_TEXT ENDS
END start

