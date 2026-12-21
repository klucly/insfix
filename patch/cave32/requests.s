# --- master-request gates -------------------------------------------------
# Full master updates wait 30 seconds. full_ok is 0 until hook_req stamps
# curtime, so a stored 0.0 does not skip the first request.
.globl hook_refresh
hook_refresh:
    call base
    cmp byte ptr [esi + 0x2d5], 0
    je hr_go
    cmp byte ptr [eax + state - vars], 1
    je hr_inflight
    push ebx
    mov ebx, eax
    cmp dword ptr [ebx + count - vars], 0
    jle hr_full
    call full_due
    test eax, eax
    jnz hr_full
    mov ecx, esi
    call soft_ping
    pop ebx
    jmp hr_abort
hr_full:
    pop ebx
    mov ecx, esi
    call prepare
hr_go:
    mov ecx, [esi + 0x3e8]
    jmp R_CLEAR
hr_inflight:
    # The open page is the one this request is filling. Blank it now.
    # The walk waits until the reply leaves state 1.
    mov ecx, [esi + 0x3e8]
    cmp ecx, [eax + refreshing - vars]
    jne hr_other
    push ebx
    mov ebx, eax
    mov ecx, esi
    call soft_ping
    pop ebx
    jmp hr_abort
hr_other:
    push ebx
    mov ecx, esi
    call ensure_page
    pop ebx
hr_abort:
    pop esi
    mov esp, ebp
    pop ebp
    ret

.globl hook_filter
hook_filter:
    cmp byte ptr [edi + 0x2d5], 0
    je hf_go
    call base
    cmp byte ptr [eax + state - vars], 0
    jne hf_local
    push ebx
    mov ebx, eax
    cmp dword ptr [ebx + count - vars], 0
    jle hf_full
    call full_due
    test eax, eax
    jnz hf_full
    mov ecx, edi
    call soft_ping
    pop ebx
    jmp hf_done
hf_full:
    pop ebx
    mov ecx, edi
    call prepare
hf_go:
    mov ecx, [edi + 0x3e8]
    jmp F_CLEAR
# Player minimum crosses zero on the way to 1 and back to 0. That sets the
# heavy flag, and argument 0 only stores the new keys. The row walk never
# runs, so minimum 1 changes nothing and a reset keeps the old hides.
# Argument 1 is the walk the soft path already uses for a higher minimum.
# Playlist changes stay at argument 0: that walk hides rows whose gamemode
# tag is still empty.
hf_local:
    mov ecx, edi
    call ensure_page
    test eax, eax
    jnz hf_done
    mov ecx, edi
    call adopt_page
    push 1
    mov ecx, edi
    call REFILTER
    mov ecx, edi
    call FILTERBUILD
    push ebx
    call base
    mov ebx, eax
    call spawn_missing
    pop ebx
    mov ecx, [edi + 0x3e8]
    call rebuild_visible
hf_done:
    jmp F_EPI

.globl hook_playlist
hook_playlist:
    cmp byte ptr [edi + 0x2d5], 0
    je hp_go
    call base
    cmp byte ptr [eax + state - vars], 0
    jne hp_local
    push ebx
    mov ebx, eax
    cmp dword ptr [ebx + count - vars], 0
    jle hp_full
    call full_due
    test eax, eax
    jnz hp_full
    mov ecx, edi
    call soft_ping
    pop ebx
    jmp hp_done
hp_full:
    pop ebx
    mov ecx, edi
    call prepare
hp_go:
    mov ecx, [edi + 0x3e8]
    jmp P_CLEAR
hp_local:
    mov ecx, edi
    call ensure_page
    test eax, eax
    jnz hp_done
    mov ecx, edi
    call adopt_page
    push 0
    mov ecx, edi
    call REFILTER
    mov ecx, edi
    call FILTERBUILD
    push ebx
    call base
    mov ebx, eax
    call spawn_missing
    pop ebx
    mov ecx, [edi + 0x3e8]
    call rebuild_visible
hp_done:
    jmp P_CONT

.globl hook_click
hook_click:
    push ebx
    push esi
    push edi
    push ebp
    mov edi, ecx
    call base
    cmp byte ptr [eax + state - vars], 0
    jne hc_local
    mov ecx, edi
    call REFRESH
    jmp hc_out
hc_local:
    mov ecx, edi
    call ensure_page
    test eax, eax
    jnz hc_out
    mov ecx, edi
    call adopt_page
    push 0
    mov ecx, edi
    call REFILTER
    mov ecx, edi
    call FILTERBUILD
    push ebx
    call base
    mov ebx, eax
    call spawn_missing
    pop ebx
    mov ecx, [edi + 0x3e8]
    call rebuild_visible
hc_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Same stack as RequestInternetServerList's caller: ret 8, ecx = list.
.globl hook_req
hook_req:
    call menu_cancel
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov esi, ecx
    lea_va eax, s_tr_req
    call trace
    call base
    inc byte ptr [eax + in_req - vars]
    push dword ptr [ebp + 12]
    push dword ptr [ebp + 8]
    mov ecx, esi
    call REQUEST
    call base
    dec byte ptr [eax + in_req - vars]
    mov ebx, eax
    # esi is the list. globals leaves it. A null globals keeps the old stamp.
    call globals
    test eax, eax
    jz hrq_keep
    mov eax, [eax + 0xc]
    mov [ebx + full_time - vars], eax
    mov byte ptr [ebx + full_ok - vars], 1
hrq_keep:
    # No server arrived. Put the saved list on this page now. A later real
    # reply removes those stand-ins. A refused reply leaves them.
    cmp dword ptr [ebx + responded - vars], 0
    jg hrq_done
    cmp dword ptr [ebx + count - vars], 0
    jle hrq_empty
    mov ecx, [ebx + refreshing - vars]
    test ecx, ecx
    jz hrq_paint
    cmp dword ptr [ecx + 0x1d8], 0
    jne hrq_paint
    mov byte ptr [ebx + state - vars], 2
    call log_saved
    # The saved rows are already the cache. Do not rewrite it from every
    # row tick that follows this empty reply.
    mov byte ptr [ebx + did_save - vars], 1
hrq_paint:
    # A refresh the user already started owns the page.
    cmp byte ptr [ebx + ping_gate - vars], 0
    jne hrq_done
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne hrq_defer
    call restore_paint
    test eax, eax
    jz hrq_defer
    mov byte ptr [ebx + need_paint - vars], 0
    jmp hrq_done
hrq_defer:
    mov byte ptr [ebx + need_paint - vars], 1
    jmp hrq_done
hrq_empty:
    mov ecx, [ebx + refreshing - vars]
    test ecx, ecx
    jz hrq_nostate
    cmp dword ptr [ecx + 0x1d8], 0
    jne hrq_done
hrq_nostate:
    cmp byte ptr [ebx + state - vars], 1
    jne hrq_done
    mov byte ptr [ebx + state - vars], 0
hrq_done:
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 8

# Gamemode and soft-filter clicks already avoid the master. Re-apply playlist.
# The game's own walk already showed or hid rows. Rebuilding the index
# array is the list; calling show/hide here cleared it.
.globl hook_refilter
hook_refilter:
    push esi
    mov esi, ecx
    mov ecx, esi
    call ensure_page
    test eax, eax
    jnz hrf_out
    mov ecx, esi
    call adopt_page
    push dword ptr [esp + 8]
    mov ecx, esi
    call REFILTER
    push ebx
    call base
    mov ebx, eax
    call spawn_missing
    pop ebx
    mov ecx, [esi + 0x3e8]
    call rebuild_visible
hrf_out:
    pop esi
    ret 4

# The menu shows a page. The caller has already pushed one argument, and
# the virtual function removes only the copy pushed below. The page function
# then pops edi, esi, and ebx off the current stack, so the original
# argument has to be dropped or those registers come back wrong.
.globl hook_show
hook_show:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    call hs_pic
hs_pic:
    pop eax
    add eax, 0x10220541 - hs_pic
    mov eax, [eax]
    cmp eax, [ebx]
    jne hs_call
    mov ecx, ebx
    call ensure_page
hs_call:
    mov eax, [ebx]
    mov ecx, ebx
    push dword ptr [esp + 16]
    call dword ptr [eax + 0x460]
    pop ebp
    pop edi
    pop esi
    pop ebx
    add esp, 4
    jmp 0x1020c33e

# ecx = gameserveritem, edi = 32-byte destination. Copies the g: token, or
# writes a NUL when the item has none. Preserves ebx, ecx, esi, edi, ebp.
grab_mode:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    mov byte ptr [edi], 0
    test ecx, ecx
    jz gm_out
    cmp byte ptr [ecx + 0xec], 0
    jz gm_out
    lea esi, [ecx + 0xec]
    lea edx, [esi + 128]
gm_tok:
    mov eax, esi
    inc eax
    cmp eax, edx
    jae gm_out
    cmp byte ptr [esi], 0
    jz gm_out
    cmp byte ptr [esi], 0x67
    jne gm_skip
    cmp byte ptr [esi + 1], 0x3a
    jne gm_skip
    add esi, 2
    cmp esi, edx
    jae gm_out
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 31
    jbe gm_lim
    mov ecx, 31
gm_lim:
    call tok_copy
    jmp gm_out
gm_skip:
    cmp esi, edx
    jae gm_out
    mov al, [esi]
    test al, al
    jz gm_out
    inc esi
    cmp al, 0x2c
    jne gm_skip
    jmp gm_tok
gm_out:
    pop ecx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# esi = source, edi = destination, ecx = max characters. Stops at a comma or
# a NUL and writes the NUL. esi is left on that comma or NUL. Preserves ebx.
tok_copy:
    push ebx
    test ecx, ecx
    jz tc_z
tc_loop:
    mov al, [esi]
    cmp al, 0x2c
    je tc_z
    test al, al
    jz tc_z
    mov [edi], al
    inc esi
    inc edi
    dec ecx
    jnz tc_loop
tc_z:
    mov byte ptr [edi], 0
    pop ebx
    ret
