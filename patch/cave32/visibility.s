# ecx = server list. edx = 0 shows by playlist. edx = 1 also hides a row
# whose game-filter byte is 0, so a gamemode click is not undone.
# Walks the game's item records and show/hides the live child index.
# A null child is left alone: SHOWHIDE would load it and close the game.
# No request handle, or no rows, falls back to the saved table so a failed
# master reply still shows the cache. Preserves ebx, esi, edi, ebp.
live_show:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 32
    mov [ebp - 4], ecx
    mov [ebp - 8], edx
    call base
    mov ebx, eax
    mov esi, [ebp - 4]
    test esi, esi
    jz ls_fb
    mov eax, [esi + 0x194]
    test eax, eax
    jz ls_fb
    mov [ebp - 20], eax
    cmp dword ptr [esi + 0x1d8], 0
    jz ls_fb
    cmp word ptr [esi + 0x1a8], 0
    jz ls_fb
    mov eax, [esi + 0x1a4]
    test eax, eax
    jz ls_fb
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ls_fb
    cmp dword ptr [eax + 0x1c], 0
    jz ls_fb
    mov eax, [ebp - 20]
    mov dword ptr [eax + 0x1c0], 0
    mov dword ptr [ebp - 12], 0
ls_loop:
    movzx eax, word ptr [esi + 0x1a8]
    cmp dword ptr [ebp - 12], eax
    jae ls_lay
    mov eax, [ebp - 12]
    cmp ax, word ptr [esi + 0x1b6]
    ja ls_next
    mov eax, [esi + 0x1a4]
    test eax, eax
    jz ls_next
    mov edx, [ebp - 12]
    lea ecx, [edx + edx * 2]
    lea edi, [eax + ecx * 8]
    movzx eax, word ptr [edi]
    cmp eax, [ebp - 12]
    je ls_next
    mov [ebp - 16], edi
    mov eax, [edi + 0xc]
    test eax, eax
    jle ls_next
    cmp dword ptr [ebp - 8], 0
    je ls_details
    cmp byte ptr [edi + 0x15], 0
    jne ls_details
    mov edx, 1
    jmp ls_vis
ls_details:
    push ebx
    push esi
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ls_steam_miss
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ls_steam_miss
    mov eax, [ecx]
    mov edx, [ebp - 16]
    push dword ptr [edx + 0x10]
    push dword ptr [esi + 0x1d8]
    call dword ptr [eax + 0x1c]
    pop esi
    pop ebx
    test eax, eax
    jz ls_hide
    mov ecx, eax
    call item_show
    test eax, eax
    jz ls_hide
    xor edx, edx
    jmp ls_vis
ls_steam_miss:
    pop esi
    pop ebx
ls_hide:
    mov edx, 1
ls_vis:
    mov edi, [ebp - 16]
    mov eax, [edi + 0xc]
    mov ecx, [ebp - 20]
    cmp eax, [ecx + 0x190]
    jge ls_next
    cmp eax, [ecx + 0x1ac]
    jg ls_next
    mov ecx, [ecx + 0x18c]
    test ecx, ecx
    jz ls_next
    mov edi, eax
    add edi, edi
    cmp dword ptr [ecx + edi * 8], 0
    jz ls_next
    cmp dword ptr [ecx + edi * 8 + 8], eax
    jne ls_child
    cmp dword ptr [ecx + edi * 8 + 0xc], eax
    jne ls_next
ls_child:
    mov edi, [ebp - 20]
    push edx
    push eax
    push edx
    push eax
    mov ecx, edi
    call SHOWHIDE
    pop eax
    pop edx
    test edx, edx
    jnz ls_next
    push esi
    mov esi, [ebp - 20]
    add esi, 0x1b4
    call vec_push
    pop esi
ls_next:
    inc dword ptr [ebp - 12]
    mov esi, [ebp - 4]
    jmp ls_loop
ls_lay:
    mov ecx, [ebp - 20]
    call layout_now
    jmp ls_out
ls_fb:
    call apply_all
    mov ecx, [ebp - 4]
    call rebuild_visible
ls_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = server list. Saved-table fallback when the game has no item records.
# The visible vector stores child indexes. While a master reply is still
# arriving this does not sort. An empty saved result clears the vector.
# Preserves ebx, esi, edi, ebp.
rebuild_visible:
    xor eax, eax
    jmp rv_start
# Same rebuild, but a saved result with nothing to show leaves the vector
# already built while servers were arriving.
rebuild_keep:
    mov eax, 1
rv_start:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 48
    mov [ebp - 24], eax
    mov dword ptr [ebp - 8], 0
    mov dword ptr [ebp - 28], 0
    mov dword ptr [ebp - 32], 0
    mov byte ptr [ebp - 36], 0
    mov byte ptr [ebp - 44], 0
    mov [ebp - 4], ecx
    call base
    mov ebx, eax
    mov ecx, [ebp - 4]
    test ecx, ecx
    jz rv_out
    call page_for_list
    test eax, eax
    jz rv_panel
    mov ecx, eax
    call adopt_page
rv_panel:
    mov ecx, [ebp - 4]
    mov eax, [ecx + 0x194]
    test eax, eax
    jz rv_out
    mov [ebp - 28], eax
    lea esi, [eax + 0x1b4]
    mov [ebp - 8], esi
    xor eax, eax
    xor ecx, ecx
rv_any:
    cmp ecx, [ebx + count - vars]
    jge rv_any_done
    imul edx, ecx, ESIZE
    test dword ptr [ebx + edx + tab - vars + O_FLAGS], F_PL
    jz rv_any_next
    mov eax, 1
    jmp rv_any_done
rv_any_next:
    inc ecx
    jmp rv_any
rv_any_done:
    # should_show reads in_list as "some row has a playlist". The master
    # reply flag is saved across that and restored before the column sort.
    mov cl, [ebx + in_list - vars]
    mov byte ptr [ebp - 12], cl
    mov byte ptr [ebx + in_list - vars], al
    xor ecx, ecx
    mov dword ptr [ebp - 16], 0
    mov dword ptr [ebp - 20], 0
rv_scan:
    cmp ecx, [ebx + count - vars]
    jge rv_scanned
    push ecx
    imul eax, ecx, ESIZE
    lea edi, [ebx + eax + tab - vars]
    mov ecx, [ebp - 28]
    call bind_get
    test edx, edx
    jz rv_scan_miss
    mov dword ptr [ebp - 32], 1
    call should_show
    test eax, eax
    jz rv_scan_next
    inc dword ptr [ebp - 20]
    call row_child
    test eax, eax
    jz rv_scan_next
    inc dword ptr [ebp - 16]
    jmp rv_scan_next
rv_scan_miss:
    cmp dword ptr [edi + O_PANEL], 0
    jne rv_scan_other
    cmp dword ptr [edi + O_PANEL2], 0
    je rv_scan_next
rv_scan_other:
    mov byte ptr [ebp - 36], 1
rv_scan_next:
    pop ecx
    inc ecx
    jmp rv_scan
rv_scanned:
    # This refresh owns the page. Do not leave the vector Steam just filled.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je rv_decide
    mov eax, [ebp - 4]
    cmp eax, [ebx + pass_list - vars]
    je rv_fill
rv_decide:
    # A Multiplayer page has its own list panel. Row handles saved for Coop
    # are indexes into that other panel. Build widgets on this panel instead
    # of copying those indexes. The list being refreshed keeps the rows Steam
    # is still delivering.
    cmp dword ptr [ebp - 32], 0
    jne rv_owned
    cmp byte ptr [ebp - 36], 0
    je rv_owned
    cmp byte ptr [ebp - 44], 0
    jne rv_foreign_leave
    cmp byte ptr [ebx + state - vars], 1
    jne rv_foreign_spawn
    mov eax, [ebp - 4]
    cmp eax, [ebx + refreshing - vars]
    jne rv_foreign_spawn
    # A reply that already has rows on screen keeps them. An empty list is
    # the reopen after the clear: build the saved servers the reply has
    # not reconfirmed. The other page's widgets are what made this look
    # like a foreign list.
    cmp dword ptr [ebx + responded - vars], 0
    jle rv_foreign_spawn
    mov eax, [ebp - 8]
    cmp dword ptr [eax + 0xc], 0
    jg rv_foreign_leave
rv_foreign_spawn:
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne rv_foreign_leave
    cmp dword ptr [ebx + count - vars], 0
    jle rv_foreign_leave
    mov byte ptr [ebp - 44], 1
    call clear_page_slots
    call spawn_missing
    mov dword ptr [ebp - 32], 0
    mov byte ptr [ebp - 36], 0
    mov dword ptr [ebp - 16], 0
    mov dword ptr [ebp - 20], 0
    xor ecx, ecx
    jmp rv_scan
rv_foreign_leave:
    # Steam is still delivering this page and no saved row is bound to it.
    # Leave that vector alone. The arrival pass tries again on the next one.
    mov byte ptr [ebx + arrival_kept - vars], 1
    mov al, [ebp - 12]
    mov byte ptr [ebx + in_list - vars], al
    jmp rv_pop
rv_owned:
    # During the reply, a row we want whose widget is not ready stays out of
    # this rebuild. Cutting a list that already has rows would drop one
    # until the reply ends. An empty list has nothing to drop, so the rows
    # that are ready go back on it.
    cmp byte ptr [ebx + state - vars], 1
    jne rv_bound
    mov eax, [ebp - 20]
    cmp eax, [ebp - 16]
    je rv_bound
    mov eax, [ebp - 8]
    cmp dword ptr [eax + 0xc], 0
    jg rv_foreign_leave
rv_bound:
    cmp dword ptr [ebp - 16], 0
    jg rv_fill
    # A tab with no saved rows is an empty list. Rows we wanted to show,
    # but whose child index no longer resolves, stay on the game's list.
    # The end of a reply also keeps that list when no saved row resolves,
    # because the arrival pass already dropped other playlists.
    cmp dword ptr [ebp - 20], 0
    jg rv_sort
    cmp dword ptr [ebp - 24], 0
    jne rv_sort
    mov esi, [ebp - 8]
    mov dword ptr [esi + 0xc], 0
    jmp rv_sort
rv_fill:
    mov esi, [ebp - 8]
    mov dword ptr [esi + 0xc], 0
    xor ecx, ecx
rv_add:
    cmp ecx, [ebx + count - vars]
    jge rv_sort
    push ecx
    imul eax, ecx, ESIZE
    lea edi, [ebx + eax + tab - vars]
    mov ecx, [ebp - 28]
    call bind_get
    test edx, edx
    jz rv_next
    mov [ebp - 40], eax
    call should_show
    test eax, eax
    jz rv_next
    # Hide only rows this pass has not heard from, and only on its page.
    # The other page shares this rebuild and does not look at the bit.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je rv_child
    mov eax, [ebp - 4]
    cmp eax, [ebx + pass_list - vars]
    jne rv_child
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jnz rv_next
rv_child:
    call row_child
    test eax, eax
    jz rv_next
    mov eax, [ebp - 40]
    mov esi, [ebp - 8]
    call vec_push
rv_next:
    pop ecx
    inc ecx
    jmp rv_add
rv_sort:
    mov al, [ebp - 12]
    mov byte ptr [ebx + in_list - vars], al
    test al, al
    jnz rv_out
    cmp byte ptr [ebx + no_sort - vars], 0
    jne rv_out
    # Item records reuse child indexes that now belong to the shared rows.
    # Order the indexes already in this page's visible list. The game sort
    # is not called: it clears that list and rebuilds it from the items.
rv_insert:
    mov ecx, [ebp - 4]
    call order_saved
rv_out:
    mov ecx, [ebp - 8]
    test ecx, ecx
    jz rv_pop
    sub ecx, 0x1b4
    push ecx
    call clear_pinned
    pop ecx
    push ecx
    call hide_outside
    pop ecx
    # settle_fill lays out on a timer. Every other rebuild lays out now.
    # The status line is written after that, from the vector just built.
    # The call at the start of RefreshComplete still sees the old rows.
    cmp byte ptr [ebx + no_lay - vars], 0
    jne rv_status
    call layout_now
rv_status:
    mov ecx, [ebp - 4]
    call POSTRULE
rv_pop:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = panel. Deselect a row that this rebuild is about to drop. The selected
# row is 56px tall and its layout file puts it at ypos 0. Left visible outside
# the index, it paints over the first servers of the new tab. SetSelected
# reloads that file and shows the row, so this has to run before hide_outside.
# The child pointer comes from this panel's own slots. Preserves ebx, esi, edi, ebp.
clear_pinned:
    push ebx
    push esi
    push edi
    push ebp
    mov esi, ecx
    test esi, esi
    jz pin_out
    mov eax, [esi + 0x18c]
    test eax, eax
    jz pin_out
    xor edi, edi
pin_loop:
    cmp edi, [esi + 0x190]
    jge pin_out
    cmp edi, [esi + 0x1ac]
    jg pin_out
    mov eax, [esi + 0x18c]
    mov ecx, edi
    add ecx, ecx
    mov ecx, [eax + ecx * 8]
    test ecx, ecx
    jz pin_next
    push ecx
    lea_va eax, 0x1058b4c0
    pop ecx
    cmp [ecx], eax
    jne pin_next
    cmp byte ptr [ecx + 0x1c8], 0
    je pin_next
    mov edx, [esi + 0x1b4]
    test edx, edx
    jz pin_drop
    xor eax, eax
    mov ebx, [esi + 0x1c0]
pin_scan:
    cmp eax, ebx
    jge pin_drop
    cmp edi, [edx + eax * 4]
    je pin_next
    inc eax
    jmp pin_scan
pin_drop:
    push 0
    call SETSEL
    push 0
    lea ecx, [esi + 0x1d0]
    call SETPH
pin_next:
    inc edi
    jmp pin_loop
pin_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = panel. A child in the visible vector is shown. Any other child is
# hidden, including child index 0. That index is a real row when it is the
# first one added. SHOWHIDE passes its flag straight to SetVisible, and 1 is visible.
# Passing 0 for a playlist row hides it; layout then skips hidden rows and
# the scroll area collapses, which is the list vanishing at the end of a
# refresh. A stale hide byte is cleared when the mode, password, and player
# checks all pass. A row that still fails one of those stays hidden.
# The game stores its decision in the item record: 0 means show.
# Preserves ebx, esi, edi, ebp.
hide_outside:
    push ebx
    push esi
    push edi
    push ebp
    test ecx, ecx
    jz ho_out
    mov esi, ecx
    mov eax, [esi + 0x18c]
    test eax, eax
    jz ho_out
    call base
    mov ebx, [eax + list - vars]
    test ebx, ebx
    jz ho_nolist
    cmp esi, [ebx + 0x194]
    je ho_indexed
ho_nolist:
    xor ebx, ebx
ho_indexed:
    xor edi, edi
ho_loop:
    cmp edi, [esi + 0x190]
    jge ho_out
    cmp edi, [esi + 0x1ac]
    jg ho_out
    mov eax, [esi + 0x18c]
    mov ecx, edi
    add ecx, ecx
    cmp dword ptr [eax + ecx * 8], 0
    jz ho_next
    mov edx, [esi + 0x1b4]
    test edx, edx
    jz ho_hide
    xor ecx, ecx
    mov eax, [esi + 0x1c0]
ho_scan:
    cmp ecx, eax
    jge ho_hide
    cmp edi, [edx + ecx * 4]
    je ho_member
    inc ecx
    jmp ho_scan
ho_member:
    mov eax, 1
    test ebx, ebx
    jz ho_do
    mov ecx, [ebx + 0x1a4]
    test ecx, ecx
    jz ho_do
    xor edx, edx
ho_rec:
    movzx eax, word ptr [ebx + 0x1a8]
    cmp edx, eax
    jae ho_show
    mov eax, [ebx + 0x1a4]
    mov ecx, edx
    lea ecx, [ecx + ecx * 2]
    lea eax, [eax + ecx * 8]
    movzx ecx, word ptr [eax]
    cmp ecx, edx
    je ho_rec_next
    cmp edi, [eax + 0xc]
    jne ho_rec_next
    cmp byte ptr [eax + 0x15], 0
    je ho_show
    # eax = item, edi = child index, ebx = list. find_by_handle needs the
    # child index in eax and vars in ebx, and it overwrites edi with the row.
    push eax
    push edi
    push ebx
    call base
    mov ebx, eax
    mov eax, [esp + 4]
    call find_by_handle
    test edi, edi
    jz ho_pf_hide
    call mode_fail
    test eax, eax
    jnz ho_pf_hide
    call pass_fail
    test eax, eax
    jnz ho_pf_hide
    call om_fail
    test eax, eax
    jnz ho_pf_hide
    call player_fail
    test eax, eax
    jnz ho_pf_hide
    call pf_bit
    test eax, eax
    jz ho_pf_clear
    test dword ptr [edi + O_FLAGS], eax
    jz ho_pf_clear
    not eax
    and dword ptr [edi + O_FLAGS], eax
ho_pf_clear:
    mov ecx, [esp + 8]
    mov byte ptr [ecx + 0x15], 0
    pop ebx
    pop edi
    pop eax
    jmp ho_show
ho_pf_hide:
    pop ebx
    pop edi
    pop eax
    jmp ho_hide
ho_rec_next:
    inc edx
    jmp ho_rec
ho_show:
    mov eax, 1
    jmp ho_do
ho_hide:
    xor eax, eax
ho_do:
    push ebx
    push edi
    mov ecx, esi
    push eax
    push edi
    call SHOWHIDE
    pop edi
    pop ebx
ho_next:
    inc edi
    jmp ho_loop
ho_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = list. ebx = vars. The game sort inserts every server, in the right
# order. Keep that order and drop rows the open playlist does not show.
# Preserves ebx, esi, edi, ebp.
keep_shown:
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 16
    mov eax, [ecx + 0x194]
    test eax, eax
    jz ks_out
    mov [ebp - 16], eax
    lea esi, [eax + 0x1b4]
    movzx eax, byte ptr [ebx + in_list - vars]
    mov [ebp - 12], eax
    xor eax, eax
    xor ecx, ecx
ks_any:
    cmp ecx, [ebx + count - vars]
    jge ks_flag
    imul edx, ecx, ESIZE
    test dword ptr [ebx + edx + tab - vars + O_FLAGS], F_PL
    jz ks_any_next
    mov eax, 1
    jmp ks_flag
ks_any_next:
    inc ecx
    jmp ks_any
ks_flag:
    mov byte ptr [ebx + in_list - vars], al
    mov dword ptr [ebp - 4], 0
    mov dword ptr [ebp - 8], 0
ks_loop:
    mov eax, [ebp - 8]
    cmp eax, [esi + 0xc]
    jge ks_done
    mov ecx, [esi]
    test ecx, ecx
    jz ks_done
    mov eax, [ecx + eax * 4]
    push eax
    call find_by_handle
    test edi, edi
    jz ks_drop
    call should_show
    test eax, eax
    jz ks_drop
    pop eax
    mov ecx, [esi]
    mov edx, [ebp - 4]
    mov [ecx + edx * 4], eax
    inc dword ptr [ebp - 4]
    inc dword ptr [ebp - 8]
    jmp ks_loop
