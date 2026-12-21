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

# edi = row, ebp = file. Rust filters and formats a single complete line.
js_row:
    push esi
    lea esi, [ebx + linebuf - vars]
    push esi
    push dword ptr [ebx + fcount - vars]
    lea eax, [ebx + ftab - vars]
    push eax
    push edi
    call menu_line
    add esp, 16
    test eax, eax
    jz 1f
    call js_puts
1:  pop esi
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
    push 224
    push esi
    lea eax, [ebx + rowtmp - vars]
    push eax
    call browser_decode
    add esp, 12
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
