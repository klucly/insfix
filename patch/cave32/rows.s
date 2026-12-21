# ecx = gameserveritem, edi = row. Copies p: into the playlist and g: into
# the mode. A tag matches only at the start of a comma-separated token, so
# cp:123 is not a playlist. Tags with no p: leave a saved playlist in place.
# Preserves ebx, edi, and ebp.
parse_tags:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 8
    mov [ebp - 4], ecx
    mov dword ptr [ebp - 8], 0
    test ecx, ecx
    jz pt_out
    cmp byte ptr [ecx + 0xec], 0
    jz pt_out
    lea esi, [ecx + 0xec]
    lea edx, [esi + 128]
pt_tok:
    mov eax, esi
    inc eax
    cmp eax, edx
    jae pt_done
    cmp byte ptr [esi], 0
    jz pt_done
    cmp byte ptr [esi], 0x70
    jne pt_try_g
    cmp byte ptr [esi + 1], 0x3a
    jne pt_skip
    add esi, 2
    cmp esi, edx
    jae pt_done
    mov edi, [ebp + 4]
    lea edi, [edi + O_PL]
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 63
    jbe pt_plim
    mov ecx, 63
pt_plim:
    call tok_copy
    mov edi, [ebp + 4]
    cmp byte ptr [edi + O_PL], 0
    jz pt_between
    or dword ptr [edi + O_FLAGS], F_PL
    jmp pt_between
pt_try_g:
    cmp byte ptr [esi], 0x67
    jne pt_skip
    cmp byte ptr [esi + 1], 0x3a
    jne pt_skip
    add esi, 2
    cmp esi, edx
    jae pt_done
    mov edi, [ebp + 4]
    lea edi, [edi + O_MODE]
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 31
    jbe pt_mlim
    mov ecx, 31
pt_mlim:
    call tok_copy
    mov byte ptr [ebp - 8], 1
    jmp pt_between
pt_skip:
    cmp esi, edx
    jae pt_done
    mov al, [esi]
    test al, al
    jz pt_done
    inc esi
    cmp al, 0x2c
    jne pt_skip
    jmp pt_tok
pt_between:
    cmp byte ptr [esi], 0
    jz pt_done
    cmp byte ptr [esi], 0x2c
    je pt_comma
pt_find:
    cmp esi, edx
    jae pt_done
    mov al, [esi]
    test al, al
    jz pt_done
    inc esi
    cmp al, 0x2c
    jne pt_find
pt_comma:
    cmp esi, edx
    jae pt_done
    inc esi
    jmp pt_tok
pt_done:
    cmp byte ptr [ebp - 8], 0
    jne pt_out
    mov edi, [ebp + 4]
    mov byte ptr [edi + O_MODE], 0
pt_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edx = fake gameserveritem, edi = row. Writes g:mode,p:playlist into the
# tag field so a restored row paints its mode. pure:0 is appended when the
# saved mod bit is set, so the other page's copy paints mods enabled.
# Preserves ebx, edx, edi, ebp.
write_tags:
    push ebx
    push esi
    push eax
    lea eax, [edx + 0xec]
    mov byte ptr [eax], 0
    cmp byte ptr [edi + O_MODE], 0
    jz wt_pl
    mov byte ptr [eax], 0x67
    mov byte ptr [eax + 1], 0x3a
    add eax, 2
    lea esi, [edi + O_MODE]
    mov ecx, 31
wt_m:
    mov bl, [esi]
    test bl, bl
    jz wt_sep
    mov [eax], bl
    inc esi
    inc eax
    dec ecx
    jnz wt_m
wt_sep:
    cmp byte ptr [edi + O_PL], 0
    jz wt_z
    mov byte ptr [eax], 0x2c
    inc eax
wt_pl:
    cmp byte ptr [edi + O_PL], 0
    jz wt_z
    mov byte ptr [eax], 0x70
    mov byte ptr [eax + 1], 0x3a
    add eax, 2
    lea esi, [edi + O_PL]
    mov ecx, 63
wt_p:
    mov bl, [esi]
    test bl, bl
    jz wt_z
    mov [eax], bl
    inc esi
    inc eax
    dec ecx
    jnz wt_p
wt_z:
    cmp byte ptr [edi + O_MOD], 0
    jz wt_end
    lea ecx, [edx + 0xec]
    cmp eax, ecx
    je wt_pure
    mov byte ptr [eax], 0x2c
    inc eax
wt_pure:
    lea_va esi, s_pure0
wt_pc:
    mov bl, [esi]
    test bl, bl
    jz wt_end
    mov [eax], bl
    inc esi
    inc eax
    jmp wt_pc
wt_end:
    mov byte ptr [eax], 0
    pop eax
    pop esi
    pop ebx
    ret

# edi = row. eax = child panel, or 0. Preserves ebx, esi, edi, ebp.
# The child is the one on the current list. Index 0 is a real child.
row_child:
    push esi
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz rc_no
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz rc_no
    test eax, eax
    js rc_no
    mov esi, [ebx + list - vars]
    mov esi, [esi + 0x194]
    cmp eax, [esi + 0x190]
    jge rc_no
    cmp eax, [esi + 0x1ac]
    jg rc_no
    mov ecx, [esi + 0x18c]
    test ecx, ecx
    jz rc_no
    mov edx, eax
    add edx, edx
    mov eax, [ecx + edx * 8]
    test eax, eax
    jz rc_dead
    push eax
    lea_va ecx, 0x1058b4c0
    pop eax
    cmp [eax], ecx
    je rc_out
rc_dead:
    # The index is in range but the child is gone. Drop the binding so a
    # later spawn can build a new one. The other page is not touched.
    mov ecx, esi
    call bind_clear
rc_no:
    xor eax, eax
rc_out:
    pop esi
    ret

# eax = child index. edi = row or 0. The panel is the current list's.
# Both pages reuse the same indexes, so the other page's slot does not match.
# Preserves eax, ebx, esi, ebp, ecx.
find_by_handle:
    push esi
    push ecx
    mov esi, eax
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz fh_no
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz fh_no
    xor edx, edx
fh_loop:
    cmp edx, [ebx + count - vars]
    jge fh_no
    imul edi, edx, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp ecx, [edi + O_PANEL]
    jne fh_slot2
    cmp dword ptr [edi + O_HANDLE], esi
    je fh_yes
fh_slot2:
    cmp ecx, [edi + O_PANEL2]
    jne fh_next
    cmp dword ptr [edi + O_HANDLE2], esi
    je fh_yes
fh_next:
    inc edx
    jmp fh_loop
fh_no:
    xor edi, edi
fh_yes:
    pop ecx
    pop esi
    ret

# eax = child index, ecx = panel. edi = row or 0.
# The panel is the list being sorted, which is not always vars.list.
# Preserves eax, ebx, esi, ebp, ecx, edx.
find_on_panel:
    push esi
    push ecx
    push edx
    mov esi, eax
    test ecx, ecx
    jz fop_no
    xor edx, edx
fop_loop:
    cmp edx, [ebx + count - vars]
    jge fop_no
    imul edi, edx, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp ecx, [edi + O_PANEL]
    jne fop_2
    cmp dword ptr [edi + O_HANDLE], esi
    je fop_yes
fop_2:
    cmp ecx, [edi + O_PANEL2]
    jne fop_next
    cmp dword ptr [edi + O_HANDLE2], esi
    je fop_yes
fop_next:
    inc edx
    jmp fop_loop
fop_no:
    xor edi, edi
fop_yes:
    pop edx
    pop ecx
    pop esi
    ret

# ebx = vars. eax = the player-fail bit for the open page, or 0.
# Preserves ebx, esi, edi, ebp, ecx.
pf_bit:
    push ecx
    mov ecx, [ebx + mm - vars]
    test ecx, ecx
    jz pfb_none
    mov eax, [ecx + 0x404]
    cmp eax, 1
    je pfb_1
    cmp eax, 2
    je pfb_2
pfb_none:
    xor eax, eax
    jmp pfb_out
pfb_1:
    mov eax, F_PF1
    jmp pfb_out
pfb_2:
    mov eax, F_PF2
pfb_out:
    pop ecx
    ret

