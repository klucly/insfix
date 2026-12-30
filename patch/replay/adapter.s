# Test-only cdecl entry points into the same assembly unit used by client.dll.
.include "cave32.s"
.text
.globl mm, full_time, full_ok, list, pass_list, ping_gate

# Keep the two pointer reads in globals. The harness supplies the clock.
.data
replay_globals_slot: .long replay_globals
.text

.globl replay_tags
replay_tags:
    push edi
    mov ecx, [esp + 8]
    mov edi, [esp + 12]
    call parse_tags
    pop edi
    ret

.globl replay_match
replay_match:
    mov ecx, [esp + 4]
    mov edx, [esp + 8]
    jmp match_show

.globl replay_covers, req_pl
replay_covers:
    push ebx
    call base
    mov ebx, eax
    mov ecx, [esp + 8]
    mov edx, [esp + 12]
    call req_covers
    pop ebx
    ret

.globl replay_show
replay_show:
    push edi
    mov edi, [esp + 8]
    mov edx, [esp + 12]
    call safe_show
    pop edi
    ret

.globl replay_due
replay_due:
    push ebx
    call base
    mov ebx, eax
    call full_due
    pop ebx
    ret

.globl replay_timeout
replay_timeout:
    push ebx
    call base
    mov ebx, eax
    mov eax, [esp + 8]
    call timed_out
    pop ebx
    ret

.globl replay_stamp
replay_stamp:
    mov edx, [esp + 4]
    jmp stamp_now

.data
fake_IAT_LOADLIB: .long service_load
fake_IAT_GETPROC: .long service_proc
fake_IAT_VALLOC:
fake_IAT_VFREE:
fake_IAT_GETMOD: .long 0
.text
.globl spam_busy, news_busy, news_pending, news_active
.globl upd_boot, upd_busy, js_once, menu_pending, menu_real
.globl replay_paint
replay_paint:
    push edi
    push esi
    mov esi, [esp + 12]
    call hook_menu
    pop esi
    pop edi
    ret

.globl replay_click
replay_click:
    push ebx
    call upd_click
    pop ebx
    ret

.globl vm_install, snd_ok, upd_restart_go, fake_IAT_LOADLIB, fake_IAT_GETPROC, fake_IAT_GETMOD

.section .note.GNU-stack,"",@progbits

.globl tab, count, loaded, in_list, state, cb_depth, refreshing, in_req
.globl did_hide, need_paint
.data
fake_IAT_MODNAME: .long replay_module
fake_IAT_CREATE:  .long replay_open
fake_IAT_WRITE:   .long replay_write
fake_IAT_READ:    .long replay_read
fake_IAT_CLOSE:   .long fake_close
.text
fake_close:
    cmp dword ptr [esp + 4], 123
    je service_close
    jmp replay_close
.data
fake_IAT_LOG:     .long replay_log
.text
fake_POSTRULE:
replay_log:
    ret

.macro with_base name, routine
.globl \name
\name:
    push ebx
    call base
    mov ebx, eax
    call \routine
    pop ebx
    ret
.endm
with_base replay_spam_refresh, service_spam_refresh
with_base replay_load, load_cache
with_base replay_save, save_cache

.globl responded, replay_refresh, replay_complete, replay_request, replay_answer
# Enter with the frame hook_refresh expects from the game. The full refresh
# continuation skips the stock list clear and returns to the fixture.
replay_refresh:
    push ebp
    mov ebp, esp
    push esi
    mov esi, [ebp + 8]
    jmp hook_refresh
fake_R_CLEAR:
    jmp hr_abort

replay_request:
    mov ecx, [esp + 4]
    push 0
    push 0
    call hook_req
    ret

replay_complete:
    mov ecx, [esp + 4]
    add ecx, 0x188
    push 0
    push 0
    call hook_complete
    ret

replay_answer:
    mov ecx, [esp + 4]
    push dword ptr [esp + 8]
    call hook_ping
    ret

# Undo the game prologue replayed by hook_ping. The synthetic entry has
# no native widget to paint. Mark its ping handle complete.
replay_ping_tail:
    mov dword ptr [ecx + 0x1f8 - 0x18c], -1
    pop esi
    leave
    ret 4
replay_frame_tail:
    ret

# Queue the first untagged row. pump owns the dispatch and completion.
.globl replay_enqueue, replay_rule, replay_rules_done, inflight
replay_enqueue:
    push ebx
    push esi
    push edi
    call base
    mov ebx, eax
    xor esi, esi
    lea edi, [ebx + tab - vars]
    call enqueue
    pop edi
    pop esi
    pop ebx
    ret

replay_rule:
    mov ecx, [esp + 4]
    push dword ptr [esp + 12]
    push dword ptr [esp + 12]
    call hook_rules
    ret

replay_rules_done:
    push edi
    mov edi, [esp + 8]
    call rules_finished
    pop edi
    ret

# Both arrival hooks read the item at caller EBP+8.
.globl replay_arrival, replay_record, replay_menu, replay_page, replay_rebuild
.globl spam_state, fcount, ftab, mcount, mtab
replay_arrival:
    push ebp
    mov ebp, esp
    call hook_alloc
    pop ebp
    ret
replay_construct:
    add esp, 4
    mov eax, 1
    ret
replay_skip:
    xor eax, eax
    ret

replay_record:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov ebx, [ebp + 12]
    mov esi, [ebp + 16]
    mov edi, [ebp + 20]
    add edi, 0x188
    mov ecx, [list]
    call hook_sr
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret

replay_menu:
    push ebx
    push esi
    call base
    mov ebx, eax
    mov esi, [esp + 12]
    call menu_note
    pop esi
    pop ebx
    ret
replay_page:
    mov ecx, [esp + 4]
    jmp adopt_page
replay_rebuild:
    mov ecx, [list]
    jmp rebuild_visible
with_base replay_spawn, spawn_missing
with_base replay_apply, apply_saved
with_base replay_seed, fav_seed

# Both original game continuations start just after the frame setup.
.text
.globl snd_cont, replay_sound_tail
replay_chat_tail:
    inc dword ptr [printed]
    leave
    ret
replay_sound_tail:
    inc dword ptr [played]
    leave
    ret

.globl qhead, qtail, queue, mstage, mstage_n
.globl in_pump, did_save, need_sort, ping_at, pass_t0
with_base replay_kept, menu_kept
with_base replay_compact, menu_compact_seen
with_base replay_prune, fav_prune

.globl replay_requeue, replay_note
replay_requeue:
    push esi
    push edi
    call replay_requeue_inner
    pop edi
    pop esi
    ret
with_base replay_requeue_inner, rules_requeue

replay_note:
    push esi
    push edi
    mov esi, [esp + 12]
    call replay_note_inner
    mov eax, edi
    pop edi
    pop esi
    ret
with_base replay_note_inner, note_item

.globl replay_edit, mq_pend
replay_edit:
    push ebx
    mov eax, [esp + 8]
    mov edx, [esp + 12]
    mov ebx, [esp + 16]
    call fav_apply
    pop ebx
    ret

# Exercise Home's real callbacks with a fake Steam context and no version interface.
.data
replay_no_version: .long 0
.text
.globl menu_refresh, menu_cancel, mq_done, mq_handle
with_base replay_begin, menu_begin
