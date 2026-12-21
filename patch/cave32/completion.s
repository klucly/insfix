# --- refresh finished -----------------------------------------------------
# The stolen `push imm32` has a HIGHLOW relocation. build.py turns that
# relocation into padding. If it stays, a rebased DLL adds the load delta
# to this jump and RefreshComplete lands in steamclient.
.globl hook_complete
hook_complete:
    push esi
    mov esi, ecx
    push eax
    lea_va eax, s_tr_done
    call trace
    call base
    inc byte ptr [eax + cb_depth - vars]
    pop eax
    lea_va eax, LOGTEXT
    push eax
    call_iat IAT_LOG
    add esp, 4
    lea ecx, [esi - 0x188]
    call POSTRULE
    push ebx
    push edi
    push ebp
    call base
    mov ebx, eax
    mov byte ptr [ebx + in_list - vars], 0
    # The user already blanked this page. Do not compact it and do not
    # paint the save. The walk starts now that state is no longer 1.
    cmp byte ptr [ebx + ping_gate - vars], 0
    jne hc_pass
    cmp dword ptr [ebx + responded - vars], 0
    jle hc_empty
    # Spam increments responded and never sets F_SEEN. Keep the pool.
    call any_seen
    test eax, eax
    jz hc_empty
    call compact
    call save_cache
    mov byte ptr [ebx + state - vars], 2
    mov byte ptr [ebx + logged - vars], 0
    mov byte ptr [ebx + need_paint - vars], 0
    mov byte ptr [ebx + want_auto - vars], 0
    jmp hc_end
hc_pass:
    mov byte ptr [ebx + state - vars], 2
    mov byte ptr [ebx + need_paint - vars], 0
    mov byte ptr [ebx + want_auto - vars], 0
    jmp hc_end
hc_empty:
    # An empty reply must not compact the saved servers away, and it does
    # not start a ping pass.
    cmp dword ptr [ebx + count - vars], 0
    jg hc_keep
    mov byte ptr [ebx + loaded - vars], 0
    call load_cache
    cmp dword ptr [ebx + count - vars], 0
    jle hc_none
hc_keep:
    mov byte ptr [ebx + state - vars], 2
    mov byte ptr [ebx + want_auto - vars], 0
    call log_saved
    mov byte ptr [ebx + need_paint - vars], 1
    jmp hc_end
hc_none:
    mov byte ptr [ebx + state - vars], 0
hc_end:
    # Success already wrote the file. An empty reply must not. Either way
    # the row tick must not write it again until a rules reply learns a
    # playlist.
    mov byte ptr [ebx + did_save - vars], 1
    push eax
    call base
    dec byte ptr [eax + cb_depth - vars]
    pop eax
    cmp byte ptr [ebx + need_paint - vars], 0
    je hc_ret
    cmp byte ptr [ebx + in_req - vars], 0
    jne hc_ret
    cmp byte ptr [ebx + ping_gate - vars], 0
    je hc_restore
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + pass_list - vars]
    jne hc_restore
    mov byte ptr [ebx + need_paint - vars], 0
    jmp hc_ret
hc_restore:
    call restore_paint
    test eax, eax
    jz hc_ret
    mov byte ptr [ebx + need_paint - vars], 0
hc_ret:
    lea ecx, [esi - 0x188]
    call POSTRULE
    pop ebp
    pop edi
    pop ebx
    pop esi
    ret 8

# ecx = server playlist, edx = mode. eax = 1 when a miss should drop the
# row. The page name is the one prepare copied. A row with no playlist is
# not another mode's server, so a miss still drops it. ebx = vars.
# Preserves ebx, esi, edi, ebp.
req_covers:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 8
    mov edi, ecx
    mov [ebp - 4], edx
    cmp byte ptr [edi], 0
    jz rq_yes
    lea esi, [ebx + req_pl - vars]
    push esi
    lea_va eax, s_all
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jz rq_coop
    lea esi, [ebx + req_pl - vars]
    push esi
    lea_va eax, s_pvp
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jnz rq_exact
    lea_va eax, s_sus
    call ms_is
    jz rq_yes
    lea_va eax, s_tac
    call ms_is
    jz rq_yes
    lea_va eax, s_comp
    call ms_is
    jz rq_yes
    lea_va eax, s_custom
    call ms_is
    jnz rq_no
    mov ecx, [ebp - 4]
    test ecx, ecx
    jz rq_yes
    cmp byte ptr [ecx], 0
    jz rq_yes
    call mode_is_coop
    test eax, eax
    jnz rq_no
    jmp rq_yes
rq_coop:
    lea_va eax, s_conq
    call ms_is
    jz rq_yes
    lea_va eax, s_coop
    call ms_is
    jz rq_yes
    lea_va eax, s_hard
    call ms_is
    jz rq_yes
    lea_va eax, s_elite
    call ms_is
    jz rq_yes
    jmp rq_no
rq_exact:
    lea esi, [ebx + req_pl - vars]
    push edi
    push esi
    call STRICMP
    add esp, 8
    test eax, eax
    jnz rq_no
rq_yes:
    mov eax, 1
    jmp rq_out
rq_no:
    xor eax, eax
rq_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. A finished reply keeps every server that answered. A server
# the open playlist did not ask for stays: the master filter is
# mm/playlist:<page name>, so a PvP reply never returns coop. An empty
# reply does not call this. The rules queue is rebuilt from what remains.
# The cap stays 512.
compact:
    push esi
    push edi
    push ebp
    xor esi, esi
    xor ebp, ebp
cp_pack:
    cmp esi, [ebx + count - vars]
    jge cp_counted
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    test dword ptr [edi + O_FLAGS], F_SEEN
    jnz cp_keep
    cmp byte ptr [ebx + req_scoped - vars], 0
    je cp_drop
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call req_covers
    test eax, eax
    jz cp_keep
cp_drop:
    mov dword ptr [edi + O_ENTRY], 0
    mov dword ptr [edi + O_HANDLE], 0
    mov dword ptr [edi + O_PANEL], 0
    mov dword ptr [edi + O_ENTRY2], 0
    mov dword ptr [edi + O_HANDLE2], 0
    mov dword ptr [edi + O_PANEL2], 0
    jmp cp_step
cp_keep:
    cmp ebp, esi
    je cp_held
    push esi
    mov esi, edi
    mov ecx, ESIZE
    imul eax, ebp, ESIZE
    lea edi, [ebx + eax + tab - vars]
    cld
    rep movsb
    pop esi
cp_held:
    inc ebp
cp_step:
    inc esi
    jmp cp_pack
cp_counted:
    mov [ebx + count - vars], ebp
    pop ebp
    mov dword ptr [ebx + qhead - vars], 0
    mov dword ptr [ebx + qtail - vars], 0
    xor esi, esi
cp_re:
    cmp esi, [ebx + count - vars]
    jge cp_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    and dword ptr [edi + O_FLAGS], 0xfffffffd
    call enqueue
    inc esi
    jmp cp_re
cp_out:
    pop edi
    pop esi
    ret

# ebx = vars. Log the saved-list line once per failed reply.
log_saved:
    push eax
    cmp byte ptr [ebx + logged - vars], 0
    jne lg_out
    mov byte ptr [ebx + logged - vars], 1
    lea eax, [ebx + s_log - vars]
    push eax
    call_iat IAT_LOG
    add esp, 4
lg_out:
    pop eax
    ret