# edi = row, ebx = vars. eax = 1 when this page's player range rejects the
# row. Humans are players minus bots, floored at 0, matching the game's
# own check. No key object means the range is not applied. The names are
# copies here: the game's string addresses move when the DLL is rebased.
# Preserves ebx, esi, edi, ebp.
player_fail:
    push ebx
    push esi
    push edi
    push ebp
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz plf_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz plf_ok
    push 0
    lea_va eax, s_minp
    push eax
    call KV_INT
    push eax
    push dword ptr [edi + O_BOTS]
    push dword ptr [edi + O_PLAYERS]
    call browser_humans
    add esp, 8
    pop edx
    cmp eax, edx
    jl plf_bad
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz plf_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz plf_ok
    push 0x31
    lea_va eax, s_maxp
    push eax
    call KV_INT
    push eax
    push dword ptr [edi + O_BOTS]
    push dword ptr [edi + O_PLAYERS]
    call browser_humans
    add esp, 8
    pop edx
    cmp eax, edx
    jg plf_bad
plf_ok:
    xor eax, eax
    jmp plf_out
plf_bad:
    mov eax, 1
plf_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, ebx = vars. eax = 1 when the open page's mode list rejects the
# row. An empty mode is not a rejection. No modes key is not a rejection.
# A named playlist hides a mode that is missing or set to 0. Custom shows
# a mode that is missing. Preserves ebx, esi, edi, ebp.
mode_fail:
    push ebx
    push esi
    push edi
    push ebp
    cmp byte ptr [edi + O_MODE], 0
    je mf_ok
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz mf_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz mf_ok
    mov esi, ecx
    push edi
    push 0
    lea_va eax, s_modes
    push eax
    call FINDKEY
    test eax, eax
    jz mf_popok
    push eax
    push 0
    lea_va eax, s_excl
    push eax
    mov ecx, esi
    call KV_INT
    test eax, eax
    setz al
    movzx edx, al
    mov eax, [esp + 4]
    add eax, O_MODE
    push edx
    push eax
    mov ecx, [esp + 8]
    call KV_INT
    test eax, eax
    jz mf_popbad
    add esp, 8
    jmp mf_ok
mf_popbad:
    add esp, 8
    mov eax, 1
    jmp mf_out
mf_popok:
    pop edi
mf_ok:
    xor eax, eax
mf_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, ebx = vars. eax = 1 when passworded servers are hidden and this
# row has a password. A missing key hides them, matching the game. Preserves
# ebx, esi, edi, ebp.
pass_fail:
    push ebx
    push esi
    push edi
    push ebp
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz pw_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz pw_ok
    push 0
    lea_va eax, s_pw
    push eax
    call KV_INT
    test eax, eax
    jnz pw_ok
    cmp byte ptr [edi + O_PASS], 0
    je pw_ok
    mov eax, 1
    jmp pw_out
pw_ok:
    xor eax, eax
pw_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, edx = entry. Copies official and mod_support from the keyvalues
# the row copy just wrote. A missing key stores 0. Preserves ebx, esi, edi,
# ebp, and edx.
capture_om:
    push ebx
    push esi
    push edi
    push ebp
    push edx
    test edx, edx
    jz com_out
    mov ecx, [edx + 0x1d0]
    test ecx, ecx
    jz com_out
    push 0
    lea_va eax, s_official
    push eax
    call KV_INT
    test eax, eax
    setnz al
    mov [edi + O_OFFICIAL], al
    mov edx, [esp]
    mov ecx, [edx + 0x1d0]
    test ecx, ecx
    jz com_out
    push 0
    lea_va eax, s_mod
    push eax
    call KV_INT
    test eax, eax
    setnz al
    mov [edi + O_MOD], al
com_out:
    pop edx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, ebx = vars. eax = 1 when the official or mod filter rejects the
# row. A missing key, or a value at or below -1, does not reject. Zero shows
# only the false servers. Any other value shows only the true ones. This does
# not set a player-fail bit. Preserves ebx, esi, edi, ebp.
om_fail:
    push ebx
    push esi
    push edi
    push ebp
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz om_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz om_ok
    mov esi, ecx
    push -1
    lea_va eax, s_official
    push eax
    call KV_INT
    movzx edx, byte ptr [edi + O_OFFICIAL]
    push edx
    push eax
    call browser_flag_rejects
    add esp, 8
    test eax, eax
    jnz om_out
    mov ecx, esi
    push -1
    lea_va eax, s_mod
    push eax
    call KV_INT
    movzx edx, byte ptr [edi + O_MOD]
    push edx
    push eax
    call browser_flag_rejects
    add esp, 8
    test eax, eax
    jnz om_out
