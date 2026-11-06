# Studio header bounds for the 32-bit datacache. Load studiohdr already
# requires 0x198 bytes, the IDST magic, and a nonzero studiohdr2index.
# It then writes the dword at hdr2+0x30. Counts and indexes in the header
# are not checked. This runs before that write. A failure takes the existing
# `xor al, al; ret 0xc` path. Strides are the ends of the child datadescs
# in this DLL. build_datacache.py refuses to ship if those ends move.
#
# A jump back into the DLL is relative. The check table is reached with
# call/pop/add, so a rebase stays valid.

.intel_syntax noprefix

.equ MDL_CONT, 0x1000c3b6
.equ MDL_FAIL, 0x1000c35b

.macro lea_va reg, addr
    call 1f
1:
    pop \reg
    add \reg, \addr - 1b
.endm

.text
.globl mdl_hook
mdl_hook:
    push ecx
    push dword ptr [ebx + 4]
    push edi
    call mdl_ok
    add esp, 8
    pop ecx
    test al, al
    jz mdl_reject
    mov eax, [ebp + 8]
    movzx eax, ax
    mov dword ptr [ecx + edi + 0x30], eax
    jmp MDL_CONT
mdl_reject:
    jmp MDL_FAIL

# cdecl. arg0 header, arg1 buffer length. eax is 1 when every checked range
# sits inside the claimed length, and that length sits inside the buffer.
# ebx, esi, edi, and ebp are preserved.
.globl mdl_ok
mdl_ok:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov edi, [ebp + 8]
    mov eax, [edi + 0x4c]
    cmp eax, 0x198
    jb mdl_no
    cmp eax, [ebp + 0xc]
    ja mdl_no
    mov esi, eax
    mov eax, edi
    add eax, esi
    jc mdl_no
    lea_va ebx, mdl_tab
mdl_arrays:
    mov ecx, [ebx]
    cmp ecx, -1
    je mdl_skins
    mov eax, [edi + ecx]
    test eax, eax
    js mdl_no
    jz mdl_arrays_next
    mov ecx, [ebx + 4]
    mov edx, [edi + ecx]
    test edx, edx
    js mdl_no
    mov ecx, [ebx + 8]
    call mdl_span
    jc mdl_no
mdl_arrays_next:
    add ebx, 12
    jmp mdl_arrays

mdl_skins:
    mov eax, [edi + 0xdc]
    test eax, eax
    js mdl_no
    jz mdl_nodes
    mov ecx, [edi + 0xe0]
    test ecx, ecx
    js mdl_no
    jz mdl_nodes
    mul ecx
    test edx, edx
    jnz mdl_no
    shl eax, 1
    jc mdl_no
    mov edx, [edi + 0xe4]
    test edx, edx
    js mdl_no
    call mdl_fit
    jc mdl_no

mdl_nodes:
    mov eax, [edi + 0xf8]
    test eax, eax
    js mdl_no
    jz mdl_strings
    push eax
    mul eax
    test edx, edx
    jnz mdl_no_pop
    mov edx, [edi + 0xfc]
    test edx, edx
    js mdl_no_pop
    mov ecx, 1
    call mdl_span
    jc mdl_no_pop
    pop eax
    shl eax, 2
    jc mdl_no
    mov edx, [edi + 0x100]
    test edx, edx
    js mdl_no
    call mdl_fit
    jc mdl_no

mdl_strings:
    mov eax, [edi + 0x134]
    call mdl_string
    jc mdl_no
    mov eax, [edi + 0x15c]
    call mdl_string
    jc mdl_no

    mov eax, [edi + 0x13c]
    test eax, eax
    js mdl_no
    jz mdl_hdr2
    mov edx, [edi + 0x138]
    test edx, edx
    js mdl_no
    call mdl_fit
    jc mdl_no

