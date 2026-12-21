# ebx = vars. Reset the rules scheduler only after its owner has handled
# outstanding entries. Master completion retains the active count instead.
rules_reset:
    mov dword ptr [ebx + inflight - vars], 0
    mov dword ptr [ebx + qhead - vars], 0
    mov dword ptr [ebx + qtail - vars], 0
    ret

# Rebuild pending indices after the pool has moved. Clobbers esi and edi.
rules_requeue:
    mov dword ptr [ebx + qhead - vars], 0
    mov dword ptr [ebx + qtail - vars], 0
    xor esi, esi
rules_next_row:
    cmp esi, [ebx + count - vars]
    jge rules_queued
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    and dword ptr [edi + O_FLAGS], ~F_QUEUED
    call enqueue
    inc esi
    jmp rules_next_row
rules_queued:
    ret

# esi = table index, edi = row, ebx = vars.
enqueue:
    test dword ptr [edi + O_FLAGS], F_PL
    jnz eq_out
    test dword ptr [edi + O_FLAGS], F_QUEUED
    jnz eq_out
    test dword ptr [edi + O_FLAGS], F_FLY
    jnz eq_out
    cmp dword ptr [edi + O_ENTRY], 0
    jne eq_go
    cmp dword ptr [edi + O_ENTRY2], 0
    jz eq_out
eq_go:
    mov eax, [ebx + qtail - vars]
    mov ecx, eax
    inc ecx
    and ecx, 511
    cmp ecx, [ebx + qhead - vars]
    je eq_out
    mov edx, eax
    shl edx, 2
    mov [ebx + edx + queue - vars], esi
    mov [ebx + qtail - vars], ecx
    or dword ptr [edi + O_FLAGS], F_QUEUED
eq_out:
    ret

.globl pump
pump:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    # ServerResponded and the rules callbacks run inside Steam's own
    # message buffer. Starting another ServerRules there corrupts that
    # buffer. The row tick is outside the callback, which is where the
    # game itself queries the selected row.
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne pu_out
    cmp byte ptr [ebx + in_pump - vars], 0
    jne pu_out
    mov byte ptr [ebx + in_pump - vars], 1
    # A refused reply asks for the saved rows. Paint them once the callback
    # has returned and this page has none.
    cmp byte ptr [ebx + need_paint - vars], 0
    je pu_blank
    # A pass owns this page. Painting the save would undo the blank.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je pu_restore
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + pass_list - vars]
    jne pu_restore
    mov byte ptr [ebx + need_paint - vars], 0
    jmp pu_blank
pu_restore:
    call restore_paint
    test eax, eax
    jz pu_blank
    mov byte ptr [ebx + need_paint - vars], 0
pu_blank:
    # The click landed inside a callback. Hide the page from this tick.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je pu_state
    cmp dword ptr [ebx + ping_at - vars], -1
    jne pu_state
    call blank_page
    mov dword ptr [ebx + ping_at - vars], 0
pu_state:
    # Filter and order rows that have already arrived. Rules stay off until
    # the reply finishes. Hiding from inside the Steam callback is the path
    # that closed the game.
    call settle_fill
    cmp byte ptr [ebx + state - vars], 2
    jne pu_done
    call hide_unknown
    # A rules reply learned a playlist outside this tick. Put that row
    # on or off the open tab without sorting: sorting on every reply
    # made the rows jump for the whole pass.
    cmp byte ptr [ebx + need_list - vars], 0
    je pu_loop
    mov byte ptr [ebx + need_list - vars], 0
    mov byte ptr [ebx + no_sort - vars], 1
    mov byte ptr [ebx + no_lay - vars], 1
    call spawn_missing
    mov ecx, [ebx + list - vars]
    call rebuild_visible
    mov byte ptr [ebx + no_sort - vars], 0
    mov byte ptr [ebx + no_lay - vars], 0
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz pu_loop
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz pu_loop
    call layout_if_due
pu_loop:
    # Rules and a ping share Steam's reply buffer. The memory-refresh pass
    # owns that buffer until it finishes.
    cmp byte ptr [ebx + ping_gate - vars], 0
    jne pu_done
    cmp dword ptr [ebx + inflight - vars], MAXFLY
    jge pu_done
    mov eax, [ebx + qhead - vars]
    cmp eax, [ebx + qtail - vars]
    je pu_done
    # The selected row's own Think also calls ServerRules. A second query
    # at the same time corrupts Steam's reply buffer.
    call rules_busy
    test eax, eax
    jnz pu_done
    mov eax, [ebx + qhead - vars]
    mov ecx, eax
    inc eax
    and eax, 511
    mov [ebx + qhead - vars], eax
    shl ecx, 2
    mov esi, [ebx + ecx + queue - vars]
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    and dword ptr [edi + O_FLAGS], 0xfffffffd
    # Only the open page's live widget is queried. The other page's entry,
    # and any entry left behind by a destroyed menu, is not read.
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz pu_loop
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz pu_loop
    push ecx
    call bind_get
    test edx, edx
    jz pu_noent
    push edx
    call row_child
    pop edx
    test eax, eax
    jz pu_noent
    pop ecx
    mov esi, edx
    jmp pu_ent
pu_noent:
    pop ecx
    jmp pu_loop
pu_ent:
    mov esi, edx
    test dword ptr [edi + O_FLAGS], F_PL
    jnz pu_loop
    test dword ptr [edi + O_FLAGS], F_FLY
    jnz pu_loop
    mov ecx, esi
    cmp dword ptr [ecx + 0x1f0], -1
    jne pu_loop
    cmp dword ptr [ecx + 0x200], 0
    je pu_loop
    cmp word ptr [ecx + 0x1fe], 0
    je pu_loop
    or dword ptr [edi + O_FLAGS], F_FLY
    inc dword ptr [ebx + inflight - vars]
    push ebx
    push edi
    mov ecx, esi
    # A rules reply can run before ServerRules returns. Depth stays raised
    # across that reply so it cannot start another query.
    inc byte ptr [ebx + cb_depth - vars]
    call issue_rules
    dec byte ptr [ebx + cb_depth - vars]
    pop edi
    pop ebx
    # One query per tick. A synchronous reply runs before this returns,
    # and another ServerRules from here would still be inside that reply.
    mov ecx, esi
    test ecx, ecx
    jz pu_undo
    cmp dword ptr [ecx + 0x1f0], -1
    jne pu_done
    test dword ptr [edi + O_FLAGS], F_FLY
    jz pu_done
pu_undo:
    and dword ptr [edi + O_FLAGS], 0xfffffffb
    cmp dword ptr [ebx + inflight - vars], 0
    je pu_done
    dec dword ptr [ebx + inflight - vars]
    jmp pu_done
pu_done:
    # One server of this page's pass. Rules stay off while that pass runs.
    call pass_step
    cmp byte ptr [ebx + ping_gate - vars], 0
    je pu_sort
    cmp dword ptr [ebx + ping_at - vars], -1
    je pu_sort
    # The row that last ticked may belong to the other page. Paint the page
    # this pass blanked, which is the one whose list is pass_list.
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz pu_sort
    mov ecx, [ebx + held1 - vars]
    test ecx, ecx
    jz pu_pass2
    cmp eax, [ecx + 0x3e8]
    je pu_pass_adopt
pu_pass2:
    mov ecx, [ebx + held2 - vars]
    test ecx, ecx
    jz pu_sort
    cmp eax, [ecx + 0x3e8]
    jne pu_sort
pu_pass_adopt:
    call adopt_page
    mov ecx, [ebx + pass_list - vars]
    call rebuild_visible
pu_sort:
    # Ordering on every reply is what made the rows swap for the whole pass.
    cmp byte ptr [ebx + need_sort - vars], 0
    je pu_save
    cmp byte ptr [ebx + in_list - vars], 0
    jne pu_save
    cmp byte ptr [ebx + state - vars], 1
    je pu_save
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz pu_ns_clear
    # Clear before the sort. A ping that arrives while the rows are moving
    # sets the flag again and is ordered on the next tick.
    mov byte ptr [ebx + need_sort - vars], 0
    call order_saved
    mov ecx, [ebx + list - vars]
    mov ecx, [ecx + 0x194]
    call layout_now
    jmp pu_save
pu_ns_clear:
    mov byte ptr [ebx + need_sort - vars], 0
pu_save:
    cmp dword ptr [ebx + inflight - vars], 0
    jne pu_clear
    mov eax, [ebx + qhead - vars]
    cmp eax, [ebx + qtail - vars]
    jne pu_clear
    cmp byte ptr [ebx + state - vars], 2
    jne pu_clear
    cmp byte ptr [ebx + did_save - vars], 0
    jne pu_clear
    call save_cache
    mov byte ptr [ebx + did_save - vars], 1
pu_clear:
    mov byte ptr [ebx + in_pump - vars], 0
pu_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = CServerListEntry. Ask Steam for rules and store the handle.
# 0x102409b0 also logs and writes "Querying..." into the row. That label
# update is built for the one selected row, and running it for every server
# crashes the panel system a few seconds after the list appears.
issue_rules:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    call base
    cmp byte ptr [eax + saw_rules - vars], 0
    jne ir_known
    mov byte ptr [eax + saw_rules - vars], 1
    lea eax, [eax + s_tr_rules - vars]
    call trace
ir_known:
    cmp dword ptr [ebx + 0x1f0], -1
    je ir_send
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ir_send
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ir_send
    mov eax, [ecx]
    push dword ptr [ebx + 0x1f0]
    call dword ptr [eax + 0x40]
    mov dword ptr [ebx + 0x1f0], -1
ir_send:
    mov dword ptr [ebx + 0x1f4], 3
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ir_fail
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ir_fail
    lea eax, [ebx + 0x188]
    push eax
    movzx eax, word ptr [ebx + 0x1fe]
    push eax
    push dword ptr [ebx + 0x200]
    mov eax, [ecx]
    call dword ptr [eax + 0x3c]
    mov [ebx + 0x1f0], eax
    jmp ir_out
ir_fail:
    mov dword ptr [ebx + 0x1f0], -1
ir_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = entry. Cancel the ping handle. Preserves ebx, esi, edi, ebp, ecx.
cancel_ping:
    push eax
    push edx
    cmp dword ptr [ecx + 0x1f8], -1
    je cpi_out
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz cpi_clear
    mov edx, [eax + 0x1c]
    test edx, edx
    jz cpi_clear
    mov eax, [edx]
    push ecx
    push dword ptr [ecx + 0x1f8]
    mov ecx, edx
    call dword ptr [eax + 0x40]
    pop ecx
cpi_clear:
    mov dword ptr [ecx + 0x1f8], -1
cpi_out:
    pop edx
    pop eax
    ret

# A new refresh must not leave a ping aimed at an entry it is about to drop.
# Preserves ebx, esi, edi, ebp, ecx.
stop_ping:
    push ebx
    push ecx
    call base
    mov ebx, eax
    mov dword ptr [ebx + ping_at - vars], 0
    mov ecx, [ebx + ping_ent - vars]
    mov dword ptr [ebx + ping_ent - vars], 0
    test ecx, ecx
    jz spn_out
    call cancel_ping
spn_out:
    pop ecx
    pop ebx
    ret

# ecx = entry. PingServer, handle at entry+0x1f8, callback at entry+0x18c.
# No log: the game's wrapper prints one line per server. Preserves
# ebx, esi, edi, ebp.
issue_ping:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    call cancel_ping
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ipi_fail
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ipi_fail
    lea eax, [ebx + 0x18c]
    push eax
    movzx eax, word ptr [ebx + 0x1fe]
    push eax
    push dword ptr [ebx + 0x200]
    mov eax, [ecx]
    call dword ptr [eax + 0x34]
    mov [ebx + 0x1f8], eax
    jmp ipi_out
ipi_fail:
    mov dword ptr [ebx + 0x1f8], -1
ipi_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. eax = 1 when some saved row still has an entry object.
# Preserves ebx, ebp.
any_entry:
    push esi
    push edi
    xor esi, esi
ae_loop:
    cmp esi, [ebx + count - vars]
    jge ae_no
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp dword ptr [edi + O_ENTRY], 0
    jne ae_yes
    cmp dword ptr [edi + O_ENTRY2], 0
    jne ae_yes
    inc esi
    jmp ae_loop
ae_yes:
    mov eax, 1
    jmp ae_out
ae_no:
    xor eax, eax
ae_out:
    pop edi
    pop esi
    ret

# eax = pointer to a curtime stamp. eax = 1 when that stamp is at least
# ping_lim seconds old, or when gpGlobals is missing. Preserves
# ebx, ecx, edx, esi, edi, ebp.
timed_out:
    push ecx
    push edx
    mov ecx, eax
    call globals
    test eax, eax
    jz to_yes
    movss xmm0, dword ptr [eax + 0xc]
    ucomiss xmm0, dword ptr [ecx]
    jb to_yes
    subss xmm0, dword ptr [ecx]
    ucomiss xmm0, dword ptr [ebx + ping_lim - vars]
    jb to_no
to_yes:
    mov eax, 1
    jmp to_out
to_no:
    xor eax, eax
to_out:
    pop edx
    pop ecx
    ret

# edx = pointer. Stores gpGlobals curtime, or 0 when globals is missing.
# Preserves ebx, ecx, edx, esi, edi, ebp.
stamp_now:
    push eax
    call globals
    test eax, eax
    jz sn_zero
    mov eax, [eax + 0xc]
    mov [edx], eax
    jmp sn_out
sn_zero:
    mov dword ptr [edx], 0
sn_out:
    pop eax
    ret

# ebx = vars. One saved server of the current pass. A ping is finished when
# its handle is -1 or when 3 seconds have passed. Does not restore the page.
# Preserves ebx, ebp.
pass_step:
    push esi
    push edi
    push ecx
    cmp byte ptr [ebx + ping_gate - vars], 0
    je ps_out
    cmp dword ptr [ebx + ping_at - vars], -1
    je ps_out
    cmp byte ptr [ebx + state - vars], 1
    je ps_out
    cmp dword ptr [ebx + inflight - vars], 0
    je ps_wait
    lea eax, [ebx + pass_t0 - vars]
    call timed_out
    test eax, eax
    jz ps_out
    mov dword ptr [ebx + inflight - vars], 0
    xor esi, esi
ps_fly:
    cmp esi, [ebx + count - vars]
    jge ps_wait
    imul edi, esi, ESIZE
    and dword ptr [ebx + edi + tab - vars + O_FLAGS], 0xfffffffb
    inc esi
    jmp ps_fly
ps_wait:
    mov ecx, [ebx + ping_ent - vars]
    test ecx, ecx
    jz ps_next
    cmp dword ptr [ecx + 0x1f8], -1
    je ps_clear
    lea eax, [ebx + ping_t0 - vars]
    call timed_out
    test eax, eax
    jz ps_out
    mov ecx, [ebx + ping_ent - vars]
    call cancel_ping
ps_clear:
    mov dword ptr [ebx + ping_ent - vars], 0
ps_next:
    mov esi, [ebx + ping_at - vars]
    cmp esi, [ebx + count - vars]
    jge ps_fin
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    inc dword ptr [ebx + ping_at - vars]
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jz ps_next
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz ps_next
    mov ecx, [eax + 0x194]
    test ecx, ecx
    jz ps_next
    call bind_get
    test edx, edx
    jz ps_next
    cmp dword ptr [edx + 0x200], 0
    je ps_next
    cmp word ptr [edx + 0x1fe], 0
    je ps_next
    mov [ebx + ping_ent - vars], edx
    lea edx, [ebx + ping_t0 - vars]
    call stamp_now
    mov ecx, [ebx + ping_ent - vars]
    inc byte ptr [ebx + cb_depth - vars]
    call issue_ping
    dec byte ptr [ebx + cb_depth - vars]
    # A reply that ran inside PingServer cleared F_AWAIT and left the
    # handle unread. Cancel that id so the next tick is not a 3 second wait.
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jnz ps_out
    mov ecx, [ebx + ping_ent - vars]
    test ecx, ecx
    jz ps_out
    call cancel_ping
    mov dword ptr [ebx + ping_ent - vars], 0
    jmp ps_out
ps_fin:
    call pass_finish
ps_out:
    pop ecx
    pop edi
    pop esi
    ret

# ebx = vars. The walk is done. Drop rows still marked F_AWAIT, destroy
# only that row's child on the pass page, and draw whoever answered.
# Preserves ebx.
pass_finish:
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 8
    mov dword ptr [ebp - 4], 0
    mov dword ptr [ebp - 8], 0
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz pf_pack
    mov eax, [eax + 0x194]
    mov [ebp - 8], eax
pf_pack:
    xor esi, esi
pf_pl:
    cmp esi, [ebx + count - vars]
    jge pf_counted
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jnz pf_drop
    mov eax, [ebp - 4]
    cmp eax, esi
    je pf_held
    push esi
    mov esi, edi
    mov ecx, ESIZE
    mov eax, [ebp - 4]
    imul eax, eax, ESIZE
    lea edi, [ebx + eax + tab - vars]
    cld
    rep movsb
    pop esi
pf_held:
    inc dword ptr [ebp - 4]
    jmp pf_step
pf_drop:
    mov ecx, [ebp - 8]
    test ecx, ecx
    jz pf_zero
    call bind_get
    test edx, edx
    jz pf_zero
    push eax
    push edx
    mov ecx, edx
    call cancel_ping
    mov ecx, [esp]
    call cancel_query
    pop edx
    pop eax
    cmp dword ptr [edx + 0x1f0], -1
    jne pf_zero
    mov edx, [ebp - 8]
    cmp eax, [edx + 0x190]
    jge pf_zero
    cmp eax, [edx + 0x1ac]
    jg pf_zero
    push edx
    mov edx, [edx + 0x18c]
    test edx, edx
    jz pf_pop
    push eax
    mov ecx, eax
    add ecx, ecx
    cmp dword ptr [edx + ecx * 8], 0
    pop eax
    jz pf_pop
    pop edx
    mov ecx, edx
    mov edx, eax
    mov eax, [ecx]
    push edx
    call dword ptr [eax + 0x3bc]
    jmp pf_zero
pf_pop:
    pop edx
pf_zero:
    call bind_forget_both
pf_step:
    inc esi
    jmp pf_pl
pf_counted:
    mov eax, [ebp - 4]
    mov [ebx + count - vars], eax
    mov dword ptr [ebx + inflight - vars], 0
    call rules_requeue
pf_fly:
    xor esi, esi
pf_fly_loop:
    cmp esi, [ebx + count - vars]
    jge pf_paint
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ecx, [edi + O_ENTRY]
    test ecx, ecx
    jz pf_fly2
    cmp dword ptr [ecx + 0x1f0], -1
    jne pf_fly_set
pf_fly2:
    mov ecx, [edi + O_ENTRY2]
    test ecx, ecx
    jz pf_fly_next
    cmp dword ptr [ecx + 0x1f0], -1
    je pf_fly_next
pf_fly_set:
    or dword ptr [edi + O_FLAGS], F_FLY
    mov dword ptr [ebx + inflight - vars], 1
pf_fly_next:
    inc esi
    jmp pf_fly_loop
pf_paint:
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + pass_list - vars]
    jne pf_save
    test eax, eax
    jz pf_save
    mov ecx, eax
    call rebuild_visible
pf_save:
    call save_cache
    mov byte ptr [ebx + did_save - vars], 1
    mov byte ptr [ebx + ping_gate - vars], 0
    mov dword ptr [ebx + pass_list - vars], 0
    mov dword ptr [ebx + ping_ent - vars], 0
    mov dword ptr [ebx + ping_at - vars], 0
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    ret

# esi = entry that was pinged, eax = gameserveritem. Copies the new counts
# into the saved row and onto the other page's entry. Preserves ebx, ebp, ecx.
absorb_item:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    push eax
    call base
    mov ebx, eax
    pop eax
    test eax, eax
    jz ai_out
    test esi, esi
    jz ai_out
    xor ecx, ecx
ai_loop:
    cmp ecx, [ebx + count - vars]
    jge ai_out
    imul edi, ecx, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp dword ptr [edi + O_ENTRY], esi
    je ai_hit
    cmp dword ptr [edi + O_ENTRY2], esi
    je ai_hit
    inc ecx
    jmp ai_loop
ai_hit:
    # The answer clears the wait. It is not a master-reply mark, and the
    # row tick outside this callback is what draws the row.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je ai_copy
    and dword ptr [edi + O_FLAGS], 0xffffff7f
ai_copy:
    mov edx, eax
    mov eax, [edx + 8]
    mov [edi + O_PING], eax
    mov eax, [edx + 0x94]
    mov [edi + O_PLAYERS], eax
    mov eax, [edx + 0x98]
    mov [edi + O_MAXP], eax
    mov eax, [edx + 0x9c]
    mov [edi + O_BOTS], eax
    mov al, [edx + 0xa0]
    mov [edi + O_PASS], al
    push edx
    push edi
    lea esi, [edx + 0xac]
    lea edi, [edi + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edi
    pop edx
    push edx
    push edi
    lea esi, [edx + 0x2e]
    lea edi, [edi + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edi
    pop edx
    mov ecx, [edi + O_ENTRY]
    cmp ecx, [esp + 12]
    jne ai_mirror
    mov ecx, [edi + O_ENTRY2]
ai_mirror:
    test ecx, ecx
    jz ai_tags
    cmp ecx, [esp + 12]
    je ai_tags
    push edx
    push edi
    push edx
    call ITEMCOPY
    pop edi
    pop edx
ai_tags:
    mov ecx, edx
    call parse_tags
ai_out:
    pop ecx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Ping reply. ecx is the callback object (entry + 0x18c). The server item
# is the one argument. The original body then copies that item onto the
# entry that was queried.
.globl hook_ping
hook_ping:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    mov esi, ecx
    sub esi, 0x18c
    mov eax, [esp + 24]
    call absorb_item
    pop ecx
    pop ebp
    pop edi
    pop esi
    pop ebx
    push ebp
    mov ebp, esp
    push ecx
    push esi
    jmp 0x10240355

# edi = rules-response object (entry + 0x188).
rules_finished:
    push ebx
    push esi
    push edi
    push ebp
    mov esi, edi
    sub esi, 0x188
    call base
    mov ebx, eax
    inc byte ptr [ebx + cb_depth - vars]
    xor ecx, ecx
rf_loop:
    cmp ecx, [ebx + count - vars]
    jge rf_out
    imul eax, ecx, ESIZE
    lea edx, [ebx + eax + tab - vars]
    cmp dword ptr [edx + O_ENTRY], esi
    je rf_hit
    cmp dword ptr [edx + O_ENTRY2], esi
    je rf_hit
    inc ecx
    jmp rf_loop
rf_hit:
    push edx
    mov ecx, esi
    call cancel_query
    pop edx
    test dword ptr [edx + O_FLAGS], F_FLY
    jz rf_out
    and dword ptr [edx + O_FLAGS], 0xfffffffb
    cmp dword ptr [ebx + inflight - vars], 0
    je rf_keep
    dec dword ptr [ebx + inflight - vars]
rf_keep:
    # A rules reply that never sent sv_playlist keeps the saved name.
    test dword ptr [edx + O_FLAGS], F_PL
    jnz rf_pump
    cmp byte ptr [edx + O_PL], 0
    jz rf_pump
    or dword ptr [edx + O_FLAGS], F_PL
    # The reply-end save ran before this playlist was known. One later
    # idle pump writes the table again. A ping does not clear the flag.
    # The open tab was built before this name existed, so the next tick
    # rebuilds it.
    mov byte ptr [ebx + did_save - vars], 0
    mov byte ptr [ebx + need_list - vars], 1
    push edx
    lea ecx, [edx + O_PL]
    lea edx, [edx + O_MODE]
    call match_show
    pop edx
    xor ecx, ecx
    test al, al
    setnz cl
    mov edi, edx
    mov edx, ecx
    call safe_show
rf_pump:
rf_out:
    dec byte ptr [ebx + cb_depth - vars]
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# esi = src, edi = dst, ecx = cap including the NUL. Preserves ebx.
copy_cap:
    push ebx
    xor eax, eax
    test ecx, ecx
    jz cc_out
    dec ecx
cc_loop:
    mov al, [esi]
    mov [edi], al
    test al, al
    jz cc_out
    inc esi
    inc edi
    dec ecx
    jnz cc_loop
    mov byte ptr [edi], 0
cc_out:
    pop ebx
    ret

# Remove panels created from the cache so a live reply does not duplicate them.
# ebx = vars. Preserves ebx.
drop_spawned:
    push ebx
    push esi
    push edi
    push ebp
    movzx eax, byte ptr [ebx + in_pump - vars]
    push eax
    mov byte ptr [ebx + in_pump - vars], 1
    cmp byte ptr [ebx + dropped - vars], 0
    jne ds_out
    mov byte ptr [ebx + dropped - vars], 1
    mov eax, [ebx + list - vars]
    test eax, eax
    jz ds_out
    mov ebp, [eax + 0x194]
    test ebp, ebp
    jz ds_out
    xor esi, esi
ds_loop:
    cmp esi, [ebx + count - vars]
    jge ds_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    test dword ptr [edi + O_FLAGS], F_SPAWNED
    jz ds_next
    mov ecx, ebp
    call bind_get
    test edx, edx
    jz ds_next
    mov ecx, edx
    call cancel_query
    mov ecx, ebp
    call bind_get
    mov edx, eax
    test edx, edx
    js ds_zap
    cmp edx, [ebp + 0x190]
    jge ds_zap
    cmp edx, [ebp + 0x1ac]
    jg ds_zap
    mov eax, [ebp + 0x18c]
    test eax, eax
    jz ds_zap
    mov ecx, edx
    add ecx, ecx
    cmp dword ptr [eax + ecx * 8], 0
    jz ds_zap
    mov ecx, ebp
    mov eax, [ecx]
    push edx
    call dword ptr [eax + 0x3bc]
ds_zap:
    and dword ptr [edi + O_FLAGS], 0xfffffff7
    and dword ptr [edi + O_FLAGS], 0xfffffffb
    mov ecx, ebp
    call bind_clear
ds_next:
    inc esi
    jmp ds_loop
ds_out:
    pop eax
    mov byte ptr [ebx + in_pump - vars], al
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# No-match return of the playlist ranker. edi is the id, ebx is the playlist.
# Official ids get ranks 0 through 8. Rank 0 is training, which is a solo
# tab, so a union tab with that rank sorts first on its own page. A
# remembered tab still opens.
.globl hook_rank
hook_rank:
    push edi
    lea_va eax, s_all
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jz hr_first
    push edi
    lea_va eax, s_pvp
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jnz hr_leave
hr_first:
    mov dword ptr [ebx + 0x294], 0
hr_leave:
    pop edi
    pop esi
    mov eax, ebx
    pop ebx
    mov esp, ebp
    pop ebp
    ret 0x10

# ebx = vars. eax = 1 unless the stamped delta is in [0, 30). Preserves
# ebx, esi, edi, ebp.
full_due:
    call globals
    test eax, eax
    jz fdue_yes
    cmp byte ptr [ebx + full_ok - vars], 0
    je fdue_yes
    movss xmm0, dword ptr [eax + 0xc]
    ucomiss xmm0, dword ptr [ebx + full_time - vars]
    jb fdue_yes
    movss xmm1, xmm0
    subss xmm1, dword ptr [ebx + full_time - vars]
    ucomiss xmm1, dword ptr [ebx + full_gap - vars]
    jb fdue_no
fdue_yes:
    mov eax, 1
    jmp fdue_out
fdue_no:
    xor eax, eax
fdue_out:
    ret

# ebx = vars. Mark this page's visible rows and take them off the screen.
# Widgets stay, so the ping has a callback object. Does not touch the other
# page. Preserves ebx.
blank_page:
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 12
    mov eax, [ebx + mm - vars]
    mov [ebp - 4], eax
    mov eax, [ebx + list - vars]
    mov [ebp - 8], eax
    mov dword ptr [ebp - 12], 0
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz bp_restore
    mov edx, [eax + 0x194]
    mov [ebp - 12], edx
    mov ecx, [ebx + held1 - vars]
    test ecx, ecx
    jz bp_held2
    cmp eax, [ecx + 0x3e8]
    je bp_adopt
bp_held2:
    mov ecx, [ebx + held2 - vars]
    test ecx, ecx
    jz bp_rows
    cmp eax, [ecx + 0x3e8]
    jne bp_rows
bp_adopt:
    call adopt_page
bp_rows:
    xor esi, esi
bp_loop:
    cmp esi, [ebx + count - vars]
    jge bp_hide
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + pass_list - vars]
    jne bp_bound
    # During a master callback unknown rows use the binding fallback below.
    movzx eax, byte ptr [ebx + in_list - vars]
    push eax
    call should_show
    test eax, eax
    jnz bp_mark
    # A master reply still in flight shows untagged rows. should_show
    # rejects those, and they are part of this pass when they sit here.
    cmp byte ptr [ebx + in_list - vars], 0
    je bp_clear
    test dword ptr [edi + O_FLAGS], F_PL
    jnz bp_clear
    jmp bp_bound
bp_bound:
    mov ecx, [ebp - 12]
    call bind_get
    test edx, edx
    jz bp_clear
bp_mark:
    or dword ptr [edi + O_FLAGS], F_AWAIT
    jmp bp_next
bp_clear:
    and dword ptr [edi + O_FLAGS], 0xffffff7f
bp_next:
    inc esi
    jmp bp_loop
bp_hide:
    mov ecx, [ebp - 12]
    test ecx, ecx
    jz bp_time
    mov dword ptr [ecx + 0x1c0], 0
    call hide_outside
bp_time:
    lea edx, [ebx + pass_t0 - vars]
    call stamp_now
bp_restore:
    mov eax, [ebp - 4]
    mov [ebx + mm - vars], eax
    mov eax, [ebp - 8]
    mov [ebx + list - vars], eax
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    ret

# ecx = page, ebx = vars. Blank this page and arm one ping per tick.
# Does not ask Steam. Does not call prepare, invalidate, or the list-clear
# continuations. A click inside a callback waits for the row tick to hide.
# Preserves ebx, esi, edi, ebp.
soft_ping:
    push esi
    push edi
    push ebp
    call adopt_page
    call stop_ping
    mov eax, [ebx + list - vars]
    mov [ebx + pass_list - vars], eax
    mov byte ptr [ebx + ping_gate - vars], 1
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne sping_defer
    call blank_page
    mov dword ptr [ebx + ping_at - vars], 0
    jmp sping_out
sping_defer:
    mov dword ptr [ebx + ping_at - vars], -1
sping_out:
    pop ebp
    pop edi
    pop esi
    ret
