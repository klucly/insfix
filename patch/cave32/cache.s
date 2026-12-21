# --- cache file -----------------------------------------------------------
# Build pathbuf from the exe directory plus the wchar suffix in esi.
# eax = 1 on success. ebx = vars. Preserves ebx.
build_path:
    push ecx
    push edx
    push edi
    push 300
    lea eax, [ebx + pathbuf - vars]
    push eax
    push 0
    call_iat IAT_MODNAME
    test eax, eax
    jz bp_fail
    cmp eax, 290
    jae bp_fail
    lea edi, [ebx + pathbuf - vars]
    xor ecx, ecx
    xor edx, edx
bp_scan:
    cmp ecx, eax
    jae bp_cut
    cmp word ptr [edi + ecx * 2], 0x5c
    jne bp_sl
    mov edx, ecx
bp_sl:
    cmp word ptr [edi + ecx * 2], 0x2f
    jne bp_nx
    mov edx, ecx
bp_nx:
    inc ecx
    jmp bp_scan
bp_cut:
    inc edx
    lea edi, [edi + edx * 2]
    mov ecx, 80
bp_app:
    mov ax, [esi]
    mov [edi], ax
    test ax, ax
    jz bp_ok
    add esi, 2
    add edi, 2
    dec ecx
    jnz bp_app
    mov word ptr [edi], 0
bp_ok:
    mov eax, 1
    jmp bp_out
bp_fail:
    xor eax, eax
bp_out:
    pop edi
    pop edx
    pop ecx
    ret

# ebx = vars. Load once. A bad file leaves the table empty.
load_cache:
    cmp byte ptr [ebx + loaded - vars], 0
    jne lc_ret
    mov byte ptr [ebx + loaded - vars], 1
    cmp dword ptr [ebx + count - vars], 0
    jne lc_ret
    push esi
    push edi
    push ebp
    lea esi, [ebx + s_txt - vars]
    call build_path
    test eax, eax
    jz lc_end
    push 0
    push 0x80
    push 3
    push 0
    push 1
    push 0x80000000
    lea eax, [ebx + pathbuf - vars]
    push eax
    call_iat IAT_CREATE
    cmp eax, -1
    je lc_end
    mov ebp, eax
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push 8
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_READ
    test eax, eax
    jz lc_bad
    cmp dword ptr [ebx + nread - vars], 8
    jne lc_bad
    cmp dword ptr [ebx + scratch - vars], 0x31584253
    je lc_v1
    cmp dword ptr [ebx + scratch - vars], 0x32584253
    jne lc_bad
    mov byte ptr [ebx + in_list - vars], 1
    jmp lc_count
lc_v1:
    mov byte ptr [ebx + in_list - vars], 0
lc_count:
    mov edx, [ebx + scratch + 4 - vars]
    cmp edx, 1
    jb lc_bad
    cmp edx, MAXN
    ja lc_bad
    mov [ebx + count - vars], edx
    xor esi, esi
lc_rec:
    cmp esi, [ebx + count - vars]
    jge lc_tail
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    mov eax, 192
    cmp byte ptr [ebx + in_list - vars], 0
    je lc_wide
    mov eax, 224
lc_wide:
    push eax
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_READ
    test eax, eax
    jz lc_bad
    mov eax, 192
    cmp byte ptr [ebx + in_list - vars], 0
    je lc_wcmp
    mov eax, 224
lc_wcmp:
    cmp [ebx + nread - vars], eax
    jne lc_bad
    imul eax, esi, ESIZE
    lea edx, [ebx + eax + tab - vars]
    xor eax, eax