ks_drop:
    pop eax
    inc dword ptr [ebp - 8]
    jmp ks_loop
ks_done:
    mov eax, [ebp - 4]
    mov [esi + 0xc], eax
    mov eax, [ebp - 12]
    mov byte ptr [ebx + in_list - vars], al
ks_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    ret

# ecx = list. eax = 1 when every visible child index belongs to an item
# record. An empty vector does not. Preserves ebx, esi, edi, ebp, ecx.
items_visible:
    push ebx
    push esi
    push edi
    push ebp
    mov esi, ecx
    mov eax, [esi + 0x194]
    test eax, eax
    jz iv_no
    mov ebx, [eax + 0x1b4]
    test ebx, ebx
    jz iv_no
    mov edi, [eax + 0x1c0]
    test edi, edi
    jz iv_no
    cmp word ptr [esi + 0x1a8], 0
    je iv_no
    cmp dword ptr [esi + 0x1a4], 0
    je iv_no
    xor ebp, ebp
iv_v:
    cmp ebp, edi
    jge iv_yes
    mov ecx, [ebx + ebp * 4]
    push ecx
    xor edx, edx
iv_i:
    movzx eax, word ptr [esi + 0x1a8]
    cmp edx, eax
    jge iv_miss
    mov eax, edx
    lea eax, [eax + eax * 2]
    shl eax, 3
    add eax, [esi + 0x1a4]
    mov ecx, [esp]
    cmp ecx, [eax + 0xc]
    je iv_hit
    inc edx
    jmp iv_i
iv_hit:
    pop ecx
    inc ebp
    jmp iv_v
iv_miss:
    pop ecx
iv_no:
    xor eax, eax
    jmp iv_out
iv_yes:
    mov eax, 1
iv_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = list. Orders the visible rows with the game's column comparators.
# The compared fields are the ones already stored on the saved row. This
# does not add or remove, and it does not clear the visible count. A master
# reply stays in arrival order unless the arrival pass set sort_force.
# The game sort is not called. Preserves ebx, esi, edi, ebp.
order_saved:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 24
    mov [ebp - 4], ecx
    call base
    mov ebx, eax
    cmp byte ptr [ebx + sort_force - vars], 0
    jne os_go
    cmp byte ptr [ebx + state - vars], 1
    je os_out
os_go:
    mov ecx, [ebp - 4]
    test ecx, ecx
    jz os_out
    mov eax, [ecx + 0x194]
    test eax, eax
    jz os_out
    mov [ebp - 8], eax
    mov ecx, [eax + 0x1c0]
    cmp ecx, 2
    jl os_out
    cmp ecx, MAXN
    jle os_n
    mov ecx, MAXN
os_n:
    mov [ebp - 12], ecx
    mov eax, [ebp - 8]
    mov eax, [eax + 0x1b4]
    test eax, eax
    jz os_out
    mov [ebp - 16], eax
    mov dword ptr [ebp - 20], 0
os_fill:
    mov eax, [ebp - 20]
    cmp eax, [ebp - 12]
    jge os_sort
    mov ecx, [ebp - 16]
    mov ecx, [ecx + eax * 4]
    mov [ebp - 24], ecx
    lea_va edi, sortbuf
    imul eax, eax, 24
    add edi, eax
    mov eax, [ebp - 24]
    mov [edi], eax
    mov ecx, [ebp - 8]
    push edi
    call find_on_panel
    mov eax, edi
    pop edi
    call fill_keys
    inc dword ptr [ebp - 20]
    jmp os_fill
os_sort:
    mov ecx, [ebp - 4]
    mov eax, [ecx + 0x31c]
    cmp eax, 4
    jbe os_col
    xor eax, eax
os_col:
    add eax, eax
    cmp byte ptr [ecx + 0x320], 0
    jz os_cmp
    inc eax
