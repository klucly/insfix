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

# Unrelated services must never be reached by these fixtures.
.globl upd_go, upd_restart, spam_hit
upd_go:
upd_restart:
spam_hit:
    ud2

.section .note.GNU-stack,"",@progbits
