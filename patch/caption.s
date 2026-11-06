# Caption command copies. The game writes a command and its arguments into
# fixed wchar buffers and stops only on ':' or '>'. A caption file can be
# longer than that buffer. These stubs keep the cursor moving and stop the
# write one wchar before the end, so the existing NUL still fits.
#
# cc_store_hi / cc_store_lo run inside the three inlined copies. Those frames
# are `sub esp, 0x400`: the command buffer is [ebp-0x200, ebp) and the
# argument buffer is [ebp-0x400, ebp-0x200). Each is 256 wchars. The caller's
# ebp is still in ebp. eax is the input cursor and ecx is the wchar. Neither
# is modified. The next instruction is movzx, so flags do not matter.

.globl cc_store_hi
cc_store_hi:
    push eax
    lea eax, [ebp - 2]
    cmp esi, eax
    jae cc_hi_skip
    mov word ptr [esi], cx
    add esi, 2
cc_hi_skip:
    pop eax
    ret

.globl cc_store_lo
cc_store_lo:
    push eax
    lea eax, [ebp - 0x202]
    cmp edx, eax
    jae cc_lo_skip
    mov word ptr [edx], cx
    add edx, 2
cc_lo_skip:
    pop eax
    ret

# Shared splitter at 0x101416f0. stdcall, ret 0xc.
# arg0 is wchar** cursor, arg1 is the command buffer, arg2 is the argument
# buffer. The draw caller gives the command buffer 128 wchars, so the command
# stops at 127. Both callers give the argument buffer 256 wchars, so the
# argument stops at 255. A token that already fit is copied the same way,
# including the bytes the cursor advances.
.globl cc_split
cc_split:
    push ebp
    mov ebp, esp
    push ebx
    mov ebx, [ebp + 8]
    mov eax, [ebx]
    cmp word ptr [eax], 0x3c
    jne cc_split_no
    push esi
    push edi
    mov [ebp + 8], eax
    mov edx, eax
    mov esi, [ebp + 0x10]
    mov edi, [ebp + 0xc]
    xor ecx, ecx
    mov word ptr [esi], cx
    mov word ptr [edi], cx
    add eax, 2
    movzx ecx, word ptr [eax]
    test cx, cx
    je cc_cmd_nul
cc_cmd_loop:
    cmp cx, 0x3a
    je cc_cmd_reload
    cmp cx, 0x3e
    je cc_cmd_reload
    movzx edx, cx
    cmp edx, 9
    jl cc_cmd_take
    cmp edx, 0x0d
    jle cc_cmd_reload
    cmp edx, 0x20
    je cc_cmd_reload
cc_cmd_take:
    add eax, 2
    mov edx, [ebp + 0xc]
    add edx, 254
    cmp edi, edx
    jae cc_cmd_skip
    mov word ptr [edi], cx
    add edi, 2
cc_cmd_skip:
    movzx ecx, word ptr [eax]
    test cx, cx
    jne cc_cmd_loop
cc_cmd_reload:
    mov edx, [ebp + 8]
cc_cmd_nul:
    xor ecx, ecx
    mov word ptr [edi], cx
    cmp word ptr [eax], 0x3a
    jne cc_finish
    movzx ecx, word ptr [eax + 2]
    add eax, 2
    mov edi, [ebp + 0x10]
    add edi, 510
    test cx, cx
    je cc_args_nul
cc_args_loop:
    cmp cx, 0x3e
    je cc_args_nul
    add eax, 2
    cmp esi, edi
    jae cc_args_skip
    mov word ptr [esi], cx
    add esi, 2
cc_args_skip:
    movzx ecx, word ptr [eax]
    test cx, cx
    jne cc_args_loop
cc_args_nul:
    xor ecx, ecx
    mov word ptr [esi], cx
cc_finish:
    sub eax, edx
    and eax, 0xfffffffe
    add [ebx], eax
    mov al, 1
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 0xc
cc_split_no:
    xor al, al
    pop ebx
    pop ebp
    ret 0xc
