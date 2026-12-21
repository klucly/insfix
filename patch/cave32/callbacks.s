# Client frame. HudUpdate calls the getter at 0x101e5f20. That getter ignores
# the double the caller left on the stack and returns with ret, so this
# wrapper restores every register and jumps there. It does not pop the
# double. The walk runs only while a pass is open. ecx on entry is the
# client object and has to reach the getter unchanged.
.globl hook_frame
hook_frame:
    push eax
    push ecx
    push edx
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    cmp byte ptr [ebx + ping_gate - vars], 0
    je hf_leave
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne hf_leave
    cmp byte ptr [ebx + in_pump - vars], 0
    jne hf_leave
    call pump
hf_leave:
    pop ebp
    pop edi
    pop esi
    pop ebx
    pop edx
    pop ecx
    pop eax
    jmp 0x101e5f20

# Browser page Think. The thunk at 0x1023bd20 jumps to Panel::Think.
# The client frame is what advances the pass. This pumps the same walk when
# this page's Think runs and its list is the open pass.
# ecx stays the page for the base Think. Preserves ebx, esi, edi, ebp.
.globl hook_page_think
hook_page_think:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    call base
    mov ebx, eax
    pop ecx
    cmp byte ptr [ebx + ping_gate - vars], 0
    je hpt_leave
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne hpt_leave
    cmp byte ptr [ebx + in_pump - vars], 0
    jne hpt_leave
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz hpt_leave
    cmp eax, [ecx + 0x3e8]
    jne hpt_leave
    call adopt_page
    push ecx
    call pump
    pop ecx
hpt_leave:
    pop ebp
    pop edi
    pop esi
    pop ebx
    jmp 0x103fbe50

# CServerListEntry tick. The client frame advances the pass. A visible row
# still ticks, and this hook pumps once per curtime value. Later ticks in
# that frame still run the original Think. One ServerRules is started from
# pump, never from a Steam callback. ecx is the entry and has to reach the
# replayed prologue.
.globl hook_think
hook_think:
    push ecx
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    call globals
    test eax, eax
    jz ht_pump
    mov eax, [eax + 0xc]
    cmp byte ptr [ebx + saw_tick - vars], 0
    je ht_new
    cmp eax, [ebx + seen_time - vars]
    je ht_skip
ht_new:
    mov [ebx + seen_time - vars], eax
    mov byte ptr [ebx + saw_tick - vars], 1
ht_pump:
    call pump
ht_skip:
    pop ebp
    pop edi
    pop esi
    pop ebx
    pop ecx
    push ebp
    mov ebp, esp
    push ecx
    push esi
    mov esi, ecx
    jmp THINK_CONT

# RulesResponded. The original prologue is replayed on the way out.
# Stack on entry: ret, rule, value. ecx is the rules response object.
.globl hook_rules
hook_rules:
    push ebx
    push esi
    push edi
    push ebp
    sub esp, 8
    push eax
    call base
    inc byte ptr [eax + cb_depth - vars]
    pop eax
    mov [esp], ecx
    mov esi, [esp + 28]
    mov edi, [esp + 32]
    test esi, esi
    jz hr_restore
    test edi, edi
    jz hr_restore
    call base
    mov [esp + 4], eax
    push edi
    lea ecx, [eax + s_sv - vars]
    push ecx
    push esi
    call STRICMP
    add esp, 8
    pop edi
    test eax, eax
    jnz hr_restore
    mov esi, edi
    mov ebx, [esp + 4]
    mov ecx, [esp]
    mov eax, [ecx + 0x78]
    movzx edx, word ptr [ecx + 0x76]
    call find_row
    test edi, edi
    jz hr_restore
    push edi
    lea edi, [edi + O_PL]
    mov ecx, 64
    call copy_cap
    pop edi
    test dword ptr [edi + O_FLAGS], F_PL
    jnz hr_flagged
    mov byte ptr [ebx + did_save - vars], 0
    mov byte ptr [ebx + need_list - vars], 1
hr_flagged:
    or dword ptr [edi + O_FLAGS], F_PL
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call match_show
    xor ecx, ecx
    test al, al
    setnz cl
    mov edx, ecx
    call safe_show
hr_restore:
    mov ecx, [esp]
    # Unselected rows only need sv_playlist. The original body logs every
    # rule and SetText's the row, which crashes once replies start arriving.
    cmp byte ptr [ecx + 0x40], 0
    jnz hr_orig
    add esp, 8
    pop ebp
    pop edi
    pop esi
    pop ebx
    push eax
    call base
    dec byte ptr [eax + cb_depth - vars]
    pop eax
    ret 8
hr_orig:
    add esp, 8
    pop ebp
    pop edi
    pop esi
    pop ebx
    push ebp
    mov ebp, esp
    sub esp, 0x228
    jmp RULES_CONT

# Prologue of RulesFailedToRespond. Skip the status-text body unless this
# row is the selected one. edi is not live yet; ecx is the response object.
.globl hook_fail_head
hook_fail_head:
    cmp byte ptr [ecx + 0x40], 0
    jnz fh_orig
    push ebx
    push esi
    push edi
    push ebp
    mov edi, ecx
    call rules_finished
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret
fh_orig:
    push ebp
    mov ebp, esp
    sub esp, 0x110
    jmp FAIL_CONT

# Selected-row RulesResponded returns here. hook_rules raised cb_depth.
.globl hook_rules_epi
hook_rules_epi:
    push eax
    call base
    dec byte ptr [eax + cb_depth - vars]
    pop eax
    mov esp, ebp
    pop ebp
    ret 8

.globl hook_fail
hook_fail:
    call rules_finished
    pop edi
    pop esi
    pop ebx
    mov esp, ebp
    pop ebp
    ret

.globl hook_done
hook_done:
    mov edi, esi
    call rules_finished
    pop esi
    ret

.equ SNW, 0x103deb20
.equ CONSTRUCT, 0x100e6540
.equ FMTD, 0x105316ac
.equ TOK_REQ, 0x1058b9dc
.equ TOK_DONE, 0x1058ba00
.equ LOCALE, 0x1075bd58

# ecx = server list. Writes the status label and returns to the caller.
# The same early exits as the game: no request, or no label, and it does
# nothing. A progress string already stored on the list is shown as-is.
# Otherwise the first number is the visible vector length and the second
# is the master total. A nested call, from inside the label update, returns
# without writing. Preserves ebx, esi, edi, ebp.
write_status:
    push ebx
    push esi
    push edi
    push ebp
    lea_va eax, post_busy
    cmp byte ptr [eax], 0
    jne ws_out
    mov byte ptr [eax], 1
    test ecx, ecx
    jz ws_clear
    mov esi, ecx
    cmp dword ptr [esi + 0x1d8], 0
    je ws_clear
    mov ecx, [esi + 0x198]
    test ecx, ecx
    jz ws_clear
    cmp word ptr [esi + 0x1f4], 0
    je ws_nums
    mov eax, [ecx]
    push 0
    lea edx, [esi + 0x1f4]
    push edx
    call dword ptr [eax + 0x34c]
    jmp ws_clear
ws_nums:
    xor ebx, ebx
    mov eax, [esi + 0x194]
    test eax, eax
    jz ws_store
    mov ebx, [eax + 0x1c0]
    test ebx, ebx
    jns ws_store
    xor ebx, ebx
ws_store:
    movzx edi, word ptr [esi + 0x1b2]
    lea_va eax, post_left
    mov [eax], ebx
    lea_va eax, post_right
    mov [eax], edi
    lea_va eax, post_req
    mov byte ptr [eax], 0
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ws_tok
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ws_tok
    mov eax, [ecx]
    test eax, eax
    jz ws_tok
    push dword ptr [esi + 0x1d8]
    mov eax, [eax + 0x28]
    call eax
    test al, al
    jz ws_tok
    lea_va eax, post_req
    mov byte ptr [eax], 1
ws_tok:
    lea_va ecx, LOCALE
    mov ecx, [ecx]
    test ecx, ecx
    jz ws_clear
    lea_va edx, TOK_DONE
    lea_va eax, post_req
    cmp byte ptr [eax], 0
    je ws_find
    lea_va edx, TOK_REQ
ws_find:
    push edx
    mov eax, [ecx]
    call dword ptr [eax + 0x2c]
    test eax, eax
    jz ws_clear
    lea_va ecx, post_fmt
    mov [ecx], eax
    lea_va eax, post_left
    push dword ptr [eax]
    lea_va eax, FMTD
    push eax
    push 8
    lea_va eax, post_a
    push eax
    lea_va eax, SNW
    call eax
    add esp, 16
    lea_va eax, post_right
    push dword ptr [eax]
    lea_va eax, FMTD
    push eax
    push 8
    lea_va eax, post_b
    push eax
    lea_va eax, SNW
    call eax
    add esp, 16
    lea_va eax, post_line
    mov word ptr [eax], 0
    lea_va eax, post_b
    push eax
    lea_va eax, post_a
    push eax
    push 2
    lea_va eax, post_fmt
    push dword ptr [eax]
    push 0x100
    lea_va eax, post_line
    push eax
    lea_va eax, LOCALE
    push dword ptr [eax]
    lea_va eax, CONSTRUCT
    call eax
    add esp, 28
    mov ecx, [esi + 0x198]
    test ecx, ecx
    jz ws_clear
    mov eax, [ecx]
    test eax, eax
    jz ws_clear
    push 0
    lea_va edx, post_line
    push edx
    call dword ptr [eax + 0x34c]
ws_clear:
    lea_va eax, post_busy
    mov byte ptr [eax], 0
ws_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Replaces the status function. Callers still use call, and ret goes back
# to them. The original body is not entered.
.globl hook_post
hook_post:
    call write_status
    ret

# ebx = vars. eax = 1 when a saved row has F_SEEN. Preserves esi, edi, ebp.
any_seen:
    push esi
    push edi
    xor esi, esi
seen_loop:
    cmp esi, [ebx + count - vars]
    jge seen_no
    imul edi, esi, ESIZE
    test dword ptr [ebx + edi + tab - vars + O_FLAGS], F_SEEN
    jnz seen_yes
    inc esi
    jmp seen_loop
seen_yes:
    mov eax, 1
    jmp seen_out
seen_no:
    xor eax, eax
seen_out:
    pop edi
    pop esi
    ret
