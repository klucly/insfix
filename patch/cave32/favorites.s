# ebp = file handle, ebx = vars, al = 1 when the launch query has finished.
# Writes the live-session marker in front of the server array. A file from
# the previous launch has no marker, and the page leaves those rows undrawn.
# Preserves ebx, esi, edi, ebp.
js_banner:
    push esi
    push eax
    lea_va esi, s_js_live
    call js_puts
    pop eax
    test al, al
    jz jb_zero
    lea_va esi, s_js_one
    jmp jb_put
jb_zero:
    lea_va esi, s_js_zero
jb_put:
    call js_puts
    lea_va esi, s_js_head
    call js_puts
    pop esi
    ret

# ebx = vars. Rewrites menu_servers.js from the menu table, not the browser
# table. mq_done selects the finished marker. While a refresh is waiting
# the finished marker stays clear, and every saved row is still written.
# Preserves ebx, esi, edi, ebp.
menu_flush:
    push esi
    push edi
    push ebp
    call js_open
    test eax, eax
    jz mfu_out
    mov byte ptr [ebx + js_menu - vars], 1
    mov ebp, eax
    mov [ebx + js_out - vars], eax
    mov al, [ebx + mq_done - vars]
    cmp byte ptr [ebx + mq_pend - vars], 0
    je mfu_banner
    xor al, al
mfu_banner:
    call js_banner
    xor esi, esi
mfu_loop:
    cmp esi, [ebx + mcount - vars]
    jge mfu_tail
    push esi
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    mov ebp, [ebx + js_out - vars]
    call js_row
    pop esi
    inc esi
    jmp mfu_loop
mfu_tail:
    mov ebp, [ebx + js_out - vars]
    lea_va esi, s_js_tail
    call js_puts
    push dword ptr [ebx + js_out - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_out - vars], 0
mfu_out:
    pop ebp
    pop edi
    pop esi
    ret

# eax = matchmaking vtable, ecx = interface. eax = 0 when Steam is not up.
# Preserves ebx, esi, edi, ebp.
steam_iface:
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz si_no
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz si_no
    mov eax, [ecx]
    ret
si_no:
    xor eax, eax
    ret

# Release the menu list request and any rules query. A callback still on
# the stack only marks the release; its outermost return performs it.
# ebx = vars. Preserves ebx, esi, edi, ebp.
menu_release:
    push esi
    push edi
    cmp byte ptr [ebx + mq_depth - vars], 0
    je mr_now
    mov byte ptr [ebx + mq_rel - vars], 1
    jmp mr_out
mr_now:
    cmp dword ptr [ebx + mq_handle - vars], 0
    je mr_rules
    call steam_iface
    test eax, eax
    jz mr_clear
    push dword ptr [ebx + mq_handle - vars]
    call dword ptr [eax + 0x18]
mr_clear:
    mov dword ptr [ebx + mq_handle - vars], 0
mr_rules:
    cmp dword ptr [ebx + mq_query - vars], -1
    je mr_out
    call steam_iface
    test eax, eax
    jz mr_qclear
    push dword ptr [ebx + mq_query - vars]
    call dword ptr [eax + 0x40]
mr_qclear:
    mov dword ptr [ebx + mq_query - vars], -1
mr_out:
    pop edi
    pop esi
    ret

# The browser is about to send its own master request. Drop the menu
# request first. A refresh still waiting is put back to the list published
# before it started, so a half-merged table is not what the page keeps. A
# first load that has not finished is published as-is, so the page does not
# stay on "Checking servers." Preserves ebx, esi, edi, ebp, and ecx.
menu_cancel:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    call base
    mov ebx, eax
    mov byte ptr [ebx + mq_stop - vars], 1
    mov al, [ebx + mq_pend - vars]
    mov byte ptr [ebx + mq_pend - vars], 0
    call menu_release
    test al, al
    jz mc_idle
    call menu_restore
    call menu_flush
    jmp mc_out
mc_idle:
    cmp byte ptr [ebx + js_once - vars], 0
    je mc_out
    cmp byte ptr [ebx + mq_done - vars], 0
    jne mc_out
    mov byte ptr [ebx + mq_done - vars], 1
    mov byte ptr [ebx + mq_listed - vars], 1
    call menu_flush
mc_out:
    pop ecx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# eax = ip, dx = port. esi = index, edi = row. esi = -1 when absent.
# Preserves ebx, ebp.
menu_lookup:
    push ebp
    xor esi, esi
mlu_loop:
    cmp esi, [ebx + mcount - vars]
    jge mlu_none
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    cmp eax, [edi + O_IP]
    jne mlu_next
    cmp dx, [edi + O_CPORT]
    je mlu_out
mlu_next:
    inc esi
    jmp mlu_loop
mlu_none:
    mov esi, -1
mlu_out:
    pop ebp
    ret

# esi = index to drop. ebx = vars. Preserves ebx, ebp.
menu_remove:
    push esi
    push edi
    dec dword ptr [ebx + mcount - vars]
    cmp esi, [ebx + mcount - vars]
    je mrm_out
    imul eax, [ebx + mcount - vars], ESIZE
    lea esi, [ebx + eax + mtab - vars]
    imul eax, [esp + 4], ESIZE
    lea edi, [ebx + eax + mtab - vars]
    mov ecx, ESIZE
    cld
    rep movsb
mrm_out:
    pop edi
    pop esi
    ret

# eax = matchmaking vtable, ecx = interface. eax = 0 when Steam is not up.
# Preserves ebx, esi, edi, ebp.
mm_iface:
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz mi_no
    mov ecx, [eax + 0x10]
    test ecx, ecx
    jz mi_no
    mov eax, [ecx]
    ret
mi_no:
    xor eax, eax
    ret

# Read Steam favorites (flag bit 0) into ftab. History rows are skipped.
# ebx = vars. Preserves ebx, esi, edi, ebp.
fav_load:
    push esi
    push edi
    push ebp
    mov dword ptr [ebx + fcount - vars], 0
    call mm_iface
    test eax, eax
    jz fl_out
    call dword ptr [eax]
    mov esi, eax
    xor edi, edi
fl_loop:
    cmp edi, esi
    jge fl_out
    cmp dword ptr [ebx + fcount - vars], FMAX
    jge fl_out
    mov dword ptr [ebx + fav_app - vars], 0
    mov dword ptr [ebx + fav_ip - vars], 0
    mov dword ptr [ebx + fav_cport - vars], 0
    mov dword ptr [ebx + fav_flags - vars], 0
    mov dword ptr [ebx + fav_time - vars], 0
    lea_va eax, fav_time
    push eax
    lea_va eax, fav_flags
    push eax
    lea_va eax, fav_qport
    push eax
    lea_va eax, fav_cport
    push eax
    lea_va eax, fav_ip
    push eax
    lea_va eax, fav_app
    push eax
    push edi
    call mm_iface
    test eax, eax
    jz fl_out
    call dword ptr [eax + 4]
    test eax, eax
    jz fl_next
    test byte ptr [ebx + fav_flags - vars], 1
    jz fl_next
    mov eax, [ebx + fcount - vars]
    imul ecx, eax, FSIZE
    lea ecx, [ebx + ecx + ftab - vars]
    mov eax, [ebx + fav_ip - vars]
    mov [ecx], eax
    mov ax, [ebx + fav_cport - vars]
    mov [ecx + 4], ax
    mov ax, [ebx + fav_qport - vars]
    mov [ecx + 6], ax
    mov eax, [ebx + fav_app - vars]
    mov [ecx + 8], eax
    inc dword ptr [ebx + fcount - vars]
fl_next:
    inc edi
    jmp fl_loop
fl_out:
    pop ebp
    pop edi
    pop esi
    ret

# eax = ip, dx = connection port. esi = index, edi = ftab row.
# esi = -1 when absent. Preserves ebx, ebp.
fav_find:
    push ebp
    xor esi, esi
ff_loop:
    cmp esi, [ebx + fcount - vars]
    jge ff_none
    imul edi, esi, FSIZE
    lea edi, [ebx + edi + ftab - vars]
    cmp eax, [edi]
    jne ff_next
    cmp dx, [edi + 4]
    je ff_out
ff_next:
    inc esi
    jmp ff_loop
ff_none:
    mov esi, -1
ff_out:
    pop ebp
    ret

# eax = ip, dx = connection port. eax = 1 when that server is a favorite.
# Preserves ebx, esi, edi, ebp.
fav_has:
    push esi
    push edi
    call fav_find
    cmp esi, -1
    je favh_no
    mov eax, 1
    jmp favh_out
favh_no:
    xor eax, eax
favh_out:
    pop edi
    pop esi
    ret

# esi = menu or browser row. eax = 1 when it is a favorite.
# Preserves ebx, esi, edi, ebp.
row_fav:
    push esi
    push edi
    push edx
    mov eax, [esi + O_IP]
    movzx edx, word ptr [esi + O_CPORT]
    call fav_has
    pop edx
    pop edi
    pop esi
    ret

# One empty menu row for a favorite Steam has not described yet.
# edi = ftab row. ebx = vars. Preserves ebx, ebp.
fav_insert:
    push esi
    push edi
    cmp dword ptr [ebx + mcount - vars], MMAX
    jge fin_out
    mov esi, [ebx + mcount - vars]
    imul eax, esi, ESIZE
    lea edx, [ebx + eax + mtab - vars]
    push edi
    mov edi, edx
    xor eax, eax
    mov ecx, ESIZE
    cld
    rep stosb
    pop edi
    mov eax, [edi]
    mov [edx + O_IP], eax
    mov ax, [edi + 4]
    mov [edx + O_CPORT], ax
    mov ax, [edi + 6]
    mov [edx + O_QPORT], ax
    inc dword ptr [ebx + mcount - vars]