om_ok:
    xor eax, eax
om_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, ebx = vars. Stack argument: hide rows with unknown playlists.
# eax = 1 to show. A row with no widget on this list stays off it.
# A passing player check does not clear the page bit. hide_outside clears a
# stale hide once the mode, password, official, mod, and player checks all
# pass. An official or mod reject does not set a player-fail bit.
# Preserves ebx, esi, edi, ebp.
should_show:
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz sh_no
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz sh_no
    mov ecx, [ebx + mm - vars]
    test ecx, ecx
    jz sh_players
    cmp byte ptr [ecx + 0x2d5], 0
    jz sh_players
    test dword ptr [edi + O_FLAGS], F_PL
    jz sh_unknown
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call match_show
    test eax, eax
    jz sh_no
    jmp sh_players
sh_unknown:
    cmp dword ptr [esp + 4], 0
    jz sh_players
sh_no:
    xor eax, eax
    ret 4
sh_players:
    call mode_fail
    test eax, eax
    jnz sh_no
    call pass_fail
    test eax, eax
    jnz sh_no
    call om_fail
    test eax, eax
    jnz sh_no
    call player_fail
    test eax, eax
    jz sh_yes
    call pf_bit
    test eax, eax
    jz sh_no
    or dword ptr [edi + O_FLAGS], eax
    xor eax, eax
    ret 4
sh_yes:
    mov eax, 1
    ret 4

# eax = child index, ecx = panel. Drops that index from the visible vector.
# The server that just arrived is the last entry. Preserves ebx, esi, edi, ebp.
vec_drop:
    push ebx
    push esi
    push edi
    test ecx, ecx
    jz vd_out
    test eax, eax
    jle vd_out
    mov esi, ecx
    mov edx, [esi + 0x1b4]
    test edx, edx
    jz vd_out
    mov ecx, [esi + 0x1c0]
    test ecx, ecx
    jle vd_out
    cmp dword ptr [edx + ecx * 4 - 4], eax
    jne vd_scan
    dec dword ptr [esi + 0x1c0]
    jmp vd_out
vd_scan:
    xor edi, edi
vd_loop:
    cmp edi, ecx
    jge vd_out
    cmp dword ptr [edx + edi * 4], eax
    je vd_shift
    inc edi
    jmp vd_loop
vd_shift:
    lea ebx, [edi + 1]
vd_mv:
    cmp ebx, ecx
    jge vd_dec
    mov eax, [edx + ebx * 4]
    mov [edx + ebx * 4 - 4], eax
    inc ebx
    jmp vd_mv
vd_dec:
    dec dword ptr [esi + 0x1c0]
vd_out:
    pop edi
    pop esi
    pop ebx
    ret

# eax = child index, esi = visible vector. Preserves ebx, esi, edi, ebp.
vec_push:
    push edi
    push esi
    mov edi, eax
    mov edx, [esi + 0xc]
    mov ecx, [esi + 4]
    lea eax, [edx + 1]
    cmp eax, ecx
    jle vp_fit
    mov eax, edx
    sub eax, ecx
    inc eax
    push eax
    mov ecx, esi
    call GROW
vp_fit:
    mov eax, [esi]
    test eax, eax
    jz vp_out
    mov edx, [esi + 0xc]
    mov [eax + edx * 4], edi
    inc dword ptr [esi + 0xc]
    mov [esi + 0x10], eax
vp_out:
    pop esi
    pop edi
    ret

# eax = entry. edi = the saved row that owns it, or 0. ebx = vars.
# Preserves eax, ebx, ecx, edx, esi, ebp.
find_by_entry:
    push esi
    push edx
    test eax, eax
    jz fbe_no
    xor edx, edx
fbe_loop:
    cmp edx, [ebx + count - vars]
    jge fbe_no
    imul edi, edx, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp eax, [edi + O_ENTRY]
    je fbe_yes
    cmp eax, [edi + O_ENTRY2]
    je fbe_yes
    inc edx
    jmp fbe_loop
