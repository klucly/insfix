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
    push 0  # Local record width for this load only.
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
    mov dword ptr [esp], 224
    jmp lc_count
lc_v1:
    mov dword ptr [esp], 192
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
    mov ecx, [esp]
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push ecx
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_READ
    test eax, eax
    jz lc_bad
    mov eax, [esp]
    cmp [ebx + nread - vars], eax
    jne lc_bad
    push eax  # validated record width
    lea eax, [ebx + scratch - vars]
    push eax
    imul eax, esi, ESIZE
    lea edx, [ebx + eax + tab - vars]
    push edx
    call browser_decode
    add esp, 12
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
    cmp dword ptr [esp], 192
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
    add esp, 4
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
    push edx
    lea eax, [ebx + scratch - vars]
    push eax
    call browser_encode
    add esp, 8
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
