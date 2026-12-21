# Find ip in eax, query port in edx. ebx = vars.
# Returns edi = row or 0. Preserves ebx, esi, ebp. ecx is scratched.
find_row:
    push esi
    push ebp
    xor ecx, ecx
    mov esi, eax
fr_loop:
    cmp ecx, [ebx + count - vars]
    jge fr_none
    imul edi, ecx, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp dword ptr [edi + O_IP], esi
    jne fr_next
    cmp word ptr [edi + O_QPORT], dx
    je fr_out
fr_next:
    inc ecx
    jmp fr_loop
fr_none:
    xor edi, edi
fr_out:
    pop ebp
    pop esi
    ret

# ebx = vars. Snapshot playlist presence once per visibility walk.
# Returns 0 or 1 in eax. Clobbers ecx and edx.
pool_has_playlist:
    xor eax, eax
    xor ecx, ecx
pool_scan:
    cmp ecx, [ebx + count - vars]
    jge pool_done
    imul edx, ecx, ESIZE
    test dword ptr [ebx + edx + tab - vars + O_FLAGS], F_PL
    jnz pool_known
    inc ecx
    jmp pool_scan
pool_known:
    mov eax, 1
pool_done:
    ret
