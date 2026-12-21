# eax = 0 writes the running version. eax = 1 checks for an update.
# Preserves ebx, esi, edi, and ebp. build.py generates the import stores
# from upd_imports.inc using the same offsets as struct upd_imp.
upd_call:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, eax
    cld
    # imp is ten pointers at esp+16. mode and the spam table sit in front.
    sub esp, 56
    .include "upd_stores.inc"
    lea eax, [esp + 16]
    mov [esp], eax
    mov [esp + 4], ebx
    lea_va eax, spam_state
    mov [esp + 8], eax
    call upd_go
    add esp, 56
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# stdcall thread proc. One pointer argument, ret 4. Boot must not run on
# the menu thread: WinHTTP waits out its timeouts there, and the frame
# that draws the menu character never finishes.
boot_worker:
    push ebx
    push esi
    push edi
    push ebp
    xor eax, eax
    call upd_call
    call base
    mov ebx, eax
    mov byte ptr [ebx + upd_busy - vars], 0
    pop ebp
    pop edi
    pop esi
    pop ebx
    xor eax, eax
    ret 4

# stdcall thread proc. One pointer argument, ret 4. upd_call does the
# check on this thread so the menu thread can paint "Updating".
upd_worker:
    push ebx
    push esi
    push edi
    push ebp
    mov eax, 1
    call upd_call
    call base
    mov ebx, eax
    mov byte ptr [ebx + upd_busy - vars], 0
    pop ebp
    pop edi
    pop esi
    pop ebx
    xor eax, eax
    ret 4

# stdcall thread proc. Refreshes the spam list off the menu thread.
spam_worker:
    push ebx
    push esi
    push edi
    push ebp
    mov eax, 2
    call upd_call
    call base
    mov ebx, eax
    mov byte ptr [ebx + spam_busy - vars], 0
    pop ebp
    pop edi
    pop esi
    pop ebx
    xor eax, eax
    ret 4

# eax = stdcall thread proc. eax = 1 when CreateThread accepted it.
# Preserves ebx.
upd_kick:
    push ebx
    push esi
    push edi
    mov esi, eax
    lea_va ebx, s_k32
    push 0
    push 0
    push ebx
    lea_va eax, IAT_LOADLIB
    mov eax, [eax]
    call eax
    test eax, eax
    jz kick_no
    mov edi, eax
    lea_va ebx, s_thread
    push ebx
    push edi
    lea_va eax, IAT_GETPROC
    mov eax, [eax]
    call eax
    test eax, eax
    jz kick_no
    push 0
    push 0
    push 0
    push esi
    push 0
    push 0
    call eax
    test eax, eax
    jz kick_no
    mov eax, 1
    jmp kick_out
kick_no:
    xor eax, eax
kick_out:
    pop edi
    pop esi
    pop ebx
    ret

upd_click:
    call base
    mov ebx, eax
    cmp byte ptr [ebx + upd_busy - vars], 0
    jne uc_out
    mov byte ptr [ebx + upd_busy - vars], 1
    lea_va eax, upd_worker
    call upd_kick
    test eax, eax
    jnz uc_out
    mov eax, 1
    call upd_call
    call base
    mov ebx, eax
    mov byte ptr [ebx + upd_busy - vars], 0
uc_out:
    ret

# Restart is a different link from the check. Steam's reaper waits for
# every descendant, so the helper has to be started outside this process.
# cdecl, two arguments: LoadLibraryExA, GetProcAddress. Preserves ebx.
upd_restart_go:
    push ebx
    push esi
    push edi
    lea_va eax, IAT_GETPROC
    mov eax, [eax]
    push eax
    lea_va eax, IAT_LOADLIB
    mov eax, [eax]
    push eax
    call upd_restart
    add esp, 8
    pop edi
    pop esi
    pop ebx
    ret

# i386 Linux syscalls. Used to start the relaunch helper from Proton,
# where the game is a 32-bit Linux process. Callee-saved registers only.
.globl linux_open
linux_open:
    push ebx
    mov eax, 5
    mov ebx, [esp + 8]
    xor ecx, ecx
    xor edx, edx
    int 0x80
    pop ebx
    ret

.globl linux_read
linux_read:
    push ebx
    mov eax, 3
    mov ebx, [esp + 8]
    mov ecx, [esp + 12]
    mov edx, [esp + 16]
    int 0x80
    pop ebx
    ret

.globl linux_close
linux_close:
    push ebx
    mov eax, 6
    mov ebx, [esp + 8]
    int 0x80
    pop ebx
    ret

# int linux_open_mode(path, flags, mode). open(2) with the caller's flags.
.globl linux_open_mode
linux_open_mode:
    push ebx
    mov eax, 5
    mov ebx, [esp + 8]
    mov ecx, [esp + 12]
    mov edx, [esp + 16]
    int 0x80
    pop ebx
    ret

# int linux_write(fd, buf, n).
.globl linux_write
linux_write:
    push ebx
    mov eax, 4
    mov ebx, [esp + 8]
    mov ecx, [esp + 12]
    mov edx, [esp + 16]
    int 0x80
    pop ebx
    ret

.globl linux_access
linux_access:
    push ebx
    mov eax, 33
    mov ebx, [esp + 8]
    mov ecx, 1
    int 0x80
    pop ebx
    ret

.globl linux_getpid
linux_getpid:
    mov eax, 20
    int 0x80
    ret

# int linux_exec_wait(path, argv, envp). Child exit code, or -1.
.globl linux_exec_wait
linux_exec_wait:
    push ebx
    push esi
    push edi
    push ebp
    mov eax, 2
    int 0x80
    cmp eax, 0
    jl lew_fail
    jne lew_parent
    mov ebx, [esp + 20]
    mov ecx, [esp + 24]
    mov edx, [esp + 28]
    mov eax, 11
    int 0x80
    mov ebx, 127
    mov eax, 1
    int 0x80
lew_parent:
    mov ebx, eax
    sub esp, 4
lew_wait:
    mov eax, 7
    mov ecx, esp
    xor edx, edx
    int 0x80
    cmp eax, -4
    je lew_wait
    cmp eax, 0
    jl lew_fail_sp
    mov eax, [esp]
    mov ecx, eax
    and ecx, 0x7f
    jnz lew_fail_sp
    shr eax, 8
    and eax, 0xff
    add esp, 4
    jmp lew_out
lew_fail_sp:
    add esp, 4
lew_fail:
    mov eax, -1
lew_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret
