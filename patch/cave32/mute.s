# cdecl ChatPrintf(this, player, filter, fmt, ...). The scoreboard mute is
# the voice ban list. Say, team say, and a radio line such as "area hostile"
# all arrive here with the sender in the second argument. Index 0 is a
# server line and is left alone. A dropped line returns without printing.
# The caller still removes the arguments.
.globl hook_chat
hook_chat:
    mov eax, [esp + 8]
    test eax, eax
    jle qm_go
    push ecx
    push ebx
    push esi
    push edi
    push eax
    call VOICE_OBJ
    test eax, eax
    jz qm_keep
    mov esi, eax
    lea_va eax, 0x106d33b8
    mov eax, [eax]
    test eax, eax
    jz qm_keep
    mov ecx, esi
    push dword ptr [esp]
    call PLAYER_BLOCKED
    cmp eax, 1
    jne qm_keep
    add esp, 4
    pop edi
    pop esi
    pop ebx
    pop ecx
    ret
qm_keep:
    add esp, 4
    pop edi
    pop esi
    pop ebx
    pop ecx
qm_go:
    push ebp
    mov ebp, esp
    mov eax, 0x10e0
    jmp 0x101382e8

# engine S_StartSound(params). params+4 is the entity and params+0xc is
# the sound object. A locally muted player's spoken line (the path
# contains "player/voice", which is the radio command and the short
# voice responses) returns here. Gunshots and footsteps use other paths
# and play. The caller still removes the argument.
.globl hook_sound
hook_sound:
    push ebx
    push esi
    push edi
    mov ebx, dword ptr [esp + 16]
    test ebx, ebx
    jz vm_play
    mov eax, dword ptr [ebx + 4]
    test eax, eax
    jle vm_play
    mov ecx, dword ptr [ebx + 0xc]
    test ecx, ecx
    jz vm_play
    sub esp, 0x104
    mov byte ptr [esp], 0
    mov esi, esp
    push 0x104
    push esi
    mov eax, dword ptr [ecx]
    test eax, eax
    jz vm_novt
    call dword ptr [eax]
    jmp vm_named
vm_novt:
    add esp, 8
    xor eax, eax
vm_named:
    test eax, eax
    jnz vm_use
    mov eax, esi
vm_use:
    mov edi, eax
    mov edx, 0x100
vm_scan:
    mov al, byte ptr [edi]
    test al, al
    jz vm_popbuf
    dec edx
    jz vm_popbuf
    cmp al, 0x70
    jne vm_step
    cmp byte ptr [edi + 1], 0x6c
    jne vm_step
    cmp byte ptr [edi + 2], 0x61
    jne vm_step
    cmp byte ptr [edi + 3], 0x79
    jne vm_step
    cmp byte ptr [edi + 4], 0x65
    jne vm_step
    cmp byte ptr [edi + 5], 0x72
    jne vm_step
    mov al, byte ptr [edi + 6]
    cmp al, 0x2f
    je vm_voice
    cmp al, 0x5c
    jne vm_step
vm_voice:
    cmp byte ptr [edi + 7], 0x76
    jne vm_step
    cmp byte ptr [edi + 8], 0x6f
    jne vm_step
    cmp byte ptr [edi + 9], 0x69
    jne vm_step
    cmp byte ptr [edi + 10], 0x63
    jne vm_step
    cmp byte ptr [edi + 11], 0x65
    jne vm_step
    mov eax, dword ptr [ebx + 4]
    push eax
    call VOICE_OBJ
    test eax, eax
    jz vm_keep
    mov esi, eax
    lea_va eax, 0x106d33b8
    mov eax, dword ptr [eax]
    test eax, eax
    jz vm_keep
    mov ecx, esi
    push dword ptr [esp]
    call PLAYER_BLOCKED
    cmp eax, 1
    jne vm_keep
    add esp, 4
    add esp, 0x104
    pop edi
    pop esi
    pop ebx
    ret
vm_keep:
    add esp, 4
vm_popbuf:
    add esp, 0x104
vm_play:
    pop edi
    pop esi
    pop ebx
    push ebp
    mov ebp, esp
    mov ecx, 1
    lea_va eax, snd_cont
    jmp dword ptr [eax]
vm_step:
    inc edi
    jmp vm_scan

# edx = protection. esi = any address in the page. eax = 0, or -errno.
# ebx is preserved. This is the Linux i386 mprotect syscall. Proton's
# VirtualProtect enters NtProtectVirtualMemory, writes the engine header
# under kernel write watches, and raises instead of returning.
vm_prot:
    push ebx
    mov eax, esi
    and eax, 0xfffff000
    mov ebx, eax
    mov ecx, 0x1000
    mov eax, 125
    int 0x80
    pop ebx
    ret

# Patch engine S_StartSound once, from the main-menu paint. snd_ok stays
# 0 when engine.dll is not loaded yet, so the next paint tries again. A
# prologue that is not the expected eight bytes is left alone. A failed
# mprotect is recorded and not retried, so the menu still paints.
vm_install:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    cmp byte ptr [ebx + snd_ok - vars], 0
    jne vm_iret
    sub esp, 8
    lea eax, [esp]
    push eax
    lea_va eax, s_engw
    push eax
    push 2
    call_iat IAT_GETMOD
    test eax, eax
    jz vm_ipop
    mov esi, dword ptr [esp]
    test esi, esi
    jz vm_ipop
    add esi, 0x2f870
    cmp dword ptr [esi], 0xB9EC8B55
    jne vm_ibad
    cmp dword ptr [esi + 4], 1
    jne vm_ibad
    lea_va edi, s_k32
    push 0
    push 0
    push edi
    call_iat IAT_LOADLIB
    test eax, eax
    jz vm_ipop
    mov ebp, eax
    mov edx, 7
    call vm_prot
    test eax, eax
    jz vm_opened
    mov dword ptr [ebx + snd_cont - vars], eax
    jmp vm_ibad
vm_opened:
    call vm_here
vm_here:
    pop eax
    add eax, hook_sound - vm_here
    mov ecx, esi
    add ecx, 5
    sub eax, ecx
    lea ecx, [esi + 8]
    mov dword ptr [ebx + snd_cont - vars], ecx
    mov byte ptr [esi], 0xe9
    mov dword ptr [esi + 1], eax
    mov word ptr [esi + 5], 0x9090
    mov byte ptr [esi + 7], 0x90
    lea_va eax, s_flush
    push eax
    push ebp
    call_iat IAT_GETPROC
    test eax, eax
    jz vm_iflush
    push 8
    push esi
    push -1
    call eax
vm_iflush:
    mov edx, 5
    call vm_prot
    mov byte ptr [ebx + snd_ok - vars], 1
    jmp vm_ipop
vm_ibad:
    mov byte ptr [ebx + snd_ok - vars], 2
vm_ipop:
    add esp, 8
vm_iret:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret
