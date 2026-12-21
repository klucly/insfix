# Menu thread only. Paint supplies a tick even while the profile is waiting.
menu_services:
    push eax
    push ecx
    push edx
    push ebx
    call base
    mov ebx, eax
    call vm_install
    call service_update
    call service_spam
    call service_news
    call service_repair
    call service_home
    pop ebx
    pop edx
    pop ecx
    pop eax
    ret

# ebx = vars. Reserve before launch because a worker may finish before
# CreateThread returns. A rejected launch is retryable on a later tick.
.macro start_once started, busy, worker
    cmp byte ptr [ebx + \started - vars], 0
    jne 2f
    cmp byte ptr [ebx + \busy - vars], 0
    jne 2f
    mov byte ptr [ebx + \started - vars], 1
    mov byte ptr [ebx + \busy - vars], 1
    lea_va eax, \worker
    call upd_kick
    test eax, eax
    jnz 2f
    mov byte ptr [ebx + \started - vars], 0
    mov byte ptr [ebx + \busy - vars], 0
2:
    ret
.endm

service_update:
    start_once upd_boot, upd_busy, boot_worker

service_spam:
    start_once spam_started, spam_busy, spam_boot_worker

service_spam_refresh:
    cmp byte ptr [ebx + spam_busy - vars], 0
    jne 2f
    mov byte ptr [ebx + spam_busy - vars], 1
    lea_va eax, spam_worker
    call upd_kick
    test eax, eax
    jnz 2f
    mov byte ptr [ebx + spam_busy - vars], 0
2:
    ret

# Repair can request a restart only after this session's status exists.
service_repair:
    cmp byte ptr [ebx + upd_boot - vars], 0
    je repair_skip
    start_once repair_started, upd_busy, repair_worker
repair_skip:
    ret

# The menu thread launches both producer and consumer. Copy only between
# jobs, so a new update can publish while an older news fetch is in flight.
service_news:
    cmp byte ptr [ebx + upd_busy - vars], 0
    jne 2f
    cmp byte ptr [ebx + news_busy - vars], 0
    jne 2f
    cmp byte ptr [ebx + news_pending - vars], 0
    je 2f
    push esi
    push edi
    lea esi, [ebx + news_pending - vars]
    lea edi, [ebx + news_active - vars]
    mov ecx, NEWS_SIZE / 4
    cld
    rep movsd
    pop edi
    pop esi
    mov byte ptr [ebx + news_busy - vars], 1
    lea_va eax, news_worker
    call upd_kick
    test eax, eax
    jz 1f
    mov byte ptr [ebx + news_pending - vars], 0
    ret
1:
    mov byte ptr [ebx + news_busy - vars], 0
2:
    ret

service_home:
    cmp byte ptr [ebx + js_once - vars], 0
    jne 1f
    call menu_begin
1:
    jmp fav_on_menu
