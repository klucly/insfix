# Entity index bounds for the 32-bit engine. A snapshot can name an entity
# past the list. CL_CopyNewEntity already rejects a signed index below 0 or
# at or above 0x800. These two entries do the same check before the index is
# used as a lookup or as a bit number.
#
# Addresses are preferred image VAs. A jump or call to one is relative. The
# error string and the entity-list global are reached with call/pop/add, so
# a rebase of engine.dll stays valid.

.intel_syntax noprefix

.equ ENT_CONT, 0x100a1458
.equ HOST_ERROR, 0x101a3d80
.equ ENT_LIST, 0x104cfd68
.equ LOOKUP_CONT, 0x100a1a09

.macro lea_va reg, addr
    call 1f
1:
    pop \reg
    add \reg, \addr - 1b
.endm

.text
.globl ent_existing
ent_existing:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    mov esi, [ebp + 8]
    mov eax, [esi + 0x10]
    test eax, eax
    js ent_bad
    cmp eax, 0x800
    jge ent_bad
    jmp ENT_CONT
ent_bad:
    lea_va eax, ent_msg
    push eax
    call HOST_ERROR
    add esp, 4
    pop esi
    pop ebx
    mov esp, ebp
    pop ebp
    ret

# The packet lookup has no upper bound. A rejected index takes the same
# result as a miss: eax is 0, and the caller keeps walking the packet.
# esi is not pushed yet, so this is not the miss epilogue at 0x100a1a40.
.globl ent_lookup
ent_lookup:
    push ebp
    mov ebp, esp
    mov eax, [ebp + 8]
    test eax, eax
    js ent_lookup_no
    cmp eax, 0x800
    jge ent_lookup_no
    lea_va ecx, ENT_LIST
    mov ecx, [ecx]
    jmp LOOKUP_CONT
ent_lookup_no:
    xor eax, eax
    pop ebp
    ret

ent_msg:
    .asciz "CL_CopyExistingEntity: entity index out of range\n"

# Stock CheckCRCs has already returned 0 in al. An immediate second call of the
# same open still fails for the whole connection, then the kick uses the stock
# "Bad CRC" record. A match here skips that record. ebx is the file name and
# esi is the 8-byte userdata; edi is the log function and has to survive.
.equ CRC_OK, 0x100b6e54
.equ CRC_BAD, 0x100b6c34
.equ FS_PTR, 0x10670e08
.equ CRC32_INIT, 0x102680d0
.equ CRC32_PROC, 0x102680e0
.equ IAT_CREATE, 0x103131d4
.equ IAT_READ, 0x103131f4
.equ IAT_CLOSEH, 0x1031324c
.equ IAT_MODNAME, 0x1031322c
.equ IAT_SETFP, 0x103131f0
.equ IAT_WRITE, 0x103131f8
.equ IAT_GLE, 0x103130b8
.equ IAT_SIZE, 0x103131cc

.globl crc_retry
crc_retry:
    test al, al
    jnz crc_ok
    call crc_alt
    test al, al
    jnz crc_ok
    call crc_note
    test al, al
    jnz crc_ok
    jmp CRC_BAD
crc_ok:
    jmp CRC_OK

# ebp frame for the attempts below. Saved esi is at [ebp+8], saved ebx at [ebp+12].
crc_alt:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 0xb00
    lea_va eax, s_dl
    mov [ebp - 0x34], eax
    call crc_try_raw
    test al, al
    jnz alt_yes
    call crc_try_fs
    test al, al
    jnz alt_yes
    lea_va eax, s_game
    mov [ebp - 0x34], eax
    call crc_try_raw
    test al, al
    jnz alt_yes
    xor al, al
    jmp alt_out
alt_yes:
    mov al, 1
alt_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Hash <exe dir>\<suffix><name> with CreateFileA share read|write|delete.
# The stock open shares read only, so a write handle still open makes it fail.
crc_try_raw:
    push ebx
    push esi
    push edi
    xor eax, eax
    mov [ebp - 4], eax
    mov [ebp - 0x30], al
    lea edi, [ebp - 0x240]
    lea_va eax, IAT_MODNAME
    mov [ebp - 0x24], eax
    push 0x1ff
    push edi
    push 0
    mov eax, [ebp - 0x24]
    call dword ptr [eax]
    test eax, eax
    jz raw_done
    cmp eax, 0x1fe
    jae raw_done
    mov ecx, eax
    dec ecx
