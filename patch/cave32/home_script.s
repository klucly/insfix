# Main-menu server list. news_home.html loads insurgency/html/menu_servers.js.
# One array entry is [ip, port, players, max, ping, mods, name, map, mode, fav].
# mods and fav are 1 or 0. A server with no players is left out unless it
# is a Steam favorite. The page sorts favorites first. Preserves ebx, esi,
# edi, ebp.
js_open:
    push esi
    push edi
    push ebp
    lea esi, [ebx + s_js - vars]
    call build_path
    test eax, eax
    jz jo_fail
    call write_open
    jmp jo_out
jo_fail:
    xor eax, eax
jo_out:
    pop ebp
    pop edi
    pop esi
    ret

# esi = C string, ebp = handle. Preserves ebx, esi, edi, ebp.
js_puts:
    push esi
    push edi
    xor ecx, ecx
jp_len:
    cmp byte ptr [esi + ecx], 0
    je jp_go
    inc ecx
    cmp ecx, 600
    jb jp_len
jp_go:
    test ecx, ecx
    jz jp_out
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push ecx
    push esi
    push ebp
    call_iat IAT_WRITE
jp_out:
    pop edi
    pop esi
    ret

# eax = unsigned value. Appends decimal digits at edi. Preserves ecx.
js_utoa:
    push ebx
    push ecx
    push edx
    push esi
    sub esp, 16
    lea ebx, [esp + 15]
    mov byte ptr [ebx], 0
    mov ecx, 10
ju_div:
    xor edx, edx
    div ecx
    add dl, 0x30
    dec ebx
    mov [ebx], dl
    test eax, eax
    jnz ju_div
ju_copy:
    mov al, [ebx]
    test al, al
    jz ju_done
    mov [edi], al
    inc edi
    inc ebx
    jmp ju_copy
ju_done:
    add esp, 16
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret

# esi = source. Appends a JS string body at edi. eax = 0 when the line
# would pass the end of linebuf. Skips bytes below 0x20. Preserves esi.
js_esc:
    push esi
je_loop:
    lea edx, [ebx + linebuf + 560 - vars]
    cmp edi, edx
    jae je_clip
    mov al, [esi]
    test al, al
    jz je_ok
    inc esi
    cmp al, 0x20
    jb je_loop
    cmp al, 0x22
    je je_quote
    cmp al, 0x5c
    je je_quote
    mov [edi], al
    inc edi
    jmp je_loop
je_quote:
    mov byte ptr [edi], 0x5c
    inc edi
    mov [edi], al
    inc edi
    jmp je_loop
je_ok:
    mov eax, 1
    pop esi
    ret
je_clip:
    xor eax, eax
    pop esi
    ret

# edi = memory row, ebp = handle. Writes one line, or nothing.
# Preserves ebx, esi, edi, ebp.
js_row:
    push esi
    push edi
    push ebp
    cmp dword ptr [edi + O_IP], 0
    je jr_out
    cmp word ptr [edi + O_CPORT], 0
    je jr_out
    cmp dword ptr [edi + O_PLAYERS], 0
    jg jr_emit
    mov esi, edi
    call row_fav
    test eax, eax
    jz jr_out
    mov edi, esi
jr_emit:
    mov esi, edi
    lea edi, [ebx + linebuf - vars]
    mov byte ptr [edi], 0x5b
    inc edi
    mov byte ptr [edi], 0x22
    inc edi
    mov ecx, [esi + O_IP]
    mov eax, ecx
    shr eax, 24
    call js_utoa
    mov byte ptr [edi], 0x2e
    inc edi
    mov eax, ecx
    shr eax, 16
    and eax, 0xff
    call js_utoa
    mov byte ptr [edi], 0x2e
    inc edi
    mov eax, ecx
    shr eax, 8
    and eax, 0xff
    call js_utoa
    mov byte ptr [edi], 0x2e
    inc edi
    mov eax, ecx
    and eax, 0xff
    call js_utoa
    mov byte ptr [edi], 0x22
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    movzx eax, word ptr [esi + O_CPORT]
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    mov eax, [esi + O_PLAYERS]
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    mov eax, [esi + O_MAXP]
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    mov eax, [esi + O_PING]
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    movzx eax, byte ptr [esi + O_MOD]
    and eax, 1
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    mov byte ptr [edi], 0x22
    inc edi
    push esi
    add esi, O_NAME
    call js_esc
    pop esi
    test eax, eax
    jz jr_out
    mov byte ptr [edi], 0x22
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    mov byte ptr [edi], 0x22
    inc edi
    push esi
    add esi, O_MAP
    call js_esc
    pop esi
    test eax, eax
    jz jr_out
    mov byte ptr [edi], 0x22
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    mov byte ptr [edi], 0x22
    inc edi
    push esi
    add esi, O_MODE
    call js_esc
    pop esi
    test eax, eax
    jz jr_out
    mov byte ptr [edi], 0x22
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    call row_fav
    call js_utoa
    mov byte ptr [edi], 0x5d
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    mov byte ptr [edi], 10
    inc edi
    mov byte ptr [edi], 0
    lea esi, [ebx + linebuf - vars]
    call js_puts
jr_out:
    pop ebp
    pop edi
    pop esi
    ret

# ebx = vars. Rewrites menu_servers.js from the live table.
js_from_table:
    push esi
    push edi
    push ebp
    call js_open
    test eax, eax
    jz jft_out
    mov byte ptr [ebx + js_menu - vars], 0
    mov ebp, eax
    mov [ebx + js_out - vars], eax
    call fav_load
    mov al, 1
    call js_banner
    xor esi, esi
jft_loop:
    cmp esi, [ebx + count - vars]
    jge jft_tail
    push esi
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ebp, [ebx + js_out - vars]
    call js_row
    pop esi
    inc esi
    jmp jft_loop
jft_tail:
    mov ebp, [ebx + js_out - vars]
    call fav_emit_missing
    lea_va esi, s_js_tail
    call js_puts
    push dword ptr [ebx + js_out - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_out - vars], 0
jft_out:
    pop ebp
    pop edi
    pop esi
    ret

# esi = one SBX2 disk record. Fills rowtmp. Preserves esi, edi, ebp.
disk_to_row:
    push esi
    push edi
    push ebp
    mov ebp, esi
    lea edi, [ebx + rowtmp - vars]
    xor eax, eax
dtr_z:
    mov byte ptr [edi + eax], 0
    inc eax
    cmp eax, ESIZE
    jb dtr_z
    mov eax, [ebp]
    mov [edi + O_IP], eax
    mov ax, [ebp + 4]
    mov [edi + O_CPORT], ax
    mov eax, [ebp + 8]
    mov [edi + O_PING], eax
    mov eax, [ebp + 12]
    mov [edi + O_PLAYERS], eax
    mov eax, [ebp + 16]
    mov [edi + O_MAXP], eax
    mov al, [ebp + 26]
    mov [edi + O_MOD], al
    lea esi, [ebp + 28]
    lea edi, [ebx + rowtmp + O_NAME - vars]
    mov ecx, 64
    call copy_cap
    lea esi, [ebp + 92]
    lea edi, [ebx + rowtmp + O_MAP - vars]
    mov ecx, 32
    call copy_cap
    lea esi, [ebp + 192]
    lea edi, [ebx + rowtmp + O_MODE - vars]
    mov ecx, 32
    call copy_cap
    pop ebp
    pop edi
    pop esi
    ret

# ebx = vars. Reads the cache file and writes menu_servers.js.
# Does not touch the browser table. eax = 1 when the file was written.
js_from_file:
    push esi
    push edi
    push ebp
    lea esi, [ebx + s_txt - vars]
    call build_path
    test eax, eax
    jz jff_fail
    push 0
    push 0x80
    push 3
    push 0
    push 3
    push 0x80000000
    lea eax, [ebx + pathbuf - vars]
    push eax
    call_iat IAT_CREATE
    cmp eax, -1
    je jff_fail
    mov [ebx + js_in - vars], eax
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push 8
    lea eax, [ebx + scratch - vars]
    push eax
    push dword ptr [ebx + js_in - vars]
    call_iat IAT_READ
    test eax, eax
    jz jff_close
    cmp dword ptr [ebx + nread - vars], 8
    jne jff_close
    cmp dword ptr [ebx + scratch - vars], 0x32584253
    jne jff_close
    mov eax, [ebx + scratch + 4 - vars]
    cmp eax, MAXN
    ja jff_close
    mov [ebx + js_n - vars], eax
    call js_open
    test eax, eax
    jz jff_close
    mov [ebx + js_out - vars], eax
    mov ebp, eax
    call fav_load
    mov al, 1
    call js_banner
    mov dword ptr [ebx + js_i - vars], 0
jff_rec:
    mov eax, [ebx + js_i - vars]
    cmp eax, [ebx + js_n - vars]
    jge jff_tail
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push 224
    lea eax, [ebx + scratch - vars]
    push eax
    push dword ptr [ebx + js_in - vars]
    call_iat IAT_READ
    test eax, eax
    jz jff_tail
    cmp dword ptr [ebx + nread - vars], 224
    jne jff_tail
    lea esi, [ebx + scratch - vars]
    call disk_to_row
    lea edi, [ebx + rowtmp - vars]
    mov ebp, [ebx + js_out - vars]
    call js_row
    inc dword ptr [ebx + js_i - vars]
    jmp jff_rec
jff_tail:
    mov ebp, [ebx + js_out - vars]
    test ebp, ebp
    jz jff_close
    call fav_emit_missing
    lea_va esi, s_js_tail
    call js_puts
    push dword ptr [ebx + js_out - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_out - vars], 0
    push dword ptr [ebx + js_in - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_in - vars], 0
    mov eax, 1
    jmp jff_out
jff_close:
    push dword ptr [ebx + js_in - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_in - vars], 0
jff_fail:
    xor eax, eax
jff_out:
    pop ebp
    pop edi
    pop esi
    ret
