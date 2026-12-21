# Menu thread only. Keep retryable launch checks separate from profile
# rendering. The paint hook supplies the tick, including while stats load.
menu_services:
    # One fresh internet list for the menu page. Last session's file has
    # no live marker, so the page does not draw it. Steam not being up yet
    # leaves js_once clear and the next paint tries again.
    push eax
    push ecx
    push edx
    call base
    push ebx
    mov ebx, eax
    call vm_install
    call service_update
    call service_home
    pop ebx
    pop edx
    pop ecx
    pop eax
    ret

# ebx = vars. One successful launch per session.
service_update:
    cmp byte ptr [ebx + upd_boot - vars], 0
    jne hm_upd_skip
    cmp byte ptr [ebx + upd_busy - vars], 0
    jne hm_upd_skip
    mov byte ptr [ebx + upd_boot - vars], 1
    mov byte ptr [ebx + upd_busy - vars], 1
    lea_va eax, boot_worker
    call upd_kick
    test eax, eax
    jnz hm_upd_skip
    # CreateThread failed. Try again on a later paint. Do not fetch here.
    mov byte ptr [ebx + upd_boot - vars], 0
    mov byte ptr [ebx + upd_busy - vars], 0
hm_upd_skip:
    ret

service_home:
    cmp byte ptr [ebx + js_once - vars], 0
    jne hm_js_skip
    call menu_begin
hm_js_skip:
    # Coming back to this panel after a gap is the menu list opening again.
    jmp fav_on_menu
