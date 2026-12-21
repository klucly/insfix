# Options::OnCommand. BtnInsFix hides the settings body and shows the
# toggle. SpamOff and SpamOn set the marker. SpamToggle still flips it.
# Every other command shows that body again, hides the toggle, and runs
# the original. The body is a page cached on the UI manager, parented
# above Options, so the overlay cannot cover it. FindChild takes the
# name and a recurse byte. Both are thiscall and pop their own arguments.
# DialogListButton::OnKeyCodePressed cycles its choices and divides by
# the count. An empty list is a divide by zero. Return before that.
.globl hook_cycle
hook_cycle:
    mov eax, [ecx + 0x270]
    test eax, eax
    jz cy_empty
    push ebp
    mov ebp, esp
    xor eax, eax
    cmp dword ptr [ebp + 8], eax
    jmp 0x102157c8
cy_empty:
    ret 4

# GameSettings::OnCommand. SpamOff and SpamOn set the marker. SpamToggle
# still flips it. Every other command replays the stolen prologue and
# continues at push edi. The row lives on this page, so the command does
# not reach Options::OnCommand.
.globl hook_gs_cmd
hook_gs_cmd:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, [esp + 20]
    test ebp, ebp
    jz hg_pass
    lea_va eax, s_cmd_off
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz hg_off
    lea_va eax, s_cmd_on
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz hg_on
    lea_va eax, s_spam_cmd
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz hg_spam
hg_pass:
    pop ebp
    pop edi
    pop esi
    pop ebx
    push ebp
    mov ebp, esp
    sub esp, 0x10
    jmp 0x10211146
hg_off:
    xor edx, edx
    jmp hg_set
hg_on:
    mov edx, 1
hg_set:
    call opt_set
    jmp hg_done
hg_spam:
    call opt_flip
hg_done:
    pop ebp
    pop edi
    pop esi
    pop ebx
    xor eax, eax
    ret 4

# Read cfg/insfix_spam.cfg into spam_on. '0' is the only off. A missing
# file, a short read, or any other byte is on. The path is built on the
# stack. pathbuf belongs to the worker. Preserves ebx, esi, edi, ebp.
mark_read:
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 1056
    push 520
    lea eax, [ebp - 1040]
    push eax
    push 0
    call_iat IAT_MODNAME
    test eax, eax
    jz mr_on
    # 520 wchars, and the suffix is 31 including the null.
    cmp eax, 489
    jae mr_on
    lea edi, [ebp - 1040]
    xor ecx, ecx
    xor edx, edx
mr_scan:
    cmp ecx, eax
    jae mr_cut
    cmp word ptr [edi + ecx * 2], 0x5c
    jne mr_sl2
    mov edx, ecx
mr_sl2:
    cmp word ptr [edi + ecx * 2], 0x2f
    jne mr_nx
    mov edx, ecx
mr_nx:
    inc ecx
    jmp mr_scan
mr_cut:
    inc edx
    lea edi, [edi + edx * 2]
    lea_va esi, s_mark
    mov ecx, 40
mr_app:
    mov ax, [esi]
    mov [edi], ax
    test ax, ax
    jz mr_open
    add esi, 2
    add edi, 2
    dec ecx
    jnz mr_app
    mov word ptr [edi], 0
mr_open:
    push 0
    push 0x80
    push 3
    push 0
    push 1
    push 0x80000000
    lea eax, [ebp - 1040]
    push eax
    call_iat IAT_CREATE
    cmp eax, -1
    je mr_on
    mov esi, eax
    mov dword ptr [ebp - 1044], 0
    mov byte ptr [ebp - 1048], 0
    push 0
    lea eax, [ebp - 1044]
    push eax
    push 1
    lea eax, [ebp - 1048]
    push eax
    push esi
    call_iat IAT_READ
    push esi
    call_iat IAT_CLOSE
    cmp dword ptr [ebp - 1044], 0
    je mr_on
    cmp byte ptr [ebp - 1048], 0x30
    jne mr_on
    xor edx, edx
    jmp mr_store
mr_on:
    mov edx, 1
mr_store:
    lea_va eax, spam_on
    mov dword ptr [eax], edx
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    ret

# GameSettings::ApplySchemeSettings, at the call that loads the footer.
# esi is still the page. That call's result is stored over esi, and the
# epilogue only pops the caller's saved esi, so the hook cannot run there.
# The res list is already filled and its first choice is Disable. Replay
# the stolen call and continue at mov ecx, eax.
.globl hook_gs_sync
hook_gs_sync:
    call mark_read
    push esi
    lea_va eax, s_spam_row
    push 1
    push eax
    mov ecx, [esp + 8]
    call FINDCHILD
    call opt_rows
    pop esi
    call 0x1020abb0
    jmp 0x1021107e

.globl hook_opt
hook_opt:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    mov ebp, [esp + 20]
    test ebp, ebp
    jz ho_pass
    lea_va eax, s_btn_ins
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz ho_page
    lea_va eax, s_spam_cmd
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz ho_spam
    lea_va eax, s_cmd_off
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz ho_off
    lea_va eax, s_cmd_on
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz ho_on
    mov edx, 1
    call opt_page
    xor edx, edx
    call opt_apply
ho_pass:
    mov ecx, ebx
    pop ebp
    pop edi
    pop esi
    pop ebx
    push ebp
    mov ebp, esp
    push esi
    mov esi, ecx
    jmp 0x10225b86
ho_page:
    xor edx, edx
    call opt_page
    mov edx, 1
    call opt_apply
    jmp ho_done
ho_off:
    xor edx, edx
    jmp ho_set
ho_on:
    mov edx, 1
ho_set:
    call opt_set
    jmp ho_refresh
ho_spam:
    call opt_flip
ho_refresh:
    xor edx, edx
    call opt_page
    mov edx, 1
    call opt_apply
ho_done:
    pop ebp
    pop edi
    pop esi
    pop ebx
    xor eax, eax
    ret 4

# edx = 0 hides the five settings bodies, 1 shows them. Empty slots are
# handle -1 and resolve to no panel. Preserves ebx, esi, edi, ebp.
opt_page:
    push ebx
    push esi
    push edi
    mov edi, edx
    call UIGET
    test eax, eax
    jz op_out
    mov ebx, eax
    mov ecx, 1
    call opt_one
    mov ecx, 6
    call opt_one
    mov ecx, 7
    call opt_one
    mov ecx, 8
    call opt_one
    mov ecx, 0xc
    call opt_one
op_out:
    pop edi
    pop esi
    pop ebx
    ret

# ebx = UI manager, ecx = page id, edi = visible byte.
# Preserves ebx, esi, edi, ebp.
opt_one:
    add ecx, 0x68
    lea ecx, [ebx + ecx * 4]
    call PAGEGET
    test eax, eax
    jz oo_ret
    mov ecx, eax
    mov edx, edi
    call opt_both
oo_ret:
    ret

# edx = 1 shows the InsFix controls, 0 hides them. ebx = options panel.
# Preserves ebx, esi, edi, ebp.
opt_apply:
    push esi
    push edi
    mov edi, edx
    lea_va esi, s_if_cover
    call opt_child
    mov edx, edi
    call opt_vis
    lea_va esi, s_if_title
    call opt_child
    mov edx, edi
    call opt_vis
    lea_va esi, s_if_btn
    call opt_child
    push eax
    test edi, edi
    jz oa_btn
    call opt_rows
oa_btn:
    pop eax
    mov edx, edi
    call opt_vis
    # The row draws Off or On itself. These labels would sit beside it.
    lea_va esi, s_if_on
    call opt_child
    xor edx, edx
    call opt_vis
    lea_va esi, s_if_off
    call opt_child
    xor edx, edx
    call opt_vis
    pop edi
    pop esi
    ret

# ebx = panel, esi = name. eax = child or 0. Preserves ebx, esi, edi, ebp.
opt_child:
    push 1
    push esi
    mov ecx, ebx
    call FINDCHILD
    ret

# eax = panel, edx = visible byte. Preserves ebx, esi, edi, ebp.
opt_vis:
    test eax, eax
    jz ov_ret
    mov ecx, eax
    call opt_both
ov_ret:
    ret

# ecx = panel, edx = 0 or 1. Surface first, then the flag bit.
# Both are thiscall ret 4 and preserve ebx, esi, edi, ebp.
opt_both:
    push esi
    mov esi, ecx
    push edx
    push edx
    mov ecx, esi
    call SETDRAW
    mov ecx, esi
    push dword ptr [esp]
    call SETFLAG
    add esp, 4
    pop esi
    ret

