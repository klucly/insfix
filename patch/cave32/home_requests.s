# The news panel is about to open a link. fav:// adds a Steam favorite and
# unfav:// removes one. favs:// reads the Steam list again. update:// checks
# the signed manifest. restart:// quits and asks Steam to launch the game
# again. filt://coop, filt://pvp, and filt://both remember the main-menu
# mode filter. All of them stay on the page unless the restart exits. Any
# other URL runs the original handler. thiscall, four arguments, ret 0x10.
.globl hook_url
hook_url:
    push ecx
    push esi
    push edi
    push ebx
    mov esi, [esp + 20]
    test esi, esi
    jz hu_orig
    lea_va edi, s_unfav
    call url_prefix
    test eax, eax
    jz hu_try
    mov bl, 0
    jmp hu_go
hu_try:
    mov esi, [esp + 20]
    lea_va edi, s_restart
    call url_prefix
    test eax, eax
    jz hu_upd
    call upd_restart_go
    jmp hu_done
hu_upd:
    mov esi, [esp + 20]
    lea_va edi, s_update
    call url_prefix
    test eax, eax
    jz hu_favs
    call upd_click
    jmp hu_done
hu_favs:
    mov esi, [esp + 20]
    lea_va edi, s_favs
    call url_prefix
    test eax, eax
    jz hu_filt
    call base
    mov ebx, eax
    call fav_sync
    jmp hu_done
hu_filt:
    mov esi, [esp + 20]
    lea_va edi, s_filt
    call url_prefix
    test eax, eax
    jz hu_reload
    call filt_apply
    jmp hu_done
hu_reload:
    mov esi, [esp + 20]
    lea_va edi, s_reload
    call url_prefix
    test eax, eax
    jz hu_fav
    call menu_refresh
    jmp hu_done
hu_fav:
    mov esi, [esp + 20]
    lea_va edi, s_fav
    call url_prefix
    test eax, eax
    jz hu_orig
    mov bl, 1
hu_go:
    call parse_addr
    test ecx, ecx
    jz hu_done
    call fav_apply
hu_done:
    pop ebx
    pop edi
    pop esi
    pop ecx
    xor al, al
    ret 0x10
hu_orig:
    pop ebx
    pop edi
    pop esi
    pop ecx
    push ebp
    mov ebp, esp
    sub esp, 0x10c
    jmp 0x10232799

# esi = gameserveritem. Records a server into the menu table. A server
# with no players is kept only when it is a Steam favorite. ebx = vars.
# Preserves ebx, esi, edi, ebp.
menu_note:
    push esi
    push edi
    push ebp
    mov ebp, esi
    mov eax, [ebp + 4]
    test eax, eax
    jz mn_out
    movzx edx, word ptr [ebp]
    test dx, dx
    jz mn_out
    push eax
    call menu_lookup
    pop eax
    lea_va ecx, spam_state
    push ecx
    push eax
    call spam_hit
    add esp, 8
    test eax, eax
    jnz mn_drop
    cmp dword ptr [ebp + 0x94], 0
    jg mn_keep
    mov eax, [ebp + 4]             # spam_hit returned a decision, not the IP
    push esi
    push edi
    movzx edx, word ptr [ebp]
    call fav_has
    pop edi
    pop esi
    test eax, eax
    jz mn_empty
mn_keep:
    cmp esi, -1
    jne mn_fill
    cmp dword ptr [ebx + mcount - vars], MMAX
    jge mn_out
    mov esi, [ebx + mcount - vars]
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    push edi
    xor eax, eax
mn_z:
    mov byte ptr [edi + eax], 0
    inc eax
    cmp eax, ESIZE
    jb mn_z
    pop edi
    inc dword ptr [ebx + mcount - vars]
mn_fill:
    mov ax, [ebp]
    mov [edi + O_CPORT], ax
    mov ax, [ebp + 2]
    mov [edi + O_QPORT], ax
    mov eax, [ebp + 4]
    mov [edi + O_IP], eax
    mov eax, [ebp + 8]
    mov [edi + O_PING], eax
    mov eax, [ebp + 0x94]
    mov [edi + O_PLAYERS], eax
    mov eax, [ebp + 0x98]
    mov [edi + O_MAXP], eax
    mov eax, [ebp + 0x9c]
    mov [edi + O_BOTS], eax
    mov al, [ebp + 0xa0]
    mov [edi + O_PASS], al
    push esi
    push edi
    lea esi, [ebp + 0xac]
    lea edi, [edi + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edi
    push edi
    lea esi, [ebp + 0x2e]
    lea edi, [edi + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edi
    pop esi
    push edi
    lea edi, [edi + O_MODE]
    mov ecx, ebp
    call grab_mode
    pop edi
    # A refresh publishes this row once the bit is set. The finish drops
    # rows that never got it. The first query never compacts on it.
    or dword ptr [edi + O_FLAGS], F_SEEN
    call menu_flush
    jmp mn_out
mn_empty:
mn_drop:
    cmp esi, -1
    je mn_out
    # A refresh still has the saved row. Deleting it here is what cleared
    # the page before the reply could confirm the server.
    cmp byte ptr [ebx + mq_pend - vars], 0
    jne mn_out
    call menu_remove
    call menu_flush
mn_out:
    pop ebp
    pop edi
    pop esi
    ret

# Copy one filter. esi = key, eax = value, edi = record. Preserves ebx, ebp.
menu_pair:
    push esi
    push edi
    push eax
    mov ecx, 255
    call copy_cap
    pop eax
    pop edi
    push edi
    lea edi, [edi + 0x100]
    mov esi, eax
    mov ecx, 255
    call copy_cap
    pop edi
    pop esi
    ret

# Fill the internet-list filters the browser still sends: dedicated, secure,
# and not an ignored match. The version tag is added when the game adds it.
# eax = filter count. ebx = vars. Preserves ebx, esi, edi, ebp.
menu_filters:
    push esi
    push edi
    push ebp
    lea edi, [ebx + mfilt - vars]
    xor eax, eax
    mov ecx, 512
    cld
    rep stosd
    lea edi, [ebx + mfilt - vars]
    lea_va esi, s_f_ded
    lea_va eax, s_f_one
    call menu_pair
    lea edi, [ebx + mfilt + 0x200 - vars]
    lea_va esi, s_f_sec
    lea_va eax, s_f_one
    call menu_pair
    lea edi, [ebx + mfilt + 0x400 - vars]
    lea_va esi, s_f_nor
    lea_va eax, s_f_ign
    call menu_pair
    mov ebp, 3
    lea_va ecx, 0x1072cfc8
    mov eax, [ecx]
    test eax, eax
    jz mfl_out
    call dword ptr [eax + 0x34]
    test eax, eax
    jz mfl_out
    lea_va ecx, 0x106d33b8
    mov ecx, [ecx]
    test ecx, ecx
    jz mfl_out
    mov eax, [ecx]
    test eax, eax
    jz mfl_out
    call dword ptr [eax + 0x19c]
    push eax
    lea edi, [ebx + mfilt + 0x600 - vars]
    lea_va esi, s_f_and
    mov ecx, 255
    call copy_cap
    lea edi, [ebx + mfilt + 0x700 - vars]
    mov byte ptr [edi], 0x76
    inc edi
    mov byte ptr [edi], 0x3a
    inc edi
    pop eax
    call js_utoa
    mov byte ptr [edi], 0
    mov ebp, 4
mfl_out:
    mov eax, ebp
    pop ebp
    pop edi
    pop esi
    ret

# One rules query for the next populated menu row. ebx = vars.
# Preserves ebx, esi, edi, ebp.
menu_rules_next:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne mrn_out
mrn_loop:
    mov esi, [ebx + mq_i - vars]
    cmp esi, [ebx + mcount - vars]
    jge mrn_out
    inc dword ptr [ebx + mq_i - vars]
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    cmp word ptr [edi + O_QPORT], 0
    je mrn_loop
    call steam_iface
    test eax, eax
    jz mrn_out
    lea_va edx, rules_cb
    push edx
    movzx edx, word ptr [edi + O_QPORT]
    push edx
    push dword ptr [edi + O_IP]
    call dword ptr [eax + 0x3c]
    cmp eax, -1
    je mrn_loop
    mov [ebx + mq_query - vars], eax
    mov [ebx + mq_row - vars], esi
mrn_out:
    pop ebp
    pop edi
    pop esi
    ret

# esi = key, edi = literal. eax = 1 when equal. Preserves ebx, ebp.
menu_streq:
    push esi
    push edi
    push ebx
mst_loop:
    mov al, [esi]
    mov bl, [edi]
    cmp al, bl
    jne mst_no
    test al, al
    jz mst_yes
    inc esi
    inc edi
    jmp mst_loop
mst_yes:
    mov eax, 1
    jmp mst_out
mst_no:
    xor eax, eax
mst_out:
    pop ebx
    pop edi
    pop esi
    ret

# Outermost callback return applies a cancel that arrived mid-call.
# ebx = vars. Preserves ebx, esi, edi, ebp.
menu_depth_leave:
    dec byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_depth - vars], 0
    jne mdl_out
    cmp byte ptr [ebx + mq_rel - vars], 0
    je mdl_out
    mov byte ptr [ebx + mq_rel - vars], 0
    call menu_release
mdl_out:
    ret

# thiscall ServerResponded(hRequest, iServer). ret 8.
menu_responded:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    call base
    mov ebx, eax
    inc byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne mrd_leave
    mov eax, [ebp + 8]
    cmp dword ptr [ebx + mq_handle - vars], 0
    jne mrd_have
    cmp byte ptr [ebx + mq_starting - vars], 0
    je mrd_leave
    mov [ebx + mq_handle - vars], eax
mrd_have:
    cmp eax, [ebx + mq_handle - vars]
    jne mrd_leave
    cmp byte ptr [ebx + mq_listed - vars], 0
    jne mrd_leave
    call steam_iface
    test eax, eax
    jz mrd_leave
    push dword ptr [ebp + 12]
    push dword ptr [ebp + 8]
    call dword ptr [eax + 0x1c]
    test eax, eax
    jz mrd_leave
    mov esi, eax
    call menu_note
mrd_leave:
    call menu_depth_leave
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 8

# thiscall ServerFailedToRespond(hRequest, iServer). ret 8.
menu_failed:
    ret 8

# thiscall RefreshComplete(hRequest, response). ret 8.
menu_complete:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    call base
    mov ebx, eax
    inc byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne mcp_leave
    mov eax, [ebp + 8]
    cmp dword ptr [ebx + mq_handle - vars], 0
    jne mcp_have
    cmp byte ptr [ebx + mq_starting - vars], 0
    je mcp_leave
    mov [ebx + mq_handle - vars], eax
mcp_have:
    cmp eax, [ebx + mq_handle - vars]
    jne mcp_leave
    cmp byte ptr [ebx + mq_listed - vars], 0
    jne mcp_leave
    mov byte ptr [ebx + mq_listed - vars], 1
    mov byte ptr [ebx + mq_done - vars], 1
    cmp byte ptr [ebx + mq_pend - vars], 0
    je mcp_flush
    # A reply that confirmed none of the saved servers puts that list back.
    # A reply that confirmed one drops only the saved rows it did not include.
    mov byte ptr [ebx + mq_pend - vars], 0
    cmp dword ptr [ebx + mstage_n - vars], 0
    je mcp_pack
    call menu_kept
    test eax, eax
    jnz mcp_pack
    call menu_restore
    jmp mcp_flush
mcp_pack:
    call menu_compact_seen
mcp_flush:
    call menu_flush
    mov dword ptr [ebx + mq_i - vars], 0
    call menu_rules_next
mcp_leave:
    call menu_depth_leave
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 8

# thiscall RulesResponded(key, value). ret 8.
rules_responded:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    call base
    mov ebx, eax
    inc byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne rrs_leave
    mov esi, [ebx + mq_row - vars]
    cmp esi, [ebx + mcount - vars]
    jae rrs_leave
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    mov esi, [ebp + 8]
    push edi
    lea_va edi, s_mod
    call menu_streq
    pop edi
    test eax, eax
    jz rrs_mode
    mov esi, [ebp + 12]
    xor eax, eax
rrs_dig:
    mov dl, [esi]
    cmp dl, 0x30
    jb rrs_mod
    cmp dl, 0x39
    ja rrs_mod
    lea eax, [eax + eax * 4]
    add eax, eax
    movzx edx, dl
    sub edx, 0x30
    add eax, edx
    inc esi
    jmp rrs_dig
rrs_mod:
    test eax, eax
    setnz al
    mov [edi + O_MOD], al
    jmp rrs_leave
rrs_mode:
    cmp byte ptr [edi + O_MODE], 0
    jne rrs_leave
    mov esi, [ebp + 8]
    push edi
    lea_va edi, s_gmode
    call menu_streq
    pop edi
    test eax, eax
    jz rrs_leave
    mov esi, [ebp + 12]
    push edi
    lea edi, [edi + O_MODE]
    mov ecx, 32
    call copy_cap
    pop edi
rrs_leave:
    call menu_depth_leave
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 8

# A finished or failed rules query moves on to the next populated server.
rules_advance:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    inc byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne rad_leave
    cmp dword ptr [ebx + mq_query - vars], -1
    je rad_next
    call steam_iface
    test eax, eax
    jz rad_q
    push dword ptr [ebx + mq_query - vars]
    call dword ptr [eax + 0x40]
rad_q:
    mov dword ptr [ebx + mq_query - vars], -1
rad_next:
    call menu_flush
    call menu_rules_next
rad_leave:
    call menu_depth_leave
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. eax = 1 when a server from the refresh snapshot is back in
# the menu table and this reply marked it. Preserves ebx, esi, edi, ebp.
menu_kept:
    push esi
    push edi
    push ebp
    xor ebp, ebp
mk_loop:
    cmp ebp, [ebx + mstage_n - vars]
    jge mk_no
    imul edi, ebp, ESIZE
    lea edi, [ebx + edi + mstage - vars]
    mov eax, [edi + O_IP]
    movzx edx, word ptr [edi + O_CPORT]
    call menu_lookup
    cmp esi, -1
    je mk_next
    test dword ptr [edi + O_FLAGS], F_SEEN
    jnz mk_yes
mk_next:
    inc ebp
    jmp mk_loop
mk_yes:
    mov eax, 1
    jmp mk_done
mk_no:
    xor eax, eax
mk_done:
    pop ebp
    pop edi
    pop esi
    ret

# ebx = vars. A refresh that kept at least one row drops the rows this
# answer did not include. No kept row leaves the previous table alone.
# Preserves ebx, esi, edi, ebp.
menu_compact_seen:
    push esi
    push edi
    push ebp
    xor esi, esi
mcs_any:
    cmp esi, [ebx + mcount - vars]
    jge mcs_out
    imul edi, esi, ESIZE
    test dword ptr [ebx + edi + mtab - vars + O_FLAGS], F_SEEN
    jnz mcs_pack
    inc esi
    jmp mcs_any
mcs_pack:
    xor esi, esi
    xor ebp, ebp
mcs_loop:
    cmp esi, [ebx + mcount - vars]
    jge mcs_done
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    test dword ptr [edi + O_FLAGS], F_SEEN
    jz mcs_step
    cmp ebp, esi
    je mcs_held
    push esi
    mov esi, edi
    mov ecx, ESIZE
    imul eax, ebp, ESIZE
    lea edi, [ebx + eax + mtab - vars]
    cld
    rep movsb
    pop esi
mcs_held:
    imul edi, ebp, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    and dword ptr [edi + O_FLAGS], 0xffffffef
    inc ebp
mcs_step:
    inc esi
    jmp mcs_loop
mcs_done:
    mov [ebx + mcount - vars], ebp
mcs_out:
    pop ebp
    pop edi
    pop esi
    ret

# ebx = vars. Copy the published menu table aside. A cancelled refresh
# copies it back. Preserves ebx, esi, edi, ebp.
menu_snap:
    push esi
    push edi
    push ecx
    mov eax, [ebx + mcount - vars]
    mov [ebx + mstage_n - vars], eax
    lea esi, [ebx + mtab - vars]
    lea edi, [ebx + mstage - vars]
    imul ecx, eax, ESIZE
    cld
    rep movsb
    pop ecx
    pop edi
    pop esi
    ret

# ebx = vars. Put the snapshot back over the menu table. Preserves
# ebx, esi, edi, ebp.
menu_restore:
    push esi
    push edi
    push ecx
    mov eax, [ebx + mstage_n - vars]
    mov [ebx + mcount - vars], eax
    lea esi, [ebx + mstage - vars]
    lea edi, [ebx + mtab - vars]
    imul ecx, eax, ESIZE
    cld
    rep movsb
    pop ecx
    pop edi
    pop esi
    ret

# ebx = vars. Publish an empty menu list without changing the table.
# menu_refresh does not call this. Preserves ebx, esi, edi, ebp.
menu_blank:
    push esi
    push edi
    push ebp
    call js_open
    test eax, eax
    jz mbk_out
    mov ebp, eax
    mov [ebx + js_out - vars], eax
    xor al, al
    call js_banner
    lea_va esi, s_js_tail
    call js_puts
    push dword ptr [ebx + js_out - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_out - vars], 0
mbk_out:
    pop ebp
    pop edi
    pop esi
    ret

# Ask Steam for the menu list again. Saved servers stay on the page. A reply
# that confirms one of them drops only the saved rows it did not include.
# A reply that confirms none of them, and a refused request, publish the
# previous list. Does not call menu_begin: that zeros the table and flushes
# it before Steam answers. Preserves ebx, esi, edi, ebp.
menu_refresh:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    cmp byte ptr [ebx + js_once - vars], 0
    je mrf_out
    cmp byte ptr [ebx + mq_depth - vars], 0
    jne mrf_out
    cmp byte ptr [ebx + mq_starting - vars], 0
    jne mrf_out
    cmp byte ptr [ebx + mq_pend - vars], 0
    jne mrf_out
    call menu_release
    mov byte ptr [ebx + mq_stop - vars], 0
    mov byte ptr [ebx + mq_listed - vars], 0
    call menu_snap
    xor esi, esi
mrf_clr:
    cmp esi, [ebx + mcount - vars]
    jge mrf_arm
    imul edi, esi, ESIZE
    and dword ptr [ebx + edi + mtab - vars + O_FLAGS], 0xffffffef
    inc esi
    jmp mrf_clr
mrf_arm:
    mov byte ptr [ebx + mq_pend - vars], 1
    call menu_filters
    mov esi, eax
    lea_va eax, mfilt
    mov [ebx + mfilt_base - vars], eax
    mov byte ptr [ebx + mq_starting - vars], 1
    call steam_iface
    test eax, eax
    jz mrf_fail
    lea_va edx, menu_cb
    push edx
    push esi
    lea edx, [ebx + mfilt_base - vars]
    push edx
    push 0x366a0
    call dword ptr [eax]
    mov byte ptr [ebx + mq_starting - vars], 0
    cmp dword ptr [ebx + mq_handle - vars], 0
    jne mrf_out
    test eax, eax
    jz mrf_fail
    mov [ebx + mq_handle - vars], eax
    jmp mrf_out
mrf_fail:
    mov byte ptr [ebx + mq_starting - vars], 0
    mov byte ptr [ebx + mq_pend - vars], 0
    mov byte ptr [ebx + mq_listed - vars], 1
    call menu_restore
    call menu_flush
mrf_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# First main-menu paint. One internet list, written to menu_servers.js as
# answers arrive. The browser table is not used. ebx = vars.
menu_begin:
    push esi
    push edi
    push ebp
    call steam_iface
    test eax, eax
    jz mb_out
    mov byte ptr [ebx + js_once - vars], 1
    mov byte ptr [ebx + mq_stop - vars], 0
    mov byte ptr [ebx + mq_done - vars], 0
    mov byte ptr [ebx + mq_listed - vars], 0
    mov byte ptr [ebx + mq_rel - vars], 0
    mov byte ptr [ebx + mq_depth - vars], 0
    mov byte ptr [ebx + mq_pend - vars], 0
    mov dword ptr [ebx + mcount - vars], 0
    mov dword ptr [ebx + mq_handle - vars], 0
    mov dword ptr [ebx + mq_query - vars], -1
    mov dword ptr [ebx + mq_i - vars], 0
    lea_va eax, menu_responded
    mov [ebx + menu_vtbl - vars], eax
    lea_va eax, menu_failed
    mov [ebx + menu_vtbl + 4 - vars], eax
    lea_va eax, menu_complete
    mov [ebx + menu_vtbl + 8 - vars], eax
    lea_va eax, menu_vtbl
    mov [ebx + menu_cb - vars], eax
    lea_va eax, rules_responded
    mov [ebx + rules_vtbl - vars], eax
    lea_va eax, rules_advance
    mov [ebx + rules_vtbl + 4 - vars], eax
    mov [ebx + rules_vtbl + 8 - vars], eax
    lea_va eax, rules_vtbl
    mov [ebx + rules_cb - vars], eax
    call fav_load
    call fav_seed
    call menu_filters
    mov esi, eax
    lea_va eax, mfilt
    mov [ebx + mfilt_base - vars], eax
    call menu_flush
    mov byte ptr [ebx + mq_starting - vars], 1
    call steam_iface
    test eax, eax
    jz mb_fail
    lea_va edx, menu_cb
    push edx
    push esi
    lea edx, [ebx + mfilt_base - vars]
    push edx
    push 0x366a0
    call dword ptr [eax]
    mov byte ptr [ebx + mq_starting - vars], 0
    cmp dword ptr [ebx + mq_handle - vars], 0
    jne mb_out
    test eax, eax
    jz mb_fail
    mov [ebx + mq_handle - vars], eax
    jmp mb_out
mb_fail:
    mov byte ptr [ebx + mq_starting - vars], 0
    mov byte ptr [ebx + mq_done - vars], 1
    mov byte ptr [ebx + mq_listed - vars], 1
    call menu_flush
mb_out:
    pop ebp
    pop edi
    pop esi
    ret