fin_out:
    pop edi
    pop esi
    ret

# Put every favorite into the menu table. An address already there is left
# alone. ebx = vars. Preserves ebx, esi, edi, ebp.
fav_seed:
    push esi
    push edi
    push ebp
    xor ebp, ebp
fs_loop:
    cmp ebp, [ebx + fcount - vars]
    jge fs_out
    imul eax, ebp, FSIZE
    lea edi, [ebx + eax + ftab - vars]
    mov eax, [edi]
    movzx edx, word ptr [edi + 4]
    push edi
    call menu_lookup
    pop edi
    cmp esi, -1
    jne fs_next
    call fav_insert
fs_next:
    inc ebp
    jmp fs_loop
fs_out:
    pop ebp
    pop edi
    pop esi
    ret

# Favorites that the browser table does not contain still go on the page.
# ebp = file handle. ebx = vars. Preserves ebx, ebp.
fav_emit_missing:
    push esi
    push edi
    push ebp
    xor esi, esi
fem_loop:
    cmp esi, [ebx + fcount - vars]
    jge fem_out
    imul edi, esi, FSIZE
    lea edi, [ebx + edi + ftab - vars]
    xor ecx, ecx
fem_scan:
    cmp ecx, [ebx + count - vars]
    jge fem_miss
    imul eax, ecx, ESIZE
    lea eax, [ebx + eax + tab - vars]
    mov edx, [edi]
    cmp edx, [eax + O_IP]
    jne fem_step
    mov dx, [edi + 4]
    cmp dx, [eax + O_CPORT]
    je fem_next
fem_step:
    inc ecx
    jmp fem_scan
fem_miss:
    push esi
    push edi
    lea edi, [ebx + rowtmp - vars]
    xor eax, eax
    mov ecx, ESIZE
    cld
    rep stosb
    pop edi
    mov eax, [edi]
    mov [ebx + rowtmp + O_IP - vars], eax
    mov ax, [edi + 4]
    mov [ebx + rowtmp + O_CPORT - vars], ax
    mov ax, [edi + 6]
    mov [ebx + rowtmp + O_QPORT - vars], ax
    push edi
    lea edi, [ebx + rowtmp - vars]
    mov ebp, [ebx + js_out - vars]
    call js_row
    pop edi
    pop esi
fem_next:
    inc esi
    jmp fem_loop
fem_out:
    pop ebp
    pop edi
    pop esi
    ret

# eax = ip, dx = connection port, bl = 1 to add or 0 to remove.
# Rewrites the menu file. Preserves ebx, esi, edi, ebp.
fav_apply:
    push esi
    push edi
    push ebp
    push eax
    movzx eax, dx
    push eax
    movzx eax, bl
    push eax
    call base
    mov ebx, eax
    pop eax
    mov [ebx + fav_cmd - vars], al
    pop eax
    mov [ebx + fav_hold_port - vars], eax
    pop eax
    mov [ebx + fav_hold_ip - vars], eax
    call fav_load
    cmp byte ptr [ebx + fav_cmd - vars], 0
    je fa_del
    mov eax, [ebx + fav_hold_ip - vars]
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    call menu_lookup
    movzx ecx, word ptr [ebx + fav_hold_port - vars]
    cmp esi, -1
    je fa_qok
    cmp word ptr [edi + O_QPORT], 0
    je fa_qok
    movzx ecx, word ptr [edi + O_QPORT]
fa_qok:
    push ecx
    call mm_iface
    pop edx
    test eax, eax
    jz fa_out
    push 0
    push 1
    push edx
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    push edx
    push dword ptr [ebx + fav_hold_ip - vars]
    push 0x366a0
    call dword ptr [eax + 8]
    jmp fa_reload
fa_del:
    mov eax, [ebx + fav_hold_ip - vars]
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    call fav_find
    cmp esi, -1
    je fa_reload
    call mm_iface
    test eax, eax
    jz fa_out
    push 1
    movzx edx, word ptr [edi + 6]
    push edx
    movzx edx, word ptr [edi + 4]
    push edx
    push dword ptr [edi]
    push dword ptr [edi + 8]
    call dword ptr [eax + 0xc]
fa_reload:
    call fav_load
    mov eax, [ebx + fav_hold_ip - vars]
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    call menu_lookup
    cmp byte ptr [ebx + fav_cmd - vars], 0
    je fa_drop
    cmp esi, -1
    jne fa_flush
    mov eax, [ebx + fav_hold_ip - vars]
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    call fav_find
    cmp esi, -1
    je fa_flush
    call fav_insert
    jmp fa_flush
fa_drop:
    cmp esi, -1
    je fa_flush
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    cmp dword ptr [edi + O_PLAYERS], 0
    jg fa_flush
    call menu_remove
fa_flush:
    call menu_flush
fa_out:
    pop ebp
    pop edi
    pop esi
    ret

# Drop menu rows that are on the page only because they were favorites.
# ebx = vars. Preserves ebx, esi, edi, ebp.
fav_prune:
    push esi
    push edi
    push ebp
    mov esi, [ebx + mcount - vars]
fpr_loop:
    test esi, esi
    jz fpr_out
    dec esi
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    cmp dword ptr [edi + O_PLAYERS], 0
    jg fpr_loop
    mov eax, [edi + O_IP]
    movzx edx, word ptr [edi + O_CPORT]
    call fav_has
    test eax, eax
    jnz fpr_loop
    call menu_remove
    cmp esi, [ebx + mcount - vars]
    jae fpr_loop
    inc esi
    jmp fpr_loop
fpr_out:
    pop ebp
    pop edi
    pop esi
    ret

# Read Steam favorites again and rewrite the menu file from the menu table.
# The browser pool is not that list. A missing matchmaking interface leaves
# the old list alone. ebx = vars. Preserves ebx, esi, edi, ebp.
fav_sync:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + js_once - vars], 0
    je fsy_out
    call mm_iface
    test eax, eax
    jz fsy_out
    call fav_load
    call fav_prune
    call fav_seed
    call menu_flush
fsy_out:
    pop ebp
    pop edi
    pop esi
    ret

# The stats panel paints again. A gap since the previous paint means the
# menu was closed, so the favorite list is read once on the way back.
# ebx = vars. Preserves ebx, esi, edi, ebp.
fav_on_menu:
    push esi
    push edi
    push ebp
    call globals
    test eax, eax
    jz fom_out
    movss xmm0, dword ptr [eax + 0xc]
    cmp dword ptr [ebx + fav_menu_time - vars], 0
    je fom_mark
    movss xmm1, xmm0
    subss xmm1, dword ptr [ebx + fav_menu_time - vars]
    ucomiss xmm1, dword ptr [ebx + fav_gap - vars]
    jae fom_sync
    ucomiss xmm0, dword ptr [ebx + fav_menu_time - vars]
    jb fom_sync
fom_mark:
    movss dword ptr [ebx + fav_menu_time - vars], xmm0
    jmp fom_out
fom_sync:
    movss dword ptr [ebx + fav_menu_time - vars], xmm0
    call fav_sync
fom_out:
    pop ebp
    pop edi
    pop esi
    ret

# esi = "a.b.c.d:port" and a NUL. ecx = 1 on success, eax = ip, edx = port.
# Preserves ebx, esi, edi, ebp.
parse_addr:
    push ebx
    push esi
    push edi
    push ebp
    xor edi, edi
    mov bl, 4
pa_oct:
    xor eax, eax
pa_dig:
    mov cl, [esi]
    cmp cl, 0x30
    jb pa_sep
    cmp cl, 0x39
    ja pa_sep
    inc esi
    imul eax, eax, 10
    movzx ecx, cl
    sub ecx, 0x30
    add eax, ecx
    cmp eax, 255
    ja pa_bad
    jmp pa_dig
pa_sep:
    cmp bl, 1
    je pa_colon
    cmp cl, 0x2e
    jne pa_bad
    inc esi
    shl edi, 8
    or edi, eax
    dec bl
    jmp pa_oct
pa_colon:
    cmp cl, 0x3a
    jne pa_bad
    inc esi
    shl edi, 8
    or edi, eax
    xor eax, eax
pa_port:
    mov cl, [esi]
    cmp cl, 0x30
    jb pa_pend
    cmp cl, 0x39
    ja pa_pend
    inc esi
    imul eax, eax, 10
    movzx ecx, cl
    sub ecx, 0x30
    add eax, ecx
    cmp eax, 65535
    ja pa_bad
    jmp pa_port
pa_pend:
    test eax, eax
    jz pa_bad
    cmp byte ptr [esi], 0
    jne pa_bad
    mov edx, eax
    mov eax, edi
    mov ecx, 1
    jmp pa_out
pa_bad:
    xor ecx, ecx
pa_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# esi = url, edi = literal. eax = 1 and esi is past the literal on a match.
# Preserves ebx, edi, ebp.
url_prefix:
    push edi
    push ebx
up_loop:
    mov al, [edi]
    test al, al
    jz up_yes
    cmp al, [esi]
    jne up_no
    inc esi
    inc edi
    jmp up_loop
up_yes:
    mov eax, 1
    jmp up_out
up_no:
    xor eax, eax
up_out:
    pop ebx
    pop edi
    ret