raw_slash:
    js raw_done
    mov al, [edi + ecx]
    cmp al, 0x5c
    je raw_slash_ok
    cmp al, 0x2f
    je raw_slash_ok
    dec ecx
    jmp raw_slash
raw_slash_ok:
    inc ecx
    mov edx, [ebp - 0x34]
raw_suf:
    mov al, [edx]
    test al, al
    jz raw_name
    cmp ecx, 0x1f0
    jae raw_done
    mov [edi + ecx], al
    inc edx
    inc ecx
    jmp raw_suf
raw_name:
    mov edx, [ebp + 12]
    test edx, edx
    jz raw_done
raw_ch:
    mov al, [edx]
    test al, al
    jz raw_term
    cmp al, 0x2f
    jne raw_store
    mov al, 0x5c
raw_store:
    cmp ecx, 0x1fe
    jae raw_done
    mov [edi + ecx], al
    inc edx
    inc ecx
    jmp raw_ch
raw_term:
    mov byte ptr [edi + ecx], 0
    lea_va eax, IAT_CREATE
    mov [ebp - 0x18], eax
    push 0
    push 0x80
    push 3
    push 0
    push 7
    push 0x80000000
    push edi
    mov eax, [ebp - 0x18]
    call dword ptr [eax]
    cmp eax, -1
    je raw_done
    mov [ebp - 4], eax
    lea eax, [ebp - 8]
    push eax
    call CRC32_INIT
    add esp, 4
    xor eax, eax
    mov [ebp - 0x10], eax
    lea_va eax, IAT_READ
    mov [ebp - 0x1c], eax
raw_loop:
    xor eax, eax
    mov [ebp - 0xc], eax
    push 0
    lea eax, [ebp - 0xc]
    push eax
    push 0x800
    lea eax, [ebp - 0xa40]
    push eax
    push dword ptr [ebp - 4]
    mov eax, [ebp - 0x1c]
    call dword ptr [eax]
    mov edx, [ebp - 0xc]
    test edx, edx
    jle raw_cmp
    cmp edx, 0x800
    ja raw_done
    mov [ebp - 0x14], edx
    push edx
    lea eax, [ebp - 0xa40]
    push eax
    lea eax, [ebp - 8]
    push eax
    call CRC32_PROC
    add esp, 0xc
    mov edx, [ebp - 0x14]
    add [ebp - 0x10], edx
    cmp dword ptr [ebp - 0x10], 0x1000000
    jbe raw_loop
    jmp raw_done
raw_cmp:
    cmp dword ptr [ebp - 0x10], 0
    je raw_done
    mov eax, [ebp - 8]
    mov edx, [ebp + 8]
    cmp eax, [edx + 4]
    jne raw_done
    mov byte ptr [ebp - 0x30], 1
raw_done:
    mov eax, [ebp - 4]
    test eax, eax
    jz raw_ret
    cmp eax, -1
    je raw_ret
    push eax
    lea_va eax, IAT_CLOSEH
    call dword ptr [eax]
    mov dword ptr [ebp - 4], 0
raw_ret:
    mov al, [ebp - 0x30]
    pop edi
    pop esi
    pop ebx
    ret

# Same hash through the filesystem "download" path only.
crc_try_fs:
    push ebx
    push esi
    push edi
    xor eax, eax
    mov [ebp - 4], eax
    mov [ebp - 0x30], al
    lea_va eax, FS_PTR
    mov eax, [eax]
    test eax, eax
    jz fs_done
    mov [ebp - 0x18], eax
    lea_va eax, s_download
    mov [ebp - 0x1c], eax
    lea_va eax, s_rb
    mov [ebp - 0x20], eax
    mov ecx, [ebp - 0x18]
    add ecx, 4
    push dword ptr [ebp - 0x1c]
    push dword ptr [ebp - 0x20]
    push dword ptr [ebp + 12]
    mov eax, [ecx]
    call dword ptr [eax + 8]
    test eax, eax
    jz fs_done
    mov [ebp - 4], eax
    lea eax, [ebp - 8]
    push eax
    call CRC32_INIT
    add esp, 4
    xor eax, eax
    mov [ebp - 0x10], eax
fs_loop:
    mov ecx, [ebp - 0x18]
    add ecx, 4
    push dword ptr [ebp - 4]
    push 0x800
    lea eax, [ebp - 0xa40]
    push eax
    mov eax, [ecx]
    call dword ptr [eax]
    test eax, eax
    jle fs_cmp
    cmp eax, 0x800
    ja fs_done
    mov [ebp - 0x14], eax
    push eax
    lea eax, [ebp - 0xa40]
    push eax
    lea eax, [ebp - 8]
    push eax
    call CRC32_PROC
    add esp, 0xc
    mov eax, [ebp - 0x14]
    add [ebp - 0x10], eax
    cmp dword ptr [ebp - 0x10], 0x1000000
    jbe fs_loop
    jmp fs_done
fs_cmp:
    cmp dword ptr [ebp - 0x10], 0
    je fs_done
    mov eax, [ebp - 8]
    mov edx, [ebp + 8]
    cmp eax, [edx + 4]
    jne fs_done
    mov byte ptr [ebp - 0x30], 1
fs_done:
    mov eax, [ebp - 4]
    test eax, eax
    jz fs_ret
    mov ecx, [ebp - 0x18]
    add ecx, 4
    push eax
    mov eax, [ecx]
    call dword ptr [eax + 0xc]
    mov dword ptr [ebp - 4], 0
fs_ret:
    mov al, [ebp - 0x30]
    pop edi
    pop esi
    pop ebx
    ret

s_dl:
    .asciz "insurgency\\download\\"
s_game:
    .asciz "insurgency\\"
s_rb:
    .asciz "rb"
s_download:
    .asciz "download"
s_log:
    .asciz "insurgency\\crc_fail.txt"
s_th:
    .asciz ".theater"

# A failed exact file whose name ends in .theater is logged and then allowed.
# The stock dialog does not keep the name, and the two earlier re-reads of the
# same open still kicked. insurgency/crc_fail.txt gets one line:
# fail <server crc> <CreateFile error> <size or ffffffff> <name>
# ebx is the file name and esi is the userdata. Both have to survive.
crc_note:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 0x5c0
    xor eax, eax
    mov [ebp - 4], eax
    mov [ebp - 0x18], eax
    mov dword ptr [ebp - 0x14], -1
    mov [ebp - 0xc], al
    mov edx, [ebp + 12]
    test edx, edx
    jz note_log
    mov ecx, edx
note_end:
    mov al, [ecx]
    test al, al
    jz note_ended
    inc ecx
    jmp note_end
note_ended:
    sub ecx, edx
    cmp ecx, 8
    jb note_probe
    lea_va ebx, s_th
    add edx, ecx
    sub edx, 8
    mov ecx, 8
note_tc:
    mov al, [edx]
    mov ah, [ebx]
    or al, 0x20
    or ah, 0x20
    cmp al, ah
    jne note_probe
    inc edx
    inc ebx
    dec ecx
    jnz note_tc
    mov byte ptr [ebp - 0xc], 1
note_probe:
    lea edi, [ebp - 0x390]
    push 0x1ff
    push edi
    push 0
    lea_va eax, IAT_MODNAME
    call dword ptr [eax]
    test eax, eax
    jz note_log
    cmp eax, 0x1fe
    jae note_log
    lea_va edx, s_dl
    mov ah, 1
    call note_path
    test al, al
    jz note_log
    push 0
    push 0x80
    push 3
    push 0
    push 7
    push 0x80000000
    push edi
    lea_va eax, IAT_CREATE
    call dword ptr [eax]
    cmp eax, -1
    je note_gle
    mov [ebp - 4], eax
    push 0
    push eax
    lea_va eax, IAT_SIZE
    call dword ptr [eax]
    mov [ebp - 0x14], eax
    push dword ptr [ebp - 4]
    lea_va eax, IAT_CLOSEH
    call dword ptr [eax]
    xor eax, eax
    mov [ebp - 4], eax
    mov [ebp - 0x18], eax
    jmp note_log
note_gle:
    lea_va eax, IAT_GLE
    call dword ptr [eax]
    mov [ebp - 0x18], eax
note_log:
    lea edi, [ebp - 0x5a0]
    push 0x1ff
    push edi
    push 0
    lea_va eax, IAT_MODNAME
    call dword ptr [eax]
    test eax, eax
    jz note_done
    cmp eax, 0x1fe
    jae note_done
    lea_va edx, s_log
    xor ah, ah
    call note_path
    test al, al
    jz note_done
    push 0
    push 0x80
    push 4
    push 0
    push 7
    push 0x40000000
    push edi
    lea_va eax, IAT_CREATE
    call dword ptr [eax]
    cmp eax, -1
    je note_done
    mov [ebp - 4], eax
    push 2
    push 0
    push 0
    push eax
    lea_va eax, IAT_SETFP
    call dword ptr [eax]
    lea edi, [ebp - 0x180]
    mov byte ptr [edi], 0x66
    mov byte ptr [edi + 1], 0x61
    mov byte ptr [edi + 2], 0x69
    mov byte ptr [edi + 3], 0x6c
    mov byte ptr [edi + 4], 0x20
    add edi, 5
    mov edx, [ebp + 8]
    test edx, edx
    jz note_crc0
    mov eax, [edx + 4]
    jmp note_crc1
note_crc0:
    xor eax, eax
note_crc1:
    call note_hex
    mov byte ptr [edi], 0x20
    inc edi
    mov eax, [ebp - 0x18]
    call note_hex
    mov byte ptr [edi], 0x20
    inc edi
    mov eax, [ebp - 0x14]
    call note_hex
    mov byte ptr [edi], 0x20
    inc edi
    mov edx, [ebp + 12]
    test edx, edx
    jz note_noname
note_cp:
    mov al, [edx]
    test al, al
    jz note_nl
    lea ebx, [ebp - 0x180]
    mov ecx, edi
    sub ecx, ebx
    cmp ecx, 0x150
    jae note_nl
    mov [edi], al
    inc edi
    inc edx
    jmp note_cp
note_noname:
    mov byte ptr [edi], 0x2d
    inc edi
note_nl:
    mov byte ptr [edi], 0x0a
    inc edi
    lea ebx, [ebp - 0x180]
    sub edi, ebx
    mov [ebp - 0x10], edi
    xor eax, eax
    mov [ebp - 8], eax
    push 0
    lea eax, [ebp - 8]
    push eax
    push dword ptr [ebp - 0x10]
    lea eax, [ebp - 0x180]
    push eax
    push dword ptr [ebp - 4]
    lea_va eax, IAT_WRITE
    call dword ptr [eax]
note_done:
    mov ecx, [ebp - 4]
    test ecx, ecx
    jz note_ret
    cmp ecx, -1
    je note_ret
    push ecx
    lea_va eax, IAT_CLOSEH
    call dword ptr [eax]
    mov dword ptr [ebp - 4], 0
note_ret:
    mov al, [ebp - 0xc]
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi holds a module path. edx is the suffix. ah is 1 to append the file name.
note_path:
    push ebx
    push esi
    mov bh, ah
    mov esi, edx
    xor ecx, ecx
np_len:
    cmp byte ptr [edi + ecx], 0
    je np_len_done
    inc ecx
    cmp ecx, 0x1fe
    jb np_len
    jmp np_fail
np_len_done:
    dec ecx
np_slash:
    js np_fail
    mov al, [edi + ecx]
    cmp al, 0x5c
    je np_ok
    cmp al, 0x2f
    je np_ok
    dec ecx
    jmp np_slash
np_ok:
    inc ecx
np_suf:
    mov al, [esi]
    test al, al
    jz np_name
    cmp ecx, 0x1f0
    jae np_fail
    mov [edi + ecx], al
    inc esi
    inc ecx
    jmp np_suf
np_name:
    cmp bh, 0
    je np_term
    mov esi, [ebp + 12]
    test esi, esi
    jz np_term
np_ch:
    mov al, [esi]
    test al, al
    jz np_term
    cmp al, 0x2f
    jne np_st
    mov al, 0x5c
np_st:
    cmp ecx, 0x1fe
    jae np_fail
    mov [edi + ecx], al
    inc esi
    inc ecx
    jmp np_ch
np_term:
    mov byte ptr [edi + ecx], 0
    mov al, 1
    jmp np_out
np_fail:
    xor al, al
np_out:
    pop esi
    pop ebx
    ret

# Write eight hex digits of eax at edi and advance edi.
note_hex:
    push ecx
    mov ecx, 8
nh_loop:
    rol eax, 4
    mov edx, eax
    and edx, 0xf
    cmp dl, 10
    jb nh_dig
    add dl, 0x57
    jmp nh_st
nh_dig:
    add dl, 0x30
nh_st:
    mov [edi], dl
    inc edi
    dec ecx
    jnz nh_loop
    pop ecx
    ret
