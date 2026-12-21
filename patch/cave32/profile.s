# Main-menu stats panel. The stock paint waits for the NWI summary and
# then draws that record, including the rank image on the menu model.
# That service answers 503, so the labels stay at the layout default.
# Steam totals fill the labels once byte +0x60 is set. Deaths, shots,
# munitions, and rank are not Steam stats. A missing NWI row must not
# write tier 0 into the rank image: that shows a black panel over the
# character. The update check runs on boot_worker. Doing it here stalls
# the frame on WinHTTP and the character never gets drawn. esi is the
# panel. The caller's edi is saved for the paint tail.
.globl hook_menu
hook_menu:
    # One fresh internet list for the menu page. Last session's file has
    # no live marker, so the page does not draw it. Steam not being up yet
    # leaves js_once clear and the next paint tries again.
    push eax
    push ecx
    push edx
    call base
    push ebx
    mov ebx, eax
    call vm_install
    cmp byte ptr [ebx + upd_boot - vars], 0
    jne hm_upd_skip
    cmp byte ptr [ebx + upd_busy - vars], 0
    jne hm_upd_skip
    mov byte ptr [ebx + upd_boot - vars], 1
    mov byte ptr [ebx + upd_busy - vars], 1
    lea_va eax, boot_worker
    call upd_kick
    test eax, eax
    jnz hm_upd_skip
    # CreateThread failed. Try again on a later paint. Do not fetch here.
    mov byte ptr [ebx + upd_boot - vars], 0
    mov byte ptr [ebx + upd_busy - vars], 0
hm_upd_skip:
    cmp byte ptr [ebx + js_once - vars], 0
    jne hm_js_skip
    call menu_begin
hm_js_skip:
    # Coming back to this panel after a gap is the menu list opening again.
    call fav_on_menu
    pop ebx
    pop edx
    pop ecx
    pop eax
    cmp byte ptr [esi + 0x1b0], 0
    jne menu_later
    call nwi_lookup
    test eax, eax
    jnz menu_realrec
    lea_va eax, STATS_OBJ
    cmp byte ptr [eax + 0x60], 0
    je menu_wait
    # No NWI row yet. Paint the Steam totals and leave the menu model
    # alone. A zero tier makes that panel SetVisible over a black image.
    lea_va ecx, menu_real
    mov byte ptr [ecx], 0
    lea_va ecx, menu_pending
    mov byte ptr [ecx], 1
    push edi
    push ebx
    mov ebx, eax
    lea_va edi, menu_rec
    push edi
    xor eax, eax
    mov ecx, 24
    cld
    rep stosd
    pop edi
    # Descriptor index 2 is TotalKills. PvP is [obj+index*4+0x80].
    mov eax, [ebx + 0x88]
    mov [edi + 0x30], eax
    mov eax, [ebx + 0x168]
    mov [edi + 0x10], eax
    # Index 9 is TotalCaptures. The objectives label is that count.
    mov eax, [ebx + 0xa4]
    mov [edi + 0x2c], eax
    mov eax, [ebx + 0x184]
    mov [edi + 0x0c], eax
    pop ebx
    mov byte ptr [esi + 0x1b0], 1
    jmp 0x10226c6c
menu_realrec:
    mov edi, eax
    lea_va eax, STATS_OBJ
    cmp byte ptr [eax + 0x60], 0
    je menu_real_go
    mov ecx, [eax + 0x88]
    mov [edi + 0x30], ecx
    mov ecx, [eax + 0x168]
    mov [edi + 0x10], ecx
    mov ecx, [eax + 0xa4]
    mov [edi + 0x2c], ecx
    mov ecx, [eax + 0x184]
    mov [edi + 0x0c], ecx
menu_real_go:
    lea_va eax, menu_real
    mov byte ptr [eax], 1
    lea_va eax, menu_pending
    mov byte ptr [eax], 0
    push edi
    mov byte ptr [esi + 0x1b0], 1
    jmp 0x10226c6c
menu_later:
    lea_va eax, menu_pending
    cmp byte ptr [eax], 0
    je menu_wait
    cmp byte ptr [esi + 0x1b1], 0
    je menu_wait
    call nwi_lookup
    test eax, eax
    jz menu_wait
    lea_va ecx, menu_pending
    mov byte ptr [ecx], 0
    jmp menu_realrec
menu_wait:
    jmp 0x10226ee2

