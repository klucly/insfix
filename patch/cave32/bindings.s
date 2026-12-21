# edi = row, ecx = panel. eax = child index, edx = entry.
# Both are 0 when this panel has no widget. Index 0 is a real child.
# Preserves ebx, esi, edi, ebp, ecx.
bind_get:
    push ecx
    push edi
    call widget_get
    add esp, 4
    pop ecx
    ret

# edi = row, ecx = panel, eax = child, edx = entry. Preserve all four.
bind_set:
    push edx
    push eax
    push ecx
    push edi
    call widget_set
    add esp, 4
    pop ecx
    pop eax
    pop edx
    ret

bind_clear:
    push ecx
    push edi
    call widget_clear
    add esp, 4
    pop ecx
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
    push eax
    push ecx
    push edx
    push edi
    call widget_forget
    add esp, 4
    pop edx
    pop ecx
    pop eax
    ret

# Panel zero resets both slots and transient flags for the whole pool.
wipe_slots:
    push 0
    push dword ptr [ebx + count - vars]
    lea eax, [ebx + tab - vars]
    push eax
    call widgets_reset
    add esp, 12
    jmp rules_reset

clear_page_slots:
    mov eax, [ebx + list - vars]
    test eax, eax
    jz 1f
    mov eax, [eax + 0x194]
    test eax, eax
    jz 1f
    push ecx
    push eax
    push dword ptr [ebx + count - vars]
    lea eax, [ebx + tab - vars]
    push eax
    call widgets_reset
    add esp, 12
    pop ecx
1:  ret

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