lc_zz:
    mov byte ptr [edx + eax], 0
    inc eax
    cmp eax, ESIZE
    jb lc_zz
    mov eax, [ebx + scratch - vars]
    mov [edx + O_IP], eax
    mov ax, [ebx + scratch + 4 - vars]
    mov [edx + O_CPORT], ax
    mov ax, [ebx + scratch + 6 - vars]
    mov [edx + O_QPORT], ax
    mov eax, [ebx + scratch + 8 - vars]
    mov [edx + O_PING], eax
    mov eax, [ebx + scratch + 12 - vars]
    mov [edx + O_PLAYERS], eax
    mov eax, [ebx + scratch + 16 - vars]
    mov [edx + O_MAXP], eax
    mov eax, [ebx + scratch + 20 - vars]
    mov [edx + O_BOTS], eax
    mov al, [ebx + scratch + 24 - vars]
    mov [edx + O_PASS], al
    mov al, [ebx + scratch + 25 - vars]
    mov [edx + O_OFFICIAL], al
    mov al, [ebx + scratch + 26 - vars]
    mov [edx + O_MOD], al
    push esi
    push edx
    lea esi, [ebx + scratch + 28 - vars]
    lea edi, [edx + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edx
    pop esi
    push esi
    push edx
    lea esi, [ebx + scratch + 92 - vars]
    lea edi, [edx + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edx
    pop esi
    push esi
    push edx
    lea esi, [ebx + scratch + 124 - vars]
    lea edi, [edx + O_PL]
    mov ecx, 64
    call copy_cap
    pop edx
    pop esi
    cmp byte ptr [ebx + in_list - vars], 0
    jz lc_nomode
    push esi
    push edx
    lea esi, [ebx + scratch + 192 - vars]
    lea edi, [edx + O_MODE]
    mov ecx, 32
    call copy_cap
    pop edx
    pop esi
lc_nomode:
    cmp byte ptr [edx + O_PL], 0
    jz lc_next
    or dword ptr [edx + O_FLAGS], F_PL
lc_next:
    inc esi
    jmp lc_rec
lc_tail:
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push 4
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_READ
    test eax, eax
    jz lc_bad
    cmp dword ptr [ebx + nread - vars], 4
    jne lc_bad
    mov eax, 0x31584253
    cmp byte ptr [ebx + in_list - vars], 0
    je lc_tcmp
    mov eax, 0x32584253
lc_tcmp:
    cmp [ebx + scratch - vars], eax
    je lc_close
lc_bad:
    mov dword ptr [ebx + count - vars], 0
lc_close:
    push ebp
    call_iat IAT_CLOSE
lc_end:
    # in_list was the wide-record flag for this load. Leaving it set makes
    # the next rebuild skip its sort. The early return above does not come
    # through here, and it does not use that flag.
    mov byte ptr [ebx + in_list - vars], 0
    pop ebp
    pop edi
    pop esi
lc_ret:
    ret

# ebx = vars.
save_cache:
    push esi
    push edi
    push ebp
    cmp dword ptr [ebx + count - vars], 0
    je sv_end
    lea esi, [ebx + s_tmp - vars]
    call build_path
    test eax, eax
    jz sv_end
    call write_open
    test eax, eax
    jz sv_end
    mov ebp, eax
    call write_body
    push ebp
    call_iat IAT_CLOSE
    test edi, edi
    jz sv_end
    lea esi, [ebx + s_txt - vars]
    call build_path
    test eax, eax
    jz sv_end
    call write_open
    test eax, eax
    jz sv_end
    mov ebp, eax
    call write_body
    push ebp
    call_iat IAT_CLOSE
    # The menu page keeps its own table. This pool is one playlist's reply.
sv_end:
    pop ebp
    pop edi
    pop esi
    ret

# pathbuf is the filename. eax = handle or 0.
write_open:
    push 0
    push 0x80
    push 2
    push 0
    push 1
    push 0x40000000
    lea eax, [ebx + pathbuf - vars]
    push eax
    call_iat IAT_CREATE
    cmp eax, -1
    jne wo_ok
    xor eax, eax
wo_ok:
    ret

# ebp = handle. edi = 1 on success.
write_body:
    push esi
    mov dword ptr [ebx + scratch - vars], 0x32584253
    mov eax, [ebx + count - vars]
    mov [ebx + scratch + 4 - vars], eax
    push 0
    lea eax, [ebx + scratch + 8 - vars]
    push eax
    push 8
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_WRITE
    mov edi, 1
    xor esi, esi
wb_loop:
    cmp esi, [ebx + count - vars]
    jge wb_tail
    imul eax, esi, ESIZE
    lea edx, [ebx + eax + tab - vars]
    lea ecx, [ebx + scratch - vars]
    push edi
    mov edi, ecx
    xor eax, eax
    mov ecx, 56
wb_z:
    mov dword ptr [edi + eax * 4], 0
    inc eax
    cmp eax, ecx
    jb wb_z
    pop edi
    mov eax, [edx + O_IP]
    mov [ebx + scratch - vars], eax
    mov ax, [edx + O_CPORT]
    mov [ebx + scratch + 4 - vars], ax
    mov ax, [edx + O_QPORT]
    mov [ebx + scratch + 6 - vars], ax
    mov eax, [edx + O_PING]
    mov [ebx + scratch + 8 - vars], eax
    mov eax, [edx + O_PLAYERS]
    mov [ebx + scratch + 12 - vars], eax
    mov eax, [edx + O_MAXP]
    mov [ebx + scratch + 16 - vars], eax
    mov eax, [edx + O_BOTS]
    mov [ebx + scratch + 20 - vars], eax
    mov al, [edx + O_PASS]
    mov [ebx + scratch + 24 - vars], al
    mov al, [edx + O_OFFICIAL]
    mov [ebx + scratch + 25 - vars], al
    mov al, [edx + O_MOD]
    mov [ebx + scratch + 26 - vars], al
    push esi
    push edi
    push edx
    lea esi, [edx + O_NAME]
    lea edi, [ebx + scratch + 28 - vars]
    mov ecx, 64
    call copy_cap
    pop edx
    push edx
    lea esi, [edx + O_MAP]
    lea edi, [ebx + scratch + 92 - vars]
    mov ecx, 32
    call copy_cap
    pop edx
    lea esi, [edx + O_PL]
    lea edi, [ebx + scratch + 124 - vars]
    mov ecx, 64
    call copy_cap
    lea esi, [edx + O_MODE]
    lea edi, [ebx + scratch + 192 - vars]
    mov ecx, 32
    call copy_cap
    pop edi
    pop esi
    push 0
    lea eax, [ebx + scratch + 240 - vars]
    push eax
    push 224
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_WRITE
    inc esi
    jmp wb_loop
wb_tail:
    mov dword ptr [ebx + scratch - vars], 0x32584253
    push 0
    lea eax, [ebx + scratch + 8 - vars]
    push eax
    push 4
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_WRITE
    pop esi
    ret