# eax = the cached NWI row, or 0. esi, ebx, and ebp stay. The steam id
# lands in the paint frame at [ebp-0x1c], which the tail does not use.
nwi_lookup:
    push ebx
    push esi
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ml_none
    mov ecx, [eax + 4]
    test ecx, ecx
    jz ml_none
    lea edx, [ebp - 0x1c]
    push edx
    mov eax, [ecx]
    call dword ptr [eax + 8]
    lea eax, [ebp - 0x1c]
    push eax
    lea_va ecx, STATS_TAB
    call 0x10279f80
    jmp ml_out
ml_none:
    xor eax, eax
ml_out:
    pop esi
    pop ebx
    ret

# The paint tail writes the row's tier into the rank image and then shows
# it. A stand-in row has tier 0, so that image stays hidden and the score
# upload is not sent. A real row runs the original six bytes.
.globl hook_model
hook_model:
    lea_va eax, menu_real
    cmp byte ptr [eax], 0
    je hm_skip
    mov edx, dword ptr [esi + 0x1a8]
    jmp 0x10226ea0
hm_skip:
    jmp 0x10226ed3

# Main-menu version label. Both paths meet with the ANSI text in the
# 64-byte buffer at [ebp-0x60]: PatchVersion, then " CL%i" when
# cl_mychangelist is set. The " CL%i" scratch is only 12 bytes, so the
# insfix tag is appended here, before that buffer is localized into
# LblVersion. A full buffer keeps its existing text and a trailing NUL.
.globl hook_version
hook_version:
    push esi
    push edi
    lea edi, [ebp - 0x60]
    mov ecx, 63
    xor eax, eax
    cld
    repne scasb
    jne ver_placed
    dec edi
ver_placed:
    lea eax, [ebp - 0x60 + 63]
    sub eax, edi
    jle ver_term
    lea_va esi, s_patchver
ver_copy:
    mov dl, [esi]
    test dl, dl
    jz ver_term
    mov [edi], dl
    inc esi
    inc edi
    dec eax
    jnz ver_copy
ver_term:
    mov byte ptr [edi], 0
    pop edi
    pop esi
    lea_va ecx, 0x1075bd58
    mov ecx, [ecx]
    jmp 0x1020a683

# thiscall. ecx = playlist. Returns require_maxplayers_max. The players
# filter uses that when the playlist leaves max unset. Push stores 32, which
# hides a 48-player server. Only that 32 becomes 48. A missing key stays 49.
.globl hook_maxplayers
hook_maxplayers:
    push ebx
    push esi
    push edi
    push ebp
    mov eax, [ecx + 0x29c]
    test eax, eax
    jz hm_def
    mov ecx, eax
    push 0x31
    lea_va eax, s_reqmax
    push eax
    call KV_INT
    cmp eax, 32
    jne hm_out
    mov eax, 48
    jmp hm_out
hm_def:
    mov eax, 49
hm_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# esi = text, edi = literal. eax = 1 when the text is exactly the literal.
# Preserves ebx, esi, edi, ebp.
filt_exact:
    push esi
    call url_prefix
    test eax, eax
    jz fe_no
    cmp byte ptr [esi], 0
    jne fe_no
    mov eax, 1
    jmp fe_out
fe_no:
    xor eax, eax
fe_out:
    pop esi
    ret

# esi = remainder after filt://. Writes insurgency/html/menu_filter.js when
# the remainder is exactly coop, pvp, or both. Preserves ebx, esi, edi, ebp.
filt_apply:
    push ebx
    push esi
    push edi
    push ebp
    push esi
    call base
    mov ebx, eax
    pop esi
    lea_va edi, s_fcoop
    call filt_exact
    test eax, eax
    jz zf_pvp
    lea_va eax, s_filt_js_coop
    jmp zf_write
zf_pvp:
    lea_va edi, s_fpvp
    call filt_exact
    test eax, eax
    jz zf_both
    lea_va eax, s_filt_js_pvp
    jmp zf_write
zf_both:
    lea_va edi, s_fboth
    call filt_exact
    test eax, eax
    jz zf_done
    lea_va eax, s_filt_js_both
zf_write:
    push eax
    lea esi, [ebx + s_filtjs - vars]
    call build_path
    test eax, eax
    jz zf_drop
    call write_open
    test eax, eax
    jz zf_drop
    mov ebp, eax
    pop esi
    call js_puts
    push ebp
    call_iat IAT_CLOSE
    jmp zf_done
zf_drop:
    add esp, 4
zf_done:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret
