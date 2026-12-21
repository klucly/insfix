# eax = IP, dx = query port, ebx = vars. Return row or null in edi.
# Only arrival callbacks may allocate. A rules reply can only look up.
find_row:
    push edx
    push eax
    push dword ptr [ebx + count - vars]
    lea eax, [ebx + tab - vars]
    push eax
    call pool_find
    add esp, 16
    mov edi, eax
    ret

claim_row:
    push edx
    push eax
    lea eax, [ebx + count - vars]
    push eax
    lea eax, [ebx + tab - vars]
    push eax
    call pool_claim
    add esp, 16
    mov edi, eax
    ret

# Snapshot playlist presence once per visibility walk.
pool_has_playlist:
    push dword ptr [ebx + count - vars]
    lea eax, [ebx + tab - vars]
    push eax
    call pool_has_tags
    add esp, 8
    ret
