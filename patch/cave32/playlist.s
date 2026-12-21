# --- playlist match -------------------------------------------------------
# ecx = playlist cstring. edx = mode cstring, or 0 when the caller has no
# mode. eax = 1 show, 0 hide. Preserves ebx, esi, edi, ebp. edx is not kept.
# All of pvp keeps sustained, tactical, competitive, and custom. A custom
# server whose mode is checkpoint, hunt, survival, outpost, or conquer is a
# coop server and stays off that tab. An empty mode is not a rejection.
match_show:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 96
    mov edi, ecx
    mov [ebp - 76], edx
    call base
    mov ebx, eax
    mov eax, [ebx + mm - vars]
    test eax, eax
    jz ms_show
    cmp byte ptr [eax + 0x2d5], 0
    jz ms_show
    cmp byte ptr [edi], 0
    jz ms_hide
    lea esi, [eax + 0x2d5]
    lea edx, [ebp - 72]
    mov ecx, 63
ms_cp:
    mov al, [esi]
    cmp al, 0x23
    je ms_z
    mov [edx], al
    test al, al
    jz ms_do
    inc esi
    inc edx
    dec ecx
    jnz ms_cp
ms_z:
    mov byte ptr [edx], 0
ms_do:
    push dword ptr [ebp - 76]
    push edi
    lea eax, [ebp - 72]
    push eax
    call browser_matches
    jmp ms_out
ms_show:
    mov eax, 1
    jmp ms_out
ms_hide:
    xor eax, eax
ms_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# cdecl comparator for rust/filter.rs. Forward both arguments unchanged.
.globl browser_compare
browser_compare:
    jmp STRICMP

# edx = 1 to show, 0 to hide. edi = row.
# SHOWHIDE passes that straight to SetVisible, where 1 is visible.
# Uses the widget on the current list. A miss does not clear either slot.
# Index 0 is a real child. Preserves ebx, esi, edi, ebp, and edx.
safe_show:
    push ebx
    push esi
    push edi
    push ebp
    push edx
    call base
    mov ebx, eax
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz ss_dead
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz ss_dead
    call bind_get
    test edx, edx
    jz ss_dead
    test eax, eax
    js ss_dead
    mov edx, eax
    mov esi, [ebx + list - vars]
    mov esi, [esi + 0x194]
    cmp edx, [esi + 0x190]
    jge ss_dead
    cmp edx, [esi + 0x1ac]
    jg ss_dead
    mov eax, [esi + 0x18c]
    test eax, eax
    jz ss_dead
    mov ecx, edx
    add ecx, ecx
    cmp dword ptr [eax + ecx * 8], 0
    jz ss_dead
    # A rules reply must not light a row this refresh is still waiting on.
    mov eax, [esp]
    test eax, eax
    jz ss_call
    cmp byte ptr [ebx + ping_gate - vars], 0
    je ss_call
    mov ecx, [ebx + list - vars]
    cmp ecx, [ebx + pass_list - vars]
    jne ss_call
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jnz ss_out
ss_call:
    mov eax, [esp]
    mov ecx, esi
    push eax
    push edx
    call SHOWHIDE
    jmp ss_out
ss_dead:
    # The child pointer can be missing for a row the list still has. Forgetting
    # the handle here makes the next rebuild treat that row as gone and clear
    # the whole visible list.
ss_out:
    pop edx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Show or hide every row that still has a panel. Preserves callee-saved regs.
.globl apply_all
apply_all:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    xor esi, esi
aa_loop:
    cmp esi, [ebx + count - vars]
    jge aa_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz aa_next
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz aa_next
    test dword ptr [edi + O_FLAGS], F_PL
    jz aa_unknown
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call match_show
    jmp aa_vis
aa_unknown:
    xor eax, eax
    mov ecx, [ebx + mm - vars]
    test ecx, ecx
    jz aa_force
    cmp byte ptr [ecx + 0x2d5], 0
    jnz aa_vis
aa_force:
    mov eax, 1
aa_vis:
    xor ecx, ecx
    test al, al
    setnz cl
    mov edx, ecx
    call safe_show
aa_next:
    inc esi
    jmp aa_loop
aa_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. While servers are still arriving, keep the open page on the
# playlist, mode, player, password, official, and mod checks, and in the
# current column order. The row tick is outside Steam's callback. A reply
# that has not bound a row yet is left for the pass after the reply.
# Preserves ebx.
settle_fill:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + state - vars], 1
    jne sf_out
    cmp dword ptr [ebx + responded - vars], 0
    jle sf_out
    mov eax, [ebx + responded - vars]
    cmp eax, [ebx + settled - vars]
    je sf_out
    cmp eax, [ebx + settle_try - vars]
    je sf_out
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz sf_out
    # Paint the page on screen, including when it is not the page the
    # reply is filling. A tab change during the replies otherwise keeps
    # the previous page's rows.
    mov byte ptr [ebx + arrival_kept - vars], 0
    mov byte ptr [ebx + no_lay - vars], 1
    call spawn_missing
    mov ecx, [ebx + list - vars]
    call rebuild_visible
    mov byte ptr [ebx + no_lay - vars], 0
    mov eax, [ebx + responded - vars]
    mov [ebx + settle_try - vars], eax
    cmp byte ptr [ebx + arrival_kept - vars], 0
    jne sf_out
    mov byte ptr [ebx + sort_force - vars], 1
    mov ecx, [ebx + list - vars]
    call order_saved
    mov byte ptr [ebx + sort_force - vars], 0
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz sf_out
    mov ecx, [ecx + 0x194]
    call layout_if_due
    mov eax, [ebx + responded - vars]
    mov [ebx + settled - vars], eax
sf_out:
    pop ebp
    pop edi
    pop esi
    ret