mdl_hdr2:
    mov ebx, [edi + 0x190]
    test ebx, ebx
    jle mdl_no
    mov eax, edi
    add eax, ebx
    jc mdl_no
    cmp ebx, esi
    ja mdl_no
    mov ecx, esi
    sub ecx, ebx
    cmp ecx, 0x34
    jb mdl_no

    mov eax, [edi + ebx]
    test eax, eax
    js mdl_no
    jz mdl_linear
    mov edx, [edi + ebx + 4]
    test edx, edx
    js mdl_no
    add edx, ebx
    jc mdl_no
    mov ecx, 0x64
    call mdl_span
    jc mdl_no

mdl_linear:
    mov edx, [edi + ebx + 0x10]
    test edx, edx
    js mdl_no
    jz mdl_hdr2_name
    add edx, ebx
    jc mdl_no
    mov eax, 0x40
    call mdl_fit
    jc mdl_no

mdl_hdr2_name:
    mov eax, [edi + ebx + 0x14]
    test eax, eax
    js mdl_no
    jz mdl_flexdrv
    add eax, ebx
    jc mdl_no
    call mdl_string_at
    jc mdl_no

mdl_flexdrv:
    mov eax, [edi + ebx + 0x18]
    test eax, eax
    js mdl_no
    jz mdl_yes
    mov edx, [edi + ebx + 0x1c]
    test edx, edx
    js mdl_no
    add edx, ebx
    jc mdl_no
    mov ecx, 0x18
    call mdl_span
    jc mdl_no

mdl_yes:
    mov al, 1
    jmp mdl_out
mdl_no_pop:
    add esp, 4
mdl_no:
    xor al, al
mdl_out:
    movzx eax, al
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret

# eax = count, edx = start, ecx = stride, esi = trusted end.
# Carry set when the product does not fit. eax, ecx, and edx are scratch.
mdl_span:
    test ecx, ecx
    jz mdl_span_bad
    push edx
    mul ecx
    test edx, edx
    jnz mdl_span_pop
    cmp eax, esi
    ja mdl_span_pop
    pop edx
    mov ecx, esi
    sub ecx, eax
    cmp edx, ecx
    ja mdl_span_bad
    clc
    ret
mdl_span_pop:
    add esp, 4
mdl_span_bad:
    stc
    ret

# edx = start, eax = byte length, esi = trusted end. Carry set when it
# does not fit. ecx is scratch.
mdl_fit:
    cmp eax, esi
    ja mdl_fit_bad
    mov ecx, esi
    sub ecx, eax
    cmp edx, ecx
    ja mdl_fit_bad
    clc
    ret
mdl_fit_bad:
    stc
    ret

# eax = file offset. Zero is an empty optional string. A negative offset
# fails. Any other offset must meet a zero byte before the trusted end.
mdl_string:
    test eax, eax
    js mdl_string_bad
    jz mdl_string_ok
mdl_string_at:
    cmp eax, esi
    jae mdl_string_bad
    mov ecx, esi
    sub ecx, eax
    add eax, edi
mdl_string_scan:
    cmp byte ptr [eax], 0
    je mdl_string_ok
    inc eax
    dec ecx
    jnz mdl_string_scan
mdl_string_bad:
    stc
    ret
mdl_string_ok:
    clc
    ret

# count offset, index offset, element stride. The terminator is -1.
# cdtexture entries and bone-table entries are integers and bytes. The
# node graph is square, so it is not in this list.
mdl_tab:
    .long 0x9c, 0xa0, 0xd8
    .long 0xa4, 0xa8, 0x38
    .long 0xac, 0xb0, 0x0c
    .long 0xb4, 0xb8, 0x64
    .long 0xbc, 0xc0, 0xd4
    .long 0xcc, 0xd0, 0x40
    .long 0xd4, 0xd8, 4
    .long 0xe8, 0xec, 0x10
    .long 0xf0, 0xf4, 0x5c
    .long 0x104, 0x108, 4
    .long 0x10c, 0x110, 0x14
    .long 0x114, 0x118, 0x0c
    .long 0x11c, 0x120, 0x10
    .long 0x124, 0x128, 0x14
    .long 0x12c, 0x130, 0x14
    .long 0x140, 0x144, 0x20
    .long 0x150, 0x154, 8
    .long 0x160, 0x164, 8
    .long 0x9c, 0x16c, 1
    .long 0x180, 0x184, 0x14
    .long -1, 0, 0
