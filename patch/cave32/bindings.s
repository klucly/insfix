# edi = row, ecx = panel. eax = child index, edx = entry.
# Both are 0 when this panel has no widget. Index 0 is a real child.
# Preserves ebx, esi, edi, ebp, ecx.
bind_get:
    xor eax, eax
    xor edx, edx
    test ecx, ecx
    jz bg_out
    cmp ecx, [edi + O_PANEL]
    jne bg_2
    mov eax, [edi + O_HANDLE]
    mov edx, [edi + O_ENTRY]
    jmp bg_out
bg_2:
    cmp ecx, [edi + O_PANEL2]
    jne bg_out
    mov eax, [edi + O_HANDLE2]
    mov edx, [edi + O_ENTRY2]
bg_out:
    ret

# edi = row, ecx = panel, eax = child index, edx = entry.
# An empty first slot, or a slot already on this panel, is written first.
# Preserves ebx, esi, edi, ebp, ecx, eax, edx.
bind_set:
    test ecx, ecx
    jz bs_out
    cmp dword ptr [edi + O_PANEL], 0
    je bs_1
    cmp ecx, [edi + O_PANEL]
    je bs_1
    mov [edi + O_HANDLE2], eax
    mov [edi + O_PANEL2], ecx
    mov [edi + O_ENTRY2], edx
    jmp bs_out
bs_1:
    mov [edi + O_HANDLE], eax
    mov [edi + O_PANEL], ecx
    mov [edi + O_ENTRY], edx
bs_out:
    ret

# edi = row, ecx = panel. Clears only the slot for this panel.
# Preserves ebx, esi, edi, ebp, ecx.
bind_clear:
    test ecx, ecx
    jz bc_out
    cmp ecx, [edi + O_PANEL]
    jne bc_2
    mov dword ptr [edi + O_ENTRY], 0
    mov dword ptr [edi + O_HANDLE], 0
    mov dword ptr [edi + O_PANEL], 0
    jmp bc_out
bc_2:
    cmp ecx, [edi + O_PANEL2]
    jne bc_out
    mov dword ptr [edi + O_ENTRY2], 0
    mov dword ptr [edi + O_HANDLE2], 0
    mov dword ptr [edi + O_PANEL2], 0
bc_out:
    ret

# ecx = page. Points mm and list at that page and remembers it.
# Mode 1 is multiplayer and mode 2 is cooperative.
# Preserves ebx, esi, edi, ebp, ecx.
adopt_page:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    test ecx, ecx
    jz ap_out
    mov [ebx + mm - vars], ecx
    mov eax, [ecx + 0x3e8]
    mov [ebx + list - vars], eax
    mov eax, [ecx + 0x404]
    cmp eax, 1
    jne ap_mode2
    mov [ebx + held1 - vars], ecx
    jmp ap_out
ap_mode2:
    cmp eax, 2
    jne ap_out
    mov [ebx + held2 - vars], ecx
ap_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = server list. eax = the page that owns it, or 0.
# Only the page adopted from a live hook is read. The saved page pointers
# for the other mode are not followed: after a match they can be freed.
# Preserves ebx, esi, edi, ebp, ecx.
page_for_list:
    push ebx
    push ecx
    call base
    mov ebx, eax
    mov ecx, [esp]
    mov eax, [ebx + mm - vars]
    test eax, eax
    jz pf_none
    cmp ecx, [ebx + list - vars]
    jne pf_none
    cmp ecx, [eax + 0x3e8]
    je pf_out
pf_none:
    xor eax, eax
pf_out:
    pop ecx
    pop ebx
    ret

# edi = row. Forget both pages without dereferencing stale widgets.
bind_forget_both:
    mov dword ptr [edi + O_ENTRY], 0
    mov dword ptr [edi + O_HANDLE], 0
    mov dword ptr [edi + O_PANEL], 0
    mov dword ptr [edi + O_ENTRY2], 0
    mov dword ptr [edi + O_HANDLE2], 0
    mov dword ptr [edi + O_PANEL2], 0
    ret

# ebx = vars. Forget every widget pointer. Does not read those pointers.
# Keeps the playlist bit. Preserves ebx, ebp.
wipe_slots:
    push esi
    push edi
    xor esi, esi
ws_loop:
    cmp esi, [ebx + count - vars]
    jge ws_q
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    call bind_forget_both
    and dword ptr [edi + O_FLAGS], F_PL
    inc esi
    jmp ws_loop
ws_q:
    call rules_reset
    pop edi
    pop esi
    ret

# ebx = vars. Drop this page's widget slot. The entry is not read.
# Preserves ebx, ebp.
clear_page_slots:
    push esi
    push edi
    push ecx
    mov eax, [ebx + list - vars]
    test eax, eax
    jz cps_out
    mov ecx, [eax + 0x194]
    test ecx, ecx
    jz cps_out
    xor esi, esi
cps_loop:
    cmp esi, [ebx + count - vars]
    jge cps_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    call bind_clear
    inc esi
    jmp cps_loop
cps_out:
    pop ecx
    pop edi
    pop esi
    ret

# ebx = vars. eax = 1 when this page still has a live row widget.
# Preserves ebx, ebp.
any_live:
    push esi
    push edi
    push ebp
    xor esi, esi
al_loop:
    cmp esi, [ebx + count - vars]
    jge al_no
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz al_no
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz al_next
    call row_child
    test eax, eax
    jnz al_yes
al_next:
    inc esi
    jmp al_loop
al_yes:
    mov eax, 1
    jmp al_out
al_no:
    xor eax, eax
al_out:
    pop ebp
    pop edi
    pop esi
    ret