fbe_no:
    xor edi, edi
fbe_yes:
    pop edx
    pop esi
    ret

# eax = child index, ecx = panel. eax = the server-row entry, or 0.
# GetChild plus the same dynamic cast the game sort uses. A row whose
# cast misses is still accepted when the slot itself is a server entry.
# Preserves ebx, esi, edi, ebp.
resolve_entry:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 16
    mov [ebp - 4], eax
    mov [ebp - 8], ecx
    lea_va eax, 0x106aa2a8
    mov [ebp - 12], eax
    lea_va eax, 0x106a3be4
    mov [ebp - 16], eax
    mov ecx, [ebp - 8]
    test ecx, ecx
    jz re_no
    mov eax, [ecx]
    test eax, eax
    jz re_no
    push 0
    push dword ptr [ebp - 12]
    push dword ptr [ebp - 16]
    push 0
    push dword ptr [ebp - 4]
    mov ecx, [ebp - 8]
    call dword ptr [eax + 0x3b8]
    mov [ebp - 4], eax
    push eax
    call DYNCAST
    add esp, 0x14
    test eax, eax
    jnz re_out
    mov eax, [ebp - 4]
    test eax, eax
    jz re_no
    lea_va edx, 0x1058b4c0
    cmp [eax], edx
    je re_out
re_no:
    xor eax, eax
re_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# eax = saved row or 0, edi = sort record. The child index is already at [edi].
# Name, mode, and map point into that row. The column comparators read those
# pointers, plus ping and players. A row with no saved record gets ping 999,
# no players, and the empty string, on every column.
# Preserves ebx, esi, edi, ebp.
fill_keys:
    push esi
    test eax, eax
    jz fk_miss
    lea esi, [eax + O_NAME]
    mov [edi + 4], esi
    mov esi, [eax + O_PING]
    mov [edi + 8], esi
    mov esi, [eax + O_PLAYERS]
    mov [edi + 0xc], esi
    lea esi, [eax + O_MODE]
    mov [edi + 0x10], esi
    lea esi, [eax + O_MAP]
    mov [edi + 0x14], esi
    jmp fk_out
fk_miss:
    lea_va eax, s_empty
    mov [edi + 4], eax
    mov dword ptr [edi + 8], 999
    mov dword ptr [edi + 0xc], 0
    mov [edi + 0x10], eax
    mov [edi + 0x14], eax
fk_out:
    pop esi
    ret

# ecx = panel, ebx = vars. Layout when this panel has not been laid out yet,
# or when curtime has moved by at least lay_gap. No gpGlobals lays out every
# time. Preserves ebx, esi, edi, ebp.
layout_if_due:
    push esi
    push edi
    push ebp
    push ecx
    call globals
    test eax, eax
    jz li_now
    movss xmm0, dword ptr [eax + 0xc]
    cmp dword ptr [ebx + lay_time - vars], 0
    je li_mark
    movss xmm1, xmm0
    subss xmm1, dword ptr [ebx + lay_time - vars]
    ucomiss xmm1, dword ptr [ebx + lay_gap - vars]
    jb li_out
li_mark:
    movss dword ptr [ebx + lay_time - vars], xmm0
li_now:
    pop ecx
    call layout_now
    jmp li_ret
li_out:
    add esp, 4
li_ret:
    pop ebp
    pop edi
    pop esi
    ret

# ecx = panel. PerformLayout reads the scrollbar with no null check, so a
# missing scrollbar only marks the panel dirty. Otherwise layout runs now,
# with +0x1e9 set, so rows that were hidden get bounds. Preserves
# ebx, esi, edi, ebp.
layout_now:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    test ebx, ebx
    jz ln_out
    mov byte ptr [ebx + 0x1e9], 1
    cmp dword ptr [ebx + 0x1c8], 0
    jz ln_defer
    push 0
    push 1
    mov eax, [ebx]
    mov ecx, ebx
    call dword ptr [eax + 0x108]
    jmp ln_out
ln_defer:
    push 0
    push 0
    mov eax, [ebx]
    mov ecx, ebx
    call dword ptr [eax + 0x108]
    mov ecx, ebx
    mov eax, [ebx]
    call dword ptr [eax + 0x10]
ln_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret
