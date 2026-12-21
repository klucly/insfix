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
    lea eax, [ebx + tab - vars]
    push eax
    push ebx
    call request_result
    add esp, 8
    mov edi, eax
    test eax, eax
    jz hc_end
    cmp eax, 2
    je hc_empty
    call compact
    call save_cache
    jmp hc_end
hc_empty:
    cmp dword ptr [ebx + count - vars], 0
    jg hc_keep
    mov byte ptr [ebx + loaded - vars], 0
    call load_cache
    cmp dword ptr [ebx + count - vars], 0
    jle hc_end
hc_keep:
    mov byte ptr [ebx + state - vars], 2
    mov byte ptr [ebx + want_auto - vars], 0
    call log_saved
hc_end:
    push edi
    push ebx
    call request_end
    add esp, 8
    test eax, eax
    jz hc_ret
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
    cmp byte ptr [ecx], 0
    je rq_yes
    push edx
    push ecx
    lea eax, [ebx + req_pl - vars]
    push eax
    call browser_matches
    add esp, 12
    ret
rq_yes:
    mov eax, 1
    ret

# ebx = vars. A finished reply keeps every server that answered. A server
# the open playlist did not ask for stays: the master filter is
# mm/playlist:<page name>, so a PvP reply never returns coop. An empty
# reply does not call this. The rules queue is rebuilt from what remains.
# The cap stays 512.
compact:
    movzx eax, byte ptr [ebx + req_scoped - vars]
    push eax
    lea eax, [ebx + req_pl - vars]
    push eax
    push dword ptr [ebx + count - vars]
    lea eax, [ebx + tab - vars]
    push eax
    call pool_compact
    add esp, 16
    mov [ebx + count - vars], eax
    jmp rules_requeue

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