# eax = the Hide spam servers row, or 0. The first visit fills Off and On.
# Later visits only move the highlight to the saved choice. SETIDX does
# not see the command, so the matching index is stored at button+0x260
# and the row paints that label. Preserves ebx, esi, edi, ebp.
opt_rows:
    test eax, eax
    jz or_ret
    push ebx
    push esi
    push edi
    mov ebx, eax
    cmp dword ptr [ebx + 0x270], 0
    jne or_pick
    lea ecx, [ebx + 0x264]
    push 0
    call LISTADD
    mov esi, [ebx + 0x264]
    test esi, esi
    jz or_out
    lea_va eax, s_lab_off
    push eax
    mov ecx, esi
    call STRSET
    lea_va eax, s_cmd_off
    push eax
    lea ecx, [esi + 0x20]
    call STRSET
    lea ecx, [ebx + 0x264]
    push 1
    call LISTADD
    mov esi, [ebx + 0x264]
    test esi, esi
    jz or_out
    add esi, 0x34
    lea_va eax, s_lab_on
    push eax
    mov ecx, esi
    call STRSET
    lea_va eax, s_cmd_on
    push eax
    lea ecx, [esi + 0x20]
    call STRSET
or_pick:
    lea_va eax, s_cmd_off
    lea_va edx, spam_state
    cmp dword ptr [edx + spam_on - spam_state], 0
    je or_set
    lea_va eax, s_cmd_on
or_set:
    mov esi, eax
    push eax
    mov ecx, ebx
    call SETIDX
    mov eax, [ebx + 0x264]
    mov ecx, [ebx + 0x270]
    xor edi, edi
or_scan:
    test eax, eax
    jz or_out
    cmp edi, ecx
    jge or_out
    push eax
    push ecx
    imul ecx, edi, 0x34
    lea ecx, [eax + ecx + 0x20]
    call STRGET
    test eax, eax
    jz or_miss
    push eax
    push esi
    call STRCMP
    add esp, 8
    test eax, eax
    jz or_hit
or_miss:
    pop ecx
    pop eax
    inc edi
    jmp or_scan
or_hit:
    add esp, 8
    mov dword ptr [ebx + 0x260], edi
    mov ecx, ebx
    call ROWTEXT
or_out:
    pop edi
    pop esi
    pop ebx
or_ret:
    ret

# edx = 0 or 1. Writes that byte and, when turning on, fetches the list.
# A choice that is already current does neither. Preserves ebx, esi, edi.
opt_set:
    push ebx
    push edi
    call base
    mov ebx, eax
    lea_va edi, spam_state
    cmp dword ptr [edi + spam_on - spam_state], edx
    je st_out
    mov dword ptr [edi + spam_on - spam_state], edx
    call marker_save
    cmp dword ptr [edi + spam_on - spam_state], 0
    je st_out
    cmp byte ptr [ebx + spam_busy - vars], 0
    jne st_out
    mov byte ptr [ebx + spam_busy - vars], 1
    lea_va eax, spam_worker
    call upd_kick
    test eax, eax
    jnz st_out
    mov byte ptr [ebx + spam_busy - vars], 0
st_out:
    pop edi
    pop ebx
    ret

# Flip the in-memory flag, then the saved byte. Turning on fetches on
# a worker so the menu thread does not wait on the list. ebx and edi
# are restored.
opt_flip:
    push ebx
    push edi
    call base
    mov ebx, eax
    lea_va edi, spam_state
    xor dword ptr [edi + spam_on - spam_state], 1
    mov edx, [edi + spam_on - spam_state]
    call marker_save
    cmp dword ptr [edi + spam_on - spam_state], 0
    je of_out
    cmp byte ptr [ebx + spam_busy - vars], 0
    jne of_out
    mov byte ptr [ebx + spam_busy - vars], 1
    lea_va eax, spam_worker
    call upd_kick
    test eax, eax
    jnz of_out
    mov byte ptr [ebx + spam_busy - vars], 0
of_out:
    pop edi
    pop ebx
    ret

# edx = 0 or 1. ebx = vars. Write cfg/insfix_spam.cfg as the ASCII byte
# '0' or '1'. Preserves ebx, esi, edi, ebp. edx is not preserved.
marker_save:
    push esi
    push edi
    mov edi, edx
    lea esi, [ebx + s_mark - vars]
    call build_path
    test eax, eax
    jz mk_out
    call write_open
    test eax, eax
    jz mk_out
    mov esi, eax
    sub esp, 8
    mov eax, edi
    add al, 0x30
    mov byte ptr [esp], al
    mov dword ptr [esp + 4], 0
    push 0
    lea eax, [esp + 8]
    push eax
    push 1
    lea eax, [esp + 12]
    push eax
    push esi
    call_iat IAT_WRITE
    add esp, 8
    push esi
    call_iat IAT_CLOSE
mk_out:
    pop edi
    pop esi
    ret