os_cmp:
    lea_va edx, 0x10650d20
    mov eax, [edx + eax * 4]
    test eax, eax
    jz os_out
    push eax
    push 24
    push dword ptr [ebp - 12]
    lea_va eax, sortbuf
    push eax
    call QSORT
    add esp, 16
    mov eax, [ebp - 8]
    mov ecx, [eax + 0x1c0]
    cmp ecx, [ebp - 12]
    jl os_out
    mov edi, [eax + 0x1b4]
    test edi, edi
    jz os_out
    xor ecx, ecx
os_write:
    cmp ecx, [ebp - 12]
    jge os_out
    lea_va edx, sortbuf
    imul eax, ecx, 24
    mov eax, [edx + eax]
    mov [edi + ecx * 4], eax
    inc ecx
    jmp os_write
os_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Column header. During the master reply, skip it: that walk froze the menu.
# The header has already stored the column and the direction. The rows
# already on screen are ordered with the game's column comparison.
# The game sort is not called: it would rebuild this list from item records.
# Preserves ebx, esi, edi, ebp.
.globl hook_sort
hook_sort:
    push ebx
    push esi
    push edi
    push ebp
    mov esi, ecx
    call base
    mov ebx, eax
    cmp byte ptr [ebx + state - vars], 1
    je so_idle
so_saved:
    mov ecx, esi
    call page_for_list
    mov edi, eax
    test edi, edi
    jz so_nosave
    mov ecx, edi
    call adopt_page
so_nosave:
    mov eax, [esi + 0x194]
    test eax, eax
    jz so_idle
    cmp dword ptr [eax + 0x1c0], 1
    jg so_order
    test edi, edi
    jz so_idle
    mov ecx, esi
    call rebuild_visible
    jmp so_idle
so_order:
    mov ecx, esi
    call order_saved
    mov ecx, [esi + 0x194]
    call clear_pinned
    mov ecx, [esi + 0x194]
    call hide_outside
    mov ecx, [esi + 0x194]
    call layout_now
    mov ecx, esi
    call POSTRULE
so_idle:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = gameserveritem. eax = 1 when this item belongs on the selected
# playlist. ebx = vars. A missing p: tag stays visible until some saved row
# has a playlist. Preserves ebx, esi, edi, ebp.
item_show:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 112
    test ecx, ecx
    jz is_yes
    lea edi, [ebp - 96]
    call grab_mode
    cmp byte ptr [ecx + 0xec], 0
    jz is_missing
    lea esi, [ecx + 0xec]
    lea edx, [esi + 128]
is_tok:
    mov eax, esi
    inc eax
    cmp eax, edx
    jae is_missing
    cmp byte ptr [esi], 0
    jz is_missing
    cmp byte ptr [esi], 0x70
    jne is_skip
    cmp byte ptr [esi + 1], 0x3a
    jne is_skip
    add esi, 2
    cmp esi, edx
    jae is_missing
    lea edi, [ebp - 64]
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 63
    jbe is_plim
    mov ecx, 63
is_plim:
    call tok_copy
    cmp byte ptr [ebp - 64], 0
    jz is_skip
    lea ecx, [ebp - 64]
    lea edx, [ebp - 96]
    call match_show
    jmp is_out
is_skip:
    cmp esi, edx
    jae is_missing
    mov al, [esi]
    test al, al
    jz is_missing
    inc esi
    cmp al, 0x2c
    jne is_skip
    jmp is_tok
is_missing:
    xor ecx, ecx
is_scan:
    cmp ecx, [ebx + count - vars]
    jge is_yes
    imul eax, ecx, ESIZE
    test dword ptr [ebx + eax + tab - vars + O_FLAGS], F_PL
    jnz is_no
    inc ecx
    jmp is_scan
is_yes:
    mov eax, 1
    jmp is_out
is_no:
    xor eax, eax
is_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret
