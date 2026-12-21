# Replaces `test al, al; mov [esi+9], al` in ServerResponded.
# The game has already appended this row to the on-screen index. Taking
# the index back out, or hiding the row, collapses that list to one row
# painted at the default spot. Leave the game's own show/hide byte alone.
# The saved p: tags rebuild the index once the reply has finished.
# Flags from `test al, al` are what `sete` at VIS_CONT reads.
.globl hook_vis
hook_vis:
    test al, al
    mov [esi + 9], al
    jmp VIS_CONT

# edi = row, ebx = vars. eax = 1 when this tagged row should not be
# constructed. An untagged row returns 0: the rules query needs the entry.
# Official and mod are not applied here. Those bytes are 0 until the row
# exists, so they would reject every server. Preserves ebx, esi, edi, ebp.
open_reject:
    test dword ptr [edi + O_FLAGS], F_PL
    jz rej_no
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call match_show
    test eax, eax
    jz rej_yes
    call mode_fail
    test eax, eax
    jnz rej_yes
    call pass_fail
    test eax, eax
    jnz rej_yes
    call player_fail
    test eax, eax
    jnz rej_yes
rej_no:
    xor eax, eax
    ret
rej_yes:
    mov eax, 1
    ret

# ebx = vars, esi = gameserveritem. edi = row, or 0 when the table is full.
# An existing row is updated and not wiped: the other page's panel slots
# stay. Does not bind a panel and does not count the arrival. Preserves
# ebx, esi, ebp.
note_item:
    push ebp
    mov eax, [esi + 4]
    movzx edx, word ptr [esi + 2]
    call find_row
    test edi, edi
    jnz ni_fill
    cmp dword ptr [ebx + count - vars], MAXN
    jge ni_full
    mov ecx, [ebx + count - vars]
    inc dword ptr [ebx + count - vars]
    imul eax, ecx, ESIZE
    lea edi, [ebx + eax + tab - vars]
    push edi
    xor eax, eax
ni_z:
    mov byte ptr [edi + eax], 0
    inc eax
    cmp eax, ESIZE
    jb ni_z
    pop edi
ni_fill:
    mov ax, [esi]
    mov [edi + O_CPORT], ax
    mov ax, [esi + 2]
    mov [edi + O_QPORT], ax
    mov eax, [esi + 4]
    mov [edi + O_IP], eax
    mov eax, [esi + 8]
    mov [edi + O_PING], eax
    mov eax, [esi + 0x94]
    mov [edi + O_PLAYERS], eax
    mov eax, [esi + 0x98]
    mov [edi + O_MAXP], eax
    mov eax, [esi + 0x9c]
    mov [edi + O_BOTS], eax
    mov al, [esi + 0xa0]
    mov [edi + O_PASS], al
    push esi
    push edi
    lea esi, [esi + 0xac]
    lea edi, [edi + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edi
    pop esi
    push esi
    push edi
    lea esi, [esi + 0x2e]
    lea edi, [edi + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edi
    pop esi
    mov ecx, esi
    call parse_tags
    or dword ptr [edi + O_FLAGS], F_SEEN
    jmp ni_out
ni_full:
    xor edi, edi
ni_out:
    pop ebp
    ret

# ecx = gameserveritem. eax = 1 when a p: tag is present and the open
# playlist hides it. No p: tag returns 0, so the row is still built and
# the rules query can name it. Players and official are not applied: this
# path has no saved row. The g: tag is still read so custom coop is hidden
# on All of pvp. Preserves ebx, esi, edi, ebp.
tag_rejects:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 112
    test ecx, ecx
    jz tj_none
    lea edi, [ebp - 96]
    call grab_mode
    cmp byte ptr [ecx + 0xec], 0
    jz tj_none
    lea esi, [ecx + 0xec]
    lea edx, [esi + 128]
tj_tok:
    mov eax, esi
    inc eax
    cmp eax, edx
    jae tj_none
    cmp byte ptr [esi], 0
    jz tj_none
    cmp byte ptr [esi], 0x70
    jne tj_skip
    cmp byte ptr [esi + 1], 0x3a
    jne tj_skip
    add esi, 2
    cmp esi, edx
    jae tj_none
    lea edi, [ebp - 64]
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 63
    jbe tj_lim
    mov ecx, 63
tj_lim:
    call tok_copy
    cmp byte ptr [ebp - 64], 0
    jz tj_skip
    lea ecx, [ebp - 64]
    lea edx, [ebp - 96]
    call match_show
    test eax, eax
    jnz tj_none
    mov eax, 1
    jmp tj_out
tj_skip:
    cmp esi, edx
    jae tj_none
    mov al, [esi]
    test al, al
    jz tj_none
    inc esi
    cmp al, 0x2c
    jne tj_skip
    jmp tj_tok
tj_none:
    xor eax, eax
tj_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Replaces push 0x218 in ServerResponded, before the row constructor.
# Records the server from the item, then skips the constructor when the
# open filters reject a tagged row. Untagged rows are built so one rules
# query can run. A row past the table is built unless its p: tag is hidden.
# Does not show, hide, or sort. The game's esi, edi, ebx, and ebp stay.
.globl hook_alloc
hook_alloc:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    call base
    mov ebx, eax
    mov eax, [ebp]
    mov esi, [eax + 8]
    test esi, esi
    jz ha_build
    # Drop a listed address before it is recorded. Count it anyway so an
    # all-spam reply does not look empty and restore the saved list.
    lea_va ecx, spam_state
    push ecx
    mov eax, [esi + 4]
    push eax
    call spam_hit
    add esp, 8
    test eax, eax
    jnz ha_spam
    call note_item
    call ha_aim
    test edi, edi
    jz ha_cap
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz ha_new
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz ha_new
    call bind_get
    test edx, edx
    jz ha_new
    # This reply found the stand-in already on the page. Copy the live item
    # onto that widget and do not construct a second row. ITEMCOPY pops the
    # item pointer.
    push esi
    push edi
    push edx
    push esi
    mov ecx, edx
    call ITEMCOPY
    pop edx
    pop edi
    pop esi
    call capture_om
    jmp ha_skip
ha_new:
    test dword ptr [edi + O_FLAGS], F_PL
    jz ha_build
    call open_reject
    test eax, eax
    jnz ha_skip
    jmp ha_build
ha_cap:
    mov ecx, esi
    call tag_rejects
    test eax, eax
    jnz ha_skip
ha_build:
    call ha_restore
    pop ebp
    pop edi
    pop esi
    pop ebx
    push 0x218
    jmp 0x10240285
ha_spam:
    inc dword ptr [ebx + responded - vars]
    pop ebp
    pop edi
    pop esi
    pop ebx
    jmp 0x10240345
ha_skip:
    # A constructed row is counted from hook_sr. A recorded row that never
    # reaches it still arrived, so the reply is not treated as empty and the
    # cache is written once from RefreshComplete.
    test edi, edi
    jz ha_untracked
    inc dword ptr [ebx + responded - vars]
ha_untracked:
    call ha_restore
    pop ebp
    pop edi
    pop esi
    pop ebx
    jmp 0x10240345

# Point mm and list at the page that owns this reply. The page on screen
# can be the other one, and its filters must not decide which servers the
# reply builds. Preserves ebx, esi, edi, ebp.
ha_aim:
    mov byte ptr [ebx + reply_swap - vars], 0
    cmp byte ptr [ebx + state - vars], 1
    jne ha_aim_out
    mov eax, [ebx + refreshing - vars]
    test eax, eax
    jz ha_aim_out
    mov ecx, [ebx + held1 - vars]
    test ecx, ecx
    jz ha_aim_2
    cmp eax, [ecx + 0x3e8]
    je ha_aim_set
ha_aim_2:
    mov ecx, [ebx + held2 - vars]
    test ecx, ecx
    jz ha_aim_out
    cmp eax, [ecx + 0x3e8]
    jne ha_aim_out
ha_aim_set:
    cmp ecx, [ebx + mm - vars]
    jne ha_aim_do
    cmp eax, [ebx + list - vars]
    je ha_aim_out
ha_aim_do:
    mov edx, [ebx + mm - vars]
    mov [ebx + saved_mm - vars], edx
    mov edx, [ebx + list - vars]
    mov [ebx + saved_list - vars], edx
    mov [ebx + mm - vars], ecx
    mov [ebx + list - vars], eax
    mov byte ptr [ebx + reply_swap - vars], 1
ha_aim_out:
    ret

ha_restore:
    cmp byte ptr [ebx + reply_swap - vars], 0
    je ha_res_out
    mov eax, [ebx + saved_mm - vars]
    mov [ebx + mm - vars], eax
    mov eax, [ebx + saved_list - vars]
    mov [ebx + list - vars], eax
    mov byte ptr [ebx + reply_swap - vars], 0
ha_res_out:
    ret

# Called in place of the postrule call inside ServerResponded.
# ecx is the server list. ebx is the row entry, esi is the list record,
# edi is the response object, and the caller's ebp frame holds the item.
.globl hook_sr
hook_sr:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    push eax
    call base
    inc byte ptr [eax + cb_depth - vars]
    mov byte ptr [eax + in_list - vars], 1
    pop eax
    call POSTRULE
    call base
    cmp byte ptr [eax + in_spawn - vars], 0
    jne hs_leave
    mov ebx, eax
    call drop_spawned
    mov ecx, [ebp + 12]
    mov eax, [ecx + 0x200]
    movzx edx, word ptr [ecx + 0x1fe]
    call find_row
    test edi, edi
    jnz hs_have
    cmp dword ptr [ebx + count - vars], MAXN
    jge hs_cap
    mov ecx, [ebx + count - vars]
    inc dword ptr [ebx + count - vars]
    imul eax, ecx, ESIZE
    lea edi, [ebx + eax + tab - vars]
    push edi
    xor eax, eax
hs_z:
    mov byte ptr [edi + eax], 0
    inc eax
    cmp eax, ESIZE
    jb hs_z
    pop edi
hs_have:
    mov ecx, [ebp + 12]
    mov eax, [ecx + 0x200]
    mov [edi + O_IP], eax
    mov ax, [ecx + 0x1fc]
    mov [edi + O_CPORT], ax
    mov ax, [ecx + 0x1fe]
    mov [edi + O_QPORT], ax
    mov edx, ecx
    mov eax, [ebp + 8]
    mov eax, [eax]
    push eax
    mov eax, [ebp + 4]
    mov ecx, [eax + 0xc]
    pop eax
    call bind_set
    or dword ptr [edi + O_FLAGS], F_SEEN
    and dword ptr [edi + O_FLAGS], 0xfffffff7
    # A live tag overwrites the saved playlist. A reply with no p: tag
    # keeps the saved name; rules are only a fallback for that case.
    and dword ptr [edi + O_FLAGS], 0xfffffffd
    mov ecx, [ebp]
    mov ecx, [ecx + 8]
    test ecx, ecx
    jz hs_vis
    mov eax, [ecx + 8]
    mov [edi + O_PING], eax
    mov eax, [ecx + 0x94]
    mov [edi + O_PLAYERS], eax
    mov eax, [ecx + 0x98]
    mov [edi + O_MAXP], eax
    mov eax, [ecx + 0x9c]
    mov [edi + O_BOTS], eax
    mov al, [ecx + 0xa0]
    mov [edi + O_PASS], al
    push ecx
    push edi
    lea esi, [ecx + 0xac]
    lea edi, [edi + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edi
    pop ecx
    push ecx
    push edi
    lea esi, [ecx + 0x2e]
    lea edi, [edi + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edi
    pop ecx
    call parse_tags
    mov edx, [ebp + 12]
    call capture_om
hs_vis:
    inc dword ptr [ebx + responded - vars]
    # The game already showed or hid this row. Hiding it again here runs
    # inside Steam's list callback and closes the game.
    cmp byte ptr [ebx + saw_row - vars], 0
    jne hs_q
    mov byte ptr [ebx + saw_row - vars], 1
    lea eax, [ebx + s_tr_row - vars]
    call trace
hs_q:
    mov eax, edi
    sub eax, ebx
    sub eax, tab - vars
    xor edx, edx
    mov ecx, ESIZE
    div ecx
    mov esi, eax
    # An arrival during the pass stays in the pool and off this page.
    # Hiding here is inside ServerResponded, which collapses the list.
    # The next tick's rebuild leaves the row out.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je hs_q_go
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz hs_q_go
    mov ecx, [eax + 0x194]
    call bind_get
    test edx, edx
    jz hs_q_go
    or dword ptr [edi + O_FLAGS], F_AWAIT
hs_q_go:
    call enqueue
    jmp hs_leave
hs_cap:
    # Past 512 tracked rows the game's own filter stands. Hiding from this
    # callback is the path that was closing the game.
    inc dword ptr [ebx + responded - vars]
hs_leave:
    push eax
    call base
    dec byte ptr [eax + cb_depth - vars]
    pop eax
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. eax = 1 if some row already has a rules query. Preserves
# ebx, esi, edi, and ebp.
rules_busy:
    push esi
    push edi
    push ebp
    xor esi, esi
    xor eax, eax
    mov ebp, [ebx + list - vars]
    test ebp, ebp
    jz rb_nopanel
    mov ebp, [ebp + 0x194]
rb_nopanel:
rb_loop:
    cmp esi, [ebx + count - vars]
    jge rb_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    test dword ptr [edi + O_FLAGS], F_FLY
    jz rb_next
    mov ecx, [edi + O_PANEL]
    test ecx, ecx
    jz rb_slot2
    cmp ecx, ebp
    jne rb_other
    jmp rb_this
rb_slot2:
    mov ecx, [edi + O_PANEL2]
    test ecx, ecx
    jz rb_clear
    cmp ecx, ebp
    jne rb_other
rb_this:
    push ecx
    call bind_get
    test edx, edx
    jz rb_dead
    push edx
    call row_child
    pop edx
    test eax, eax
    jz rb_dead
    pop ecx
    cmp dword ptr [edx + 0x1f0], -1
    jne rb_yes
    jmp rb_next
rb_dead:
    pop ecx
    call bind_clear
rb_clear:
    and dword ptr [edi + O_FLAGS], 0xfffffffb
    jmp rb_next
rb_other:
    mov eax, 1
    jmp rb_out
rb_yes:
    mov eax, 1
rb_next:
    inc esi
    jmp rb_loop
rb_out:
    pop ebp
    pop edi
    pop esi
    ret

# Show or hide every saved row with the same rule as a live p: tag.
# A row with no playlist stays shown until some saved row has one.
# Does not rebuild the visible vector. Preserves ebx, esi, edi, ebp.
apply_saved:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    xor eax, eax
    xor ecx, ecx
as_any:
    cmp ecx, [ebx + count - vars]
    jge as_flag
    imul edx, ecx, ESIZE
    test dword ptr [ebx + edx + tab - vars + O_FLAGS], F_PL
    jz as_any_next
    mov eax, 1
    jmp as_flag
as_any_next:
    inc ecx
    jmp as_any
as_flag:
    mov cl, [ebx + in_list - vars]
    push ecx
    mov byte ptr [ebx + in_list - vars], al
    xor esi, esi
as_loop:
    cmp esi, [ebx + count - vars]
    jge as_restore
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz as_next
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz as_next
    call should_show
    xor ecx, ecx
    test al, al
    setnz cl
    mov edx, ecx
    call safe_show
as_next:
    inc esi
    jmp as_loop
as_restore:
    pop ecx
    mov byte ptr [ebx + in_list - vars], cl
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. One pass, after the master reply has finished. Preserves ebx.
# Ping is lowest at the top. If the player has already switched pages, the
# column is still forced and the list is sorted the next time it is shown.
hide_unknown:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + did_hide - vars], 0
    jne hu_out
    mov byte ptr [ebx + did_hide - vars], 1
    lea eax, [ebx + s_tr_hide - vars]
    call trace
    mov byte ptr [ebx + in_list - vars], 0
    mov ecx, [ebx + refreshing - vars]
    test ecx, ecx
    jnz hu_col
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz hu_out
hu_col:
    cmp ecx, [ebx + list - vars]
    jne hu_force
    cmp dword ptr [ebx + responded - vars], 0
    jle hu_force
    mov eax, [ebx + responded - vars]
    cmp eax, [ebx + settled - vars]
    jne hu_force
    cmp dword ptr [ecx + 0x31c], 0
    jne hu_force
    cmp byte ptr [ecx + 0x320], 0
    jne hu_force
    jmp hu_paint
hu_force:
    mov dword ptr [ecx + 0x31c], 0
    mov byte ptr [ecx + 0x320], 0
    mov eax, [ebx + list - vars]
    test eax, eax
    jz hu_out
    cmp eax, ecx
    je hu_paint
    mov dword ptr [eax + 0x31c], 0
    mov byte ptr [eax + 0x320], 0
hu_paint:
    # Drop servers the reply did not include, and build the tab on screen
    # even when that tab is not the page the reply was filling.
    call spawn_missing
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz hu_out
    call rebuild_visible
hu_out:
    pop ebp
    pop edi
    pop esi
    ret

# eax = asciz message. Overwrites insurgency/cfg/serverbrowser_trace.txt
# with that word so a crash leaves the last stage. Preserves ebx, ecx,
# esi, edi, and ebp.
trace:
    push ebx
    push ecx
    push esi
    push edi
    push ebp
    push eax
    call base
    mov ebx, eax
    lea esi, [ebx + s_trace - vars]
    call build_path
    test eax, eax
    jz tr_drop
    call write_open
    test eax, eax
    jz tr_drop
    mov ebp, eax
    pop esi
    xor ecx, ecx
tr_len:
    cmp byte ptr [esi + ecx], 0
    je tr_wr
    inc ecx
    cmp ecx, 32
    jb tr_len
tr_wr:
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push ecx
    push esi
    push ebp
    call_iat IAT_WRITE
    push ebp
    call_iat IAT_CLOSE
    jmp tr_out
tr_drop:
    pop eax
tr_out:
    pop ebp
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret
