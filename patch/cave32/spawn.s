# Create a visible row for every saved server. ebx = vars.
spawn_all:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + in_spawn - vars], 0
    jne sp_out
    mov byte ptr [ebx + in_spawn - vars], 1
    mov byte ptr [ebx + spawned - vars], 1
    xor esi, esi
sp_loop:
    cmp esi, [ebx + count - vars]
    jge sp_done
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    push esi
    call spawn_one
    pop esi
    # Restored rows have no sv_playlist until a rules reply. Without a queue
    # entry the named tabs stay empty and the save keeps a blank playlist.
    call enqueue
    inc esi
    jmp sp_loop
sp_done:
    mov byte ptr [ebx + in_spawn - vars], 0
    call apply_all
    mov ecx, [ebx + list - vars]
    call rebuild_visible
sp_out:
    pop ebp
    pop edi
    pop esi
    ret

# edi = row, ebx = vars. Preserves ebx, esi, edi, and ebp.
spawn_one:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 4
    mov ebx, [ebp + 12]
    mov edi, [ebp + 4]
    mov eax, [ebx + list - vars]
    test eax, eax
    jz so_out
    cmp dword ptr [eax + 0x194], 0
    jz so_out
    push 0x218
    call MALLOC
    add esp, 4
    test eax, eax
    jz so_out
    mov ecx, eax
    mov eax, [ebx + list - vars]
    push dword ptr [eax + 0x318]
    lea_va eax, RESNAME
    push eax
    mov eax, [ebx + list - vars]
    push dword ptr [eax + 0x194]
    call CTOR
    test eax, eax
    jz so_out
    mov [ebp - 4], eax
    mov esi, eax
    mov ecx, [ebx + list - vars]
    mov ecx, [ecx + 0x194]
    push esi
    push 0
    mov eax, [ecx]
    call dword ptr [eax + 0x3b0]
    mov edi, [ebp + 4]
    mov edx, [ebp - 4]
    push eax
    mov ecx, [ebx + list - vars]
    mov ecx, [ecx + 0x194]
    pop eax
    call bind_set
    or dword ptr [edi + O_FLAGS], F_SPAWNED
    sub esp, 0x190
    and esp, -16
    mov edx, esp
    push edi
    mov edi, edx
    xor eax, eax
    mov ecx, 0x60
so_z:
    mov dword ptr [edi + eax * 4], 0
    inc eax
    cmp eax, ecx
    jb so_z
    pop edi
    mov ax, [edi + O_CPORT]
    mov [edx], ax
    mov ax, [edi + O_QPORT]
    mov [edx + 2], ax
    mov eax, [edi + O_IP]
    mov [edx + 4], eax
    mov eax, [edi + O_PING]
    mov [edx + 8], eax
    mov byte ptr [edx + 0xc], 1
    mov eax, [edi + O_PLAYERS]
    mov [edx + 0x94], eax
    mov eax, [edi + O_MAXP]
    mov [edx + 0x98], eax
    mov eax, [edi + O_BOTS]
    mov [edx + 0x9c], eax
    mov al, [edi + O_PASS]
    mov [edx + 0xa0], al
    push edx
    push edi
    lea esi, [ebx + s_game - vars]
    lea edi, [edx + 0x0e]
    mov ecx, 32
    call copy_cap
    pop edi
    pop edx
    push edx
    push edi
    lea esi, [edi + O_MAP]
    lea edi, [edx + 0x2e]
    mov ecx, 32
    call copy_cap
    pop edi
    pop edx
    push edx
    push edi
    lea esi, [edi + O_NAME]
    lea edi, [edx + 0xac]
    mov ecx, 64
    call copy_cap
    pop edi
    pop edx
    call write_tags
    push edx
    mov ecx, [ebp - 4]
    call ITEMCOPY
    mov edi, [ebp + 4]
    mov edx, [ebp - 4]
    call capture_om
so_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret
