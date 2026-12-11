# Insurgency 2014 client.dll cave. One master-server list request, then
# sv_playlist from the existing rules query sorts each row. The last good
# list is written to insurgency/cfg/serverbrowser_cache.txt and shown again
# when the master returns nothing. Coop and multiplayer read that one list.
# Opening a page builds that page from the saved rows, including after an
# empty refresh cleared the other page. Coming back from a match asks Steam
# once. A full master update waits 30 seconds of curtime. Inside that window,
# and also while that request is still arriving, Refresh blanks this page and
# pings its rows one at a time. The walk runs from the client frame, which
# still runs after the rows are hidden. A row comes back only after
# its own ping answers. A server that does not answer is removed when the walk finishes,
# including when none of them answer. Nothing paints that page back. The
# other page is not blanked. The pass does not cancel the rules query in
# flight; after 3 seconds it pings anyway. A ping that does not return is
# given 3 seconds, then the next row is sent. An empty master answer restores
# the save and does not enter this pass. A finished reply keeps servers the
# request did not cover. Both pages order the rows on
# screen with the game's own column comparison, reading the saved ping,
# name, players, mode, and map. Lowest ping stays at the top until a
# column click. While a refresh is still arriving, a tagged server the
# open filters reject is recorded and not constructed. An untagged server
# is constructed so the rules query can run. Layout during that arrival
# is on a timer. The cache file is written once when the reply finishes,
# and once more after a rules reply learns a playlist and the queue goes
# idle. A fallback ping updates that row in place. The open page is
# ordered once when those pings finish, and the column is left alone.
# The player range, gamemode, password, official, and mod
# checks use the saved rows, on both pages. A server hidden only by one of
# those checks comes back when the check includes it.
# The status line's first number is the visible vector length. The second
# is the master total. Item records are not changed to produce it.
# The InsFix setting can hide spam servers. The choice is one byte in
# cfg/insfix_spam.cfg, 0 or 1. A missing file is on. While it is on,
# addresses from the last list are left out of the menu page and are not
# constructed in the browser. Turning it off stops that immediately.
# An empty list hides nothing.
#
# Addresses are preferred image VAs. Every one of them is reached with a
# relative call or with "call / pop / add delta", so a rebase of client.dll
# stays valid. Helpers preserve ebx, esi, edi, and ebp.

.intel_syntax noprefix

.equ REQUEST,  0x102408f0
.equ REFILTER, 0x102246e0
.equ FILTERBUILD, 0x10224500
.equ REFRESH,  0x102214f0
.equ RULES,    0x102409b0
.equ STRICMP,  0x103df230
.equ STRCMP,   0x103df1d0
.equ FINDCHILD, 0x103f5560
# DialogListButton stores its choices in a vector at button+0x264.
# A click divides by the count, so an empty list crashes. LISTADD appends
# one 0x34-byte choice. STRSET copies a C string into one of its fields.
# SETIDX compares the label and only when button+0x208 is 3. The command
# lives at choice+0x20. STRGET returns that C string. ROWTEXT is the row's
# ApplySchemeSettings, which paints the label for the index at +0x260.
.equ LISTADD,  0x10215f20
.equ STRSET,   0x103e4ae0
.equ STRGET,   0x103e4c80
.equ SETIDX,   0x10216d40
.equ ROWTEXT,  0x10216480
# 0x103fe870 is IVPanel::SetVisible. 0x103fe600 only flips bit 0x1000
# at panel+0x64 and never touches the vpanel, so a call to it alone
# leaves the current settings page on screen.
.equ SETDRAW,  0x103fe870
.equ SETFLAG,  0x103fe600
.equ UIGET,    0x1020abb0
.equ PAGEGET,  0x103f29f0
.equ MALLOC,   0x101637d0
.equ CTOR,     0x1023d100
.equ ITEMCOPY, 0x1023f330
.equ SHOWHIDE, 0x10447fc0
.equ VALID,    0x10447af0
.equ SETSEL,   0x10240400
.equ SETPH,    0x103fd490
.equ POSTRULE, 0x10240e80
.equ SORT,     0x10240620
.equ QSORT,    0x10452c90
.equ DYNCAST,  0x104533f4
.equ GROW,     0x1042b7c0
.equ RESNAME,  0x1058ba20
.equ LOGTEXT,  0x1058ba30
.equ STEAM,    0x106461f0
# Ins2ClientStats. Lifetime ints live here after RequestCurrentStats.
# +0x60 is 1 once those ints are the stored Steam totals.
.equ STATS_OBJ, 0x10736740
# NWI summary table. The menu model uses tier and rank from a row here.
.equ STATS_TAB, 0x107365e8

.equ IAT_VFREE, 0x10497004
.equ IAT_VALLOC, 0x10497008
.equ IAT_CREATE, 0x10497030
.equ IAT_MODNAME, 0x10497054
.equ IAT_WRITE, 0x10497058
.equ IAT_GETMOD, 0x104970f4
.equ IAT_READ, 0x10497104
.equ IAT_LOADLIB, 0x1049713c
.equ IAT_GETPROC, 0x10497148
.equ IAT_CLOSE, 0x10497154
.equ IAT_LOG, 0x10497290

.equ R_CLEAR, 0x102214fd
.equ F_CLEAR, 0x102229c9
.equ F_EPI,   0x10222a1f
.equ P_CLEAR, 0x10223c11
.equ P_CONT,  0x10223c58
.equ RULES_CONT, 0x1023fe49
.equ FAIL_CONT, 0x1023fd09
.equ THINK_CONT, 0x1023f137
.equ VIS_CONT, 0x1024030f

.equ F_PL, 1
.equ F_QUEUED, 2
.equ F_FLY, 4
.equ F_SPAWNED, 8
.equ F_SEEN, 16
# On this pass, the row is on the page being refreshed and has not answered.
.equ F_AWAIT, 128
# Per page. One shared bit would let the other page clear a hide that
# this page's item byte still has to honor.
.equ F_PF1, 32
.equ F_PF2, 64
.equ KV_INT, 0x103e1580
# CVoiceStatus getter and the local scoreboard mute query. Both are thiscall
# except the getter, which takes no arguments and returns the object.
.equ VOICE_OBJ, 0x101e5f20
.equ PLAYER_BLOCKED, 0x101e63c0
.equ GETSTR, 0x103e16e0
.equ FINDKEY, 0x103e0e90
.equ ESIZE, 252
.equ MAXN, 512
.equ MAXFLY, 1
# Populated servers kept for the main-menu page. Not the browser table.
.equ MMAX, 128
.equ FMAX, 64
.equ FSIZE, 12

.equ O_IP, 0
.equ O_CPORT, 4
.equ O_QPORT, 6
.equ O_FLAGS, 8
.equ O_ENTRY, 12
.equ O_HANDLE, 16
.equ O_PANEL, 20
.equ O_PING, 24
.equ O_PLAYERS, 28
.equ O_MAXP, 32
.equ O_BOTS, 36
.equ O_PASS, 40
# Bytes between the password flag and the name. Not flag bits: a refresh
# keeps only F_PL, which would wipe a flag stored there.
.equ O_OFFICIAL, 41
.equ O_MOD, 42
.equ O_NAME, 44
.equ O_MAP, 108
.equ O_PL, 140
# 32 bytes. The second binding starts at the next dword.
.equ O_MODE, 204
.equ O_HANDLE2, 236
.equ O_PANEL2, 240
.equ O_ENTRY2, 244

.macro lea_va reg, addr
    call 1f
1:
    pop \reg
    add \reg, \addr - 1b
.endm

.macro call_iat slot
    lea_va eax, \slot
    call dword ptr [eax]
.endm

.text

# eax = vars. Preserves every other register.
.globl base
base:
    call 1f
1:
    pop eax
    add eax, vars - 1b
    ret

# eax = gpGlobals, or 0. The dword is read out of the relocated
# instruction at 0x10175791, so this cave does not hold a game address.
# Preserves every register except eax.
globals:
    call 1f
1:
    pop eax
    add eax, 0x10175791 - 1b
    mov eax, [eax]
    mov eax, [eax]
    ret

# edi = row, ecx = panel. eax = child index, edx = entry.
# Both are 0 when this panel has no widget. Index 0 is a real child.
# Preserves ebx, esi, edi, ebp, ecx.
bind_get:
    xor eax, eax
    xor edx, edx
    test ecx, ecx
    jz bg_out
    cmp ecx, [edi + O_PANEL]
    jne bg_2
    mov eax, [edi + O_HANDLE]
    mov edx, [edi + O_ENTRY]
    jmp bg_out
bg_2:
    cmp ecx, [edi + O_PANEL2]
    jne bg_out
    mov eax, [edi + O_HANDLE2]
    mov edx, [edi + O_ENTRY2]
bg_out:
    ret

# edi = row, ecx = panel, eax = child index, edx = entry.
# An empty first slot, or a slot already on this panel, is written first.
# Preserves ebx, esi, edi, ebp, ecx, eax, edx.
bind_set:
    test ecx, ecx
    jz bs_out
    cmp dword ptr [edi + O_PANEL], 0
    je bs_1
    cmp ecx, [edi + O_PANEL]
    je bs_1
    mov [edi + O_HANDLE2], eax
    mov [edi + O_PANEL2], ecx
    mov [edi + O_ENTRY2], edx
    jmp bs_out
bs_1:
    mov [edi + O_HANDLE], eax
    mov [edi + O_PANEL], ecx
    mov [edi + O_ENTRY], edx
bs_out:
    ret

# edi = row, ecx = panel. Clears only the slot for this panel.
# Preserves ebx, esi, edi, ebp, ecx.
bind_clear:
    test ecx, ecx
    jz bc_out
    cmp ecx, [edi + O_PANEL]
    jne bc_2
    mov dword ptr [edi + O_ENTRY], 0
    mov dword ptr [edi + O_HANDLE], 0
    mov dword ptr [edi + O_PANEL], 0
    jmp bc_out
bc_2:
    cmp ecx, [edi + O_PANEL2]
    jne bc_out
    mov dword ptr [edi + O_ENTRY2], 0
    mov dword ptr [edi + O_HANDLE2], 0
    mov dword ptr [edi + O_PANEL2], 0
bc_out:
    ret

# ecx = page. Points mm and list at that page and remembers it.
# Mode 1 is multiplayer and mode 2 is cooperative.
# Preserves ebx, esi, edi, ebp, ecx.
adopt_page:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    test ecx, ecx
    jz ap_out
    mov [ebx + mm - vars], ecx
    mov eax, [ecx + 0x3e8]
    mov [ebx + list - vars], eax
    mov eax, [ecx + 0x404]
    cmp eax, 1
    jne ap_mode2
    mov [ebx + held1 - vars], ecx
    jmp ap_out
ap_mode2:
    cmp eax, 2
    jne ap_out
    mov [ebx + held2 - vars], ecx
ap_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = server list. eax = the page that owns it, or 0.
# Only the page adopted from a live hook is read. The saved page pointers
# for the other mode are not followed: after a match they can be freed.
# Preserves ebx, esi, edi, ebp, ecx.
page_for_list:
    push ebx
    push ecx
    call base
    mov ebx, eax
    mov ecx, [esp]
    mov eax, [ebx + mm - vars]
    test eax, eax
    jz pf_none
    cmp ecx, [ebx + list - vars]
    jne pf_none
    cmp ecx, [eax + 0x3e8]
    je pf_out
pf_none:
    xor eax, eax
pf_out:
    pop ecx
    pop ebx
    ret

# ebx = vars. Forget every widget pointer. Does not read those pointers.
# Keeps the playlist bit. Preserves ebx, ebp.
wipe_slots:
    push esi
    push edi
    xor esi, esi
ws_loop:
    cmp esi, [ebx + count - vars]
    jge ws_q
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov dword ptr [edi + O_ENTRY], 0
    mov dword ptr [edi + O_HANDLE], 0
    mov dword ptr [edi + O_PANEL], 0
    mov dword ptr [edi + O_ENTRY2], 0
    mov dword ptr [edi + O_HANDLE2], 0
    mov dword ptr [edi + O_PANEL2], 0
    and dword ptr [edi + O_FLAGS], F_PL
    inc esi
    jmp ws_loop
ws_q:
    mov dword ptr [ebx + inflight - vars], 0
    mov dword ptr [ebx + qhead - vars], 0
    mov dword ptr [ebx + qtail - vars], 0
    pop edi
    pop esi
    ret

# ebx = vars. Drop this page's widget slot. The entry is not read.
# Preserves ebx, ebp.
clear_page_slots:
    push esi
    push edi
    push ecx
    mov eax, [ebx + list - vars]
    test eax, eax
    jz cps_out
    mov ecx, [eax + 0x194]
    test ecx, ecx
    jz cps_out
    xor esi, esi
cps_loop:
    cmp esi, [ebx + count - vars]
    jge cps_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    call bind_clear
    inc esi
    jmp cps_loop
cps_out:
    pop ecx
    pop edi
    pop esi
    ret

# ebx = vars. eax = 1 when this page still has a live row widget.
# Preserves ebx, ebp.
any_live:
    push esi
    push edi
    push ebp
    xor esi, esi
al_loop:
    cmp esi, [ebx + count - vars]
    jge al_no
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz al_no
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz al_next
    call row_child
    test eax, eax
    jnz al_yes
al_next:
    inc esi
    jmp al_loop
al_yes:
    mov eax, 1
    jmp al_out
al_no:
    xor eax, eax
al_out:
    pop ebp
    pop edi
    pop esi
    ret

# ebx = vars. Create a widget on the current page for each saved server
# that does not already have one there. Preserves ebx, ebp.
spawn_missing:
    push esi
    push edi
    xor esi, esi
sm_loop:
    cmp esi, [ebx + count - vars]
    jge sm_done
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz sm_done
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz sm_done
    call bind_get
    test edx, edx
    jnz sm_next
    # The page being refreshed keeps the saved rows the reply has not
    # reconfirmed. Closing the menu does not finish that reply, so those
    # rows are built without waiting for F_SEEN. An arrival that already
    # has a widget updates it.
    # A tagged row the open filters reject never gets a panel. An untagged
    # row still does: the rules query is issued on that entry.
    call open_reject
    test eax, eax
    jnz sm_next
    # The page being refreshed keeps the widgets it already has. A new one
    # would show up on the blank list. Rules wait until the walk finishes.
    # The other page may still gain a widget, and it does not join the queue.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je sm_make
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + pass_list - vars]
    je sm_next
    push esi
    call spawn_one
    pop esi
    jmp sm_next
sm_make:
    push esi
    call spawn_one
    pop esi
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    call enqueue
sm_next:
    inc esi
    jmp sm_loop
sm_done:
    pop edi
    pop esi
    ret

# ebx = vars. Put the saved servers on the current page when its visible
# list is empty. Widgets already on the page are kept. A reply still
# delivering rows on this list waits. refreshing may still be the old
# list. eax = 1 when the page is showing rows or was just rebuilt.
# eax = 0 when the caller should try again. Preserves ebx.
restore_paint:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne rp_later
    cmp dword ptr [ebx + count - vars], 0
    jle rp_done
    mov esi, [ebx + list - vars]
    test esi, esi
    jz rp_later
    mov eax, [ebx + refreshing - vars]
    test eax, eax
    jz rp_page
    cmp esi, eax
    jne rp_page
    cmp byte ptr [ebx + state - vars], 1
    jne rp_page
    cmp dword ptr [ebx + responded - vars], 0
    jg rp_later
rp_page:
    mov edi, [esi + 0x194]
    test edi, edi
    jz rp_later
    cmp dword ptr [edi + 0x1c0], 0
    jg rp_done
    call any_live
    test eax, eax
    jnz rp_build
    call clear_page_slots
    call spawn_missing
rp_build:
    mov ecx, [ebx + list - vars]
    call rebuild_visible
rp_done:
    mov eax, 1
    jmp rp_out
rp_later:
    xor eax, eax
rp_out:
    pop ebp
    pop edi
    pop esi
    ret

# ecx = live server-browser page. Paint this page from the saved list.
# A page that was rebuilt, or whose rows are gone, gets one master request
# once its playlist name is set. eax = 1 when the caller should not also
# rebuild: a request was just started, or this page's request is in flight.
# Preserves ebx, esi, edi, ebp.
ensure_page:
    push ebx
    push esi
    push edi
    push ebp
    mov edi, ecx
    call base
    mov ebx, eax
    test edi, edi
    jz ep_zero
    cmp dword ptr [edi + 0x3e8], 0
    jz ep_zero
    mov eax, [edi + 0x404]
    cmp eax, 1
    je ep_hold
    cmp eax, 2
    jne ep_zero
ep_hold:
    mov esi, [ebx + held1 - vars]
    cmp eax, 1
    je ep_old
    mov esi, [ebx + held2 - vars]
ep_old:
    mov ecx, edi
    call adopt_page
    test esi, esi
    jz ep_paint
    cmp esi, edi
    jne ep_new
    call any_live
    test eax, eax
    jnz ep_have
    cmp byte ptr [ebx + state - vars], 1
    je ep_busy
    # Widgets are gone but the saved pool is still here. Build this page
    # from that pool. A new master request would clear the page being
    # opened, which is how an empty coop refresh blanked multiplayer.
    cmp byte ptr [ebx + state - vars], 2
    jne ep_lost
    cmp dword ptr [ebx + count - vars], 0
    jg ep_paint2
ep_lost:
    call clear_page_slots
    mov byte ptr [ebx + want_auto - vars], 1
    jmp ep_decide
ep_have:
    # Widgets with an empty index are a blank page. The refresh cleared
    # that index after the rows were created. Fill it again unless a real
    # reply is using this list.
    mov eax, [ebx + list - vars]
    test eax, eax
    jz ep_decide
    mov eax, [eax + 0x194]
    test eax, eax
    jz ep_decide
    cmp dword ptr [eax + 0x1c0], 0
    jg ep_decide
    jmp ep_paint
ep_new:
    call wipe_slots
    mov eax, [edi + 0x404]
    cmp eax, 1
    jne ep_clr1
    mov dword ptr [ebx + held2 - vars], 0
    jmp ep_mark
ep_clr1:
    mov dword ptr [ebx + held1 - vars], 0
ep_mark:
    mov byte ptr [ebx + want_auto - vars], 1
ep_decide:
    cmp byte ptr [ebx + want_auto - vars], 0
    jz ep_paint
    cmp byte ptr [ebx + state - vars], 1
    je ep_busy
    cmp byte ptr [ebx + state - vars], 0
    je ep_paint
    cmp byte ptr [edi + 0x2d5], 0
    je ep_paint
    mov byte ptr [ebx + want_auto - vars], 0
    mov ecx, edi
    call REFRESH
    mov eax, 1
    jmp ep_out
ep_busy:
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + refreshing - vars]
    jne ep_owner
    cmp dword ptr [ebx + responded - vars], 0
    jg ep_one
ep_paint:
    cmp byte ptr [ebx + state - vars], 1
    jne ep_paint2
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + refreshing - vars]
    jne ep_paint2
    cmp dword ptr [ebx + responded - vars], 0
    jg ep_one
ep_paint2:
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne ep_defer
    cmp dword ptr [ebx + count - vars], 0
    jle ep_zero
    call any_live
    test eax, eax
    jz ep_spawn
    jmp ep_live
ep_live:
    # The visible index can still hold the other playlist after the two
    # pages shared a panel. Rebuild this page every time it is shown.
    # spawn_missing does not keep ecx. rebuild_visible reads the list from it.
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz ep_zero
    mov eax, [ecx + 0x194]
    test eax, eax
    jz ep_zero
    call spawn_missing
    mov ecx, [ebx + list - vars]
    call rebuild_visible
    jmp ep_zero
ep_spawn:
    call clear_page_slots
    call spawn_missing
    mov ecx, [ebx + list - vars]
    call rebuild_visible
ep_zero:
    xor eax, eax
    jmp ep_out
ep_defer:
    mov byte ptr [ebx + need_paint - vars], 1
    xor eax, eax
    jmp ep_out
ep_one:
    # Still receiving on this page. Show the servers that have answered
    # the tab now open, and do not run the stock walk over that list.
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne ep_busy_ret
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz ep_busy_ret
    mov eax, [ecx + 0x194]
    test eax, eax
    jz ep_busy_ret
    call spawn_missing
    mov ecx, [ebx + list - vars]
    call rebuild_visible
ep_busy_ret:
    mov eax, 1
    jmp ep_out
# state is 1 and this list is not refreshing. If no held page owns that
# pointer, the owner is gone. Do not read refreshing.
ep_owner:
    mov eax, [ebx + refreshing - vars]
    mov edx, [ebx + held1 - vars]
    test edx, edx
    jz ep_own2
    cmp eax, [edx + 0x3e8]
    je ep_paint
ep_own2:
    mov edx, [ebx + held2 - vars]
    test edx, edx
    jz ep_gone
    cmp eax, [edx + 0x3e8]
    je ep_paint
ep_gone:
    mov byte ptr [ebx + state - vars], 2
    jmp ep_paint2
ep_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = panel. Sets mm/list, loads the cache once, drops stale row pointers,
# and marks a list request in flight. Preserves ebx, esi, edi, ebp.
prepare:
    push ebx
    push esi
    push edi
    push ebp
    mov edi, ecx
    call base
    mov ebx, eax
    # FILTERBUILD asks Steam for mm/playlist:<this name>, not every server.
    # compact reads the copy. The page pointer stays in edi.
    push edi
    lea esi, [edi + 0x2d5]
    lea edi, [ebx + req_pl - vars]
    mov ecx, 64
    call copy_cap
    pop edi
    cmp byte ptr [ebx + req_pl - vars], 0
    setne al
    mov [ebx + req_scoped - vars], al
    mov ecx, edi
    call adopt_page
    mov eax, [ebx + list - vars]
    mov [ebx + refreshing - vars], eax
    test eax, eax
    jz pr_flags
    # A refresh settles on ping, lowest first. A column click after that
    # stays until the next refresh.
    mov dword ptr [eax + 0x31c], 0
    mov byte ptr [eax + 0x320], 0
pr_flags:
    # Drop a fallback ping before this page's entries are cleared.
    call stop_ping
    call load_cache
    call invalidate
    mov byte ptr [ebx + state - vars], 1
    mov dword ptr [ebx + responded - vars], 0
    mov dword ptr [ebx + settled - vars], 0
    mov dword ptr [ebx + settle_try - vars], 0
    mov byte ptr [ebx + sort_force - vars], 0
    mov byte ptr [ebx + spawned - vars], 0
    mov byte ptr [ebx + dropped - vars], 0
    mov byte ptr [ebx + did_hide - vars], 0
    mov byte ptr [ebx + saw_row - vars], 0
    mov byte ptr [ebx + saw_rules - vars], 0
    mov byte ptr [ebx + did_save - vars], 0
    mov dword ptr [ebx + lay_time - vars], 0
    mov byte ptr [ebx + need_list - vars], 0
    mov byte ptr [ebx + reply_swap - vars], 0
    mov byte ptr [ebx + in_list - vars], 0
    mov byte ptr [ebx + ping_gate - vars], 0
    mov dword ptr [ebx + pass_list - vars], 0
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. Cancel this page's rules query and forget this page's widget.
# The other page's widget stays. in_pump blocks a cancel callback from
# starting another query mid-wipe.
invalidate:
    push esi
    push edi
    push ebp
    movzx eax, byte ptr [ebx + in_pump - vars]
    push eax
    mov byte ptr [ebx + in_pump - vars], 1
    mov eax, [ebx + list - vars]
    test eax, eax
    jz inv_q
    mov ebp, [eax + 0x194]
    xor esi, esi
inv_loop:
    cmp esi, [ebx + count - vars]
    jge inv_q
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    test dword ptr [edi + O_FLAGS], F_FLY
    jz inv_clear
    mov ecx, ebp
    call bind_get
    test edx, edx
    jz inv_clear
    push edx
    call row_child
    pop edx
    test eax, eax
    jz inv_clear
    mov ecx, edx
    call cancel_query
inv_clear:
    and dword ptr [edi + O_FLAGS], F_PL
    mov ecx, ebp
    call bind_clear
    inc esi
    jmp inv_loop
inv_q:
    mov dword ptr [ebx + inflight - vars], 0
    mov dword ptr [ebx + qhead - vars], 0
    mov dword ptr [ebx + qtail - vars], 0
    pop eax
    mov byte ptr [ebx + in_pump - vars], al
    pop ebp
    pop edi
    pop esi
    ret

# ecx = CServerListEntry. Preserves ebx, esi, edi, ebp.
cancel_query:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    cmp dword ptr [ebx + 0x1f0], -1
    je cq_out
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz cq_out
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz cq_out
    mov eax, [ecx]
    push dword ptr [ebx + 0x1f0]
    call dword ptr [eax + 0x40]
    mov dword ptr [ebx + 0x1f0], -1
cq_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# --- playlist match -------------------------------------------------------
# ecx = playlist cstring. edx = mode cstring, or 0 when the caller has no
# mode. eax = 1 show, 0 hide. Preserves ebx, esi, edi, ebp. edx is not kept.
# All of pvp keeps sustained, tactical, competitive, and custom. A custom
# server whose mode is checkpoint, hunt, survival, outpost, or conquer is a
# coop server and stays off that tab. An empty mode is not a rejection.
match_show:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 96
    mov edi, ecx
    mov [ebp - 76], edx
    call base
    mov ebx, eax
    mov eax, [ebx + mm - vars]
    test eax, eax
    jz ms_show
    cmp byte ptr [eax + 0x2d5], 0
    jz ms_show
    cmp byte ptr [edi], 0
    jz ms_hide
    lea esi, [eax + 0x2d5]
    lea edx, [ebp - 72]
    mov ecx, 63
ms_cp:
    mov al, [esi]
    cmp al, 0x23
    je ms_z
    mov [edx], al
    test al, al
    jz ms_do
    inc esi
    inc edx
    dec ecx
    jnz ms_cp
ms_z:
    mov byte ptr [edx], 0
ms_do:
    lea edx, [ebp - 72]
    push edx
    lea_va eax, s_all
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jz ms_coop
    lea edx, [ebp - 72]
    push edx
    lea_va eax, s_pvp
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jnz ms_exact
    # All of pvp. Sustained, tactical, competitive, and custom PvP. Custom
    # coop stays off this tab. Every other tab stays an exact match.
    lea_va eax, s_sus
    call ms_is
    jz ms_show
    lea_va eax, s_tac
    call ms_is
    jz ms_show
    lea_va eax, s_comp
    call ms_is
    jz ms_show
    lea_va eax, s_custom
    call ms_is
    jnz ms_hide
    mov ecx, [ebp - 76]
    test ecx, ecx
    jz ms_show
    cmp byte ptr [ecx], 0
    jz ms_show
    call mode_is_coop
    test eax, eax
    jnz ms_hide
    jmp ms_show
ms_coop:
    # This tab is the union of the four default coop playlists. Every other
    # tab stays an exact match, so nwi/coop does not include nwi/coop_hardcore.
    lea_va eax, s_conq
    call ms_is
    jz ms_show
    lea_va eax, s_coop
    call ms_is
    jz ms_show
    lea_va eax, s_hard
    call ms_is
    jz ms_show
    lea_va eax, s_elite
    call ms_is
    jz ms_show
    jmp ms_hide
ms_exact:
    lea eax, [ebp - 72]
    push edi
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jnz ms_hide
ms_show:
    mov eax, 1
    jmp ms_out
ms_hide:
    xor eax, eax
ms_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# eax = playlist literal. edi = server playlist. ZF set when they are equal.
# Preserves ebx, esi, edi, ebp.
ms_is:
    push edi
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    ret

# ecx = gamemode. eax = 1 when it is one of the coop modes. Empty is not.
# Preserves ebx, esi, edi, ebp.
mode_is_coop:
    push ebx
    push esi
    push edi
    push ebp
    mov edi, ecx
    cmp byte ptr [edi], 0
    jz mic_no
    lea_va eax, s_checkpoint
    call ms_is
    jz mic_yes
    lea_va eax, s_hunt
    call ms_is
    jz mic_yes
    lea_va eax, s_survival
    call ms_is
    jz mic_yes
    lea_va eax, s_outpost
    call ms_is
    jz mic_yes
    lea_va eax, s_gconq
    call ms_is
    jnz mic_no
mic_yes:
    mov eax, 1
    jmp mic_out
mic_no:
    xor eax, eax
mic_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edx = 1 to show, 0 to hide. edi = row.
# SHOWHIDE passes that straight to SetVisible, where 1 is visible.
# Uses the widget on the current list. A miss does not clear either slot.
# Index 0 is a real child. Preserves ebx, esi, edi, ebp, and edx.
safe_show:
    push ebx
    push esi
    push edi
    push ebp
    push edx
    call base
    mov ebx, eax
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz ss_dead
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz ss_dead
    call bind_get
    test edx, edx
    jz ss_dead
    test eax, eax
    js ss_dead
    mov edx, eax
    mov esi, [ebx + list - vars]
    mov esi, [esi + 0x194]
    cmp edx, [esi + 0x190]
    jge ss_dead
    cmp edx, [esi + 0x1ac]
    jg ss_dead
    mov eax, [esi + 0x18c]
    test eax, eax
    jz ss_dead
    mov ecx, edx
    add ecx, ecx
    cmp dword ptr [eax + ecx * 8], 0
    jz ss_dead
    # A rules reply must not light a row this refresh is still waiting on.
    mov eax, [esp]
    test eax, eax
    jz ss_call
    cmp byte ptr [ebx + ping_gate - vars], 0
    je ss_call
    mov ecx, [ebx + list - vars]
    cmp ecx, [ebx + pass_list - vars]
    jne ss_call
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jnz ss_out
ss_call:
    mov eax, [esp]
    mov ecx, esi
    push eax
    push edx
    call SHOWHIDE
    jmp ss_out
ss_dead:
    # The child pointer can be missing for a row the list still has. Forgetting
    # the handle here makes the next rebuild treat that row as gone and clear
    # the whole visible list.
ss_out:
    pop edx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Show or hide every row that still has a panel. Preserves callee-saved regs.
.globl apply_all
apply_all:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    xor esi, esi
aa_loop:
    cmp esi, [ebx + count - vars]
    jge aa_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz aa_next
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz aa_next
    test dword ptr [edi + O_FLAGS], F_PL
    jz aa_unknown
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call match_show
    jmp aa_vis
aa_unknown:
    xor eax, eax
    mov ecx, [ebx + mm - vars]
    test ecx, ecx
    jz aa_force
    cmp byte ptr [ecx + 0x2d5], 0
    jnz aa_vis
aa_force:
    mov eax, 1
aa_vis:
    xor ecx, ecx
    test al, al
    setnz cl
    mov edx, ecx
    call safe_show
aa_next:
    inc esi
    jmp aa_loop
aa_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# esi = table index, edi = row, ebx = vars.
enqueue:
    test dword ptr [edi + O_FLAGS], F_PL
    jnz eq_out
    test dword ptr [edi + O_FLAGS], F_QUEUED
    jnz eq_out
    test dword ptr [edi + O_FLAGS], F_FLY
    jnz eq_out
    cmp dword ptr [edi + O_ENTRY], 0
    jne eq_go
    cmp dword ptr [edi + O_ENTRY2], 0
    jz eq_out
eq_go:
    mov eax, [ebx + qtail - vars]
    mov ecx, eax
    inc ecx
    and ecx, 511
    cmp ecx, [ebx + qhead - vars]
    je eq_out
    mov edx, eax
    shl edx, 2
    mov [ebx + edx + queue - vars], esi
    mov [ebx + qtail - vars], ecx
    or dword ptr [edi + O_FLAGS], F_QUEUED
eq_out:
    ret

# ebx = vars. While servers are still arriving, keep the open page on the
# playlist, mode, player, password, official, and mod checks, and in the
# current column order. The row tick is outside Steam's callback. A reply
# that has not bound a row yet is left for the pass after the reply.
# Preserves ebx.
settle_fill:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + state - vars], 1
    jne sf_out
    cmp dword ptr [ebx + responded - vars], 0
    jle sf_out
    mov eax, [ebx + responded - vars]
    cmp eax, [ebx + settled - vars]
    je sf_out
    cmp eax, [ebx + settle_try - vars]
    je sf_out
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz sf_out
    # Paint the page on screen, including when it is not the page the
    # reply is filling. A tab change during the replies otherwise keeps
    # the previous page's rows.
    mov byte ptr [ebx + arrival_kept - vars], 0
    mov byte ptr [ebx + no_lay - vars], 1
    call spawn_missing
    mov ecx, [ebx + list - vars]
    call rebuild_visible
    mov byte ptr [ebx + no_lay - vars], 0
    mov eax, [ebx + responded - vars]
    mov [ebx + settle_try - vars], eax
    cmp byte ptr [ebx + arrival_kept - vars], 0
    jne sf_out
    mov byte ptr [ebx + sort_force - vars], 1
    mov ecx, [ebx + list - vars]
    call order_saved
    mov byte ptr [ebx + sort_force - vars], 0
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz sf_out
    mov ecx, [ecx + 0x194]
    call layout_if_due
    mov eax, [ebx + responded - vars]
    mov [ebx + settled - vars], eax
sf_out:
    pop ebp
    pop edi
    pop esi
    ret

.globl pump
pump:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    # ServerResponded and the rules callbacks run inside Steam's own
    # message buffer. Starting another ServerRules there corrupts that
    # buffer. The row tick is outside the callback, which is where the
    # game itself queries the selected row.
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne pu_out
    cmp byte ptr [ebx + in_pump - vars], 0
    jne pu_out
    mov byte ptr [ebx + in_pump - vars], 1
    # A refused reply asks for the saved rows. Paint them once the callback
    # has returned and this page has none.
    cmp byte ptr [ebx + need_paint - vars], 0
    je pu_blank
    # A pass owns this page. Painting the save would undo the blank.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je pu_restore
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + pass_list - vars]
    jne pu_restore
    mov byte ptr [ebx + need_paint - vars], 0
    jmp pu_blank
pu_restore:
    call restore_paint
    test eax, eax
    jz pu_blank
    mov byte ptr [ebx + need_paint - vars], 0
pu_blank:
    # The click landed inside a callback. Hide the page from this tick.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je pu_state
    cmp dword ptr [ebx + ping_at - vars], -1
    jne pu_state
    call blank_page
    mov dword ptr [ebx + ping_at - vars], 0
pu_state:
    # Filter and order rows that have already arrived. Rules stay off until
    # the reply finishes. Hiding from inside the Steam callback is the path
    # that closed the game.
    call settle_fill
    cmp byte ptr [ebx + state - vars], 2
    jne pu_done
    call hide_unknown
    # A rules reply learned a playlist outside this tick. Put that row
    # on or off the open tab without sorting: sorting on every reply
    # made the rows jump for the whole pass.
    cmp byte ptr [ebx + need_list - vars], 0
    je pu_loop
    mov byte ptr [ebx + need_list - vars], 0
    mov byte ptr [ebx + no_sort - vars], 1
    mov byte ptr [ebx + no_lay - vars], 1
    call spawn_missing
    mov ecx, [ebx + list - vars]
    call rebuild_visible
    mov byte ptr [ebx + no_sort - vars], 0
    mov byte ptr [ebx + no_lay - vars], 0
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz pu_loop
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz pu_loop
    call layout_if_due
pu_loop:
    # Rules and a ping share Steam's reply buffer. The memory-refresh pass
    # owns that buffer until it finishes.
    cmp byte ptr [ebx + ping_gate - vars], 0
    jne pu_done
    cmp dword ptr [ebx + inflight - vars], MAXFLY
    jge pu_done
    mov eax, [ebx + qhead - vars]
    cmp eax, [ebx + qtail - vars]
    je pu_done
    # The selected row's own Think also calls ServerRules. A second query
    # at the same time corrupts Steam's reply buffer.
    call rules_busy
    test eax, eax
    jnz pu_done
    mov eax, [ebx + qhead - vars]
    mov ecx, eax
    inc eax
    and eax, 511
    mov [ebx + qhead - vars], eax
    shl ecx, 2
    mov esi, [ebx + ecx + queue - vars]
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    and dword ptr [edi + O_FLAGS], 0xfffffffd
    # Only the open page's live widget is queried. The other page's entry,
    # and any entry left behind by a destroyed menu, is not read.
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz pu_loop
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz pu_loop
    push ecx
    call bind_get
    test edx, edx
    jz pu_noent
    push edx
    call row_child
    pop edx
    test eax, eax
    jz pu_noent
    pop ecx
    mov esi, edx
    jmp pu_ent
pu_noent:
    pop ecx
    jmp pu_loop
pu_ent:
    mov esi, edx
    test dword ptr [edi + O_FLAGS], F_PL
    jnz pu_loop
    test dword ptr [edi + O_FLAGS], F_FLY
    jnz pu_loop
    mov ecx, esi
    cmp dword ptr [ecx + 0x1f0], -1
    jne pu_loop
    cmp dword ptr [ecx + 0x200], 0
    je pu_loop
    cmp word ptr [ecx + 0x1fe], 0
    je pu_loop
    or dword ptr [edi + O_FLAGS], F_FLY
    inc dword ptr [ebx + inflight - vars]
    push ebx
    push edi
    mov ecx, esi
    # A rules reply can run before ServerRules returns. Depth stays raised
    # across that reply so it cannot start another query.
    inc byte ptr [ebx + cb_depth - vars]
    call issue_rules
    dec byte ptr [ebx + cb_depth - vars]
    pop edi
    pop ebx
    # One query per tick. A synchronous reply runs before this returns,
    # and another ServerRules from here would still be inside that reply.
    mov ecx, esi
    test ecx, ecx
    jz pu_undo
    cmp dword ptr [ecx + 0x1f0], -1
    jne pu_done
    test dword ptr [edi + O_FLAGS], F_FLY
    jz pu_done
pu_undo:
    and dword ptr [edi + O_FLAGS], 0xfffffffb
    cmp dword ptr [ebx + inflight - vars], 0
    je pu_done
    dec dword ptr [ebx + inflight - vars]
    jmp pu_done
pu_done:
    # One server of this page's pass. Rules stay off while that pass runs.
    call pass_step
    cmp byte ptr [ebx + ping_gate - vars], 0
    je pu_sort
    cmp dword ptr [ebx + ping_at - vars], -1
    je pu_sort
    # The row that last ticked may belong to the other page. Paint the page
    # this pass blanked, which is the one whose list is pass_list.
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz pu_sort
    mov ecx, [ebx + held1 - vars]
    test ecx, ecx
    jz pu_pass2
    cmp eax, [ecx + 0x3e8]
    je pu_pass_adopt
pu_pass2:
    mov ecx, [ebx + held2 - vars]
    test ecx, ecx
    jz pu_sort
    cmp eax, [ecx + 0x3e8]
    jne pu_sort
pu_pass_adopt:
    call adopt_page
    mov ecx, [ebx + pass_list - vars]
    call rebuild_visible
pu_sort:
    # Ordering on every reply is what made the rows swap for the whole pass.
    cmp byte ptr [ebx + need_sort - vars], 0
    je pu_save
    cmp byte ptr [ebx + in_list - vars], 0
    jne pu_save
    cmp byte ptr [ebx + state - vars], 1
    je pu_save
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz pu_ns_clear
    # Clear before the sort. A ping that arrives while the rows are moving
    # sets the flag again and is ordered on the next tick.
    mov byte ptr [ebx + need_sort - vars], 0
    call order_saved
    mov ecx, [ebx + list - vars]
    mov ecx, [ecx + 0x194]
    call layout_now
    jmp pu_save
pu_ns_clear:
    mov byte ptr [ebx + need_sort - vars], 0
pu_save:
    cmp dword ptr [ebx + inflight - vars], 0
    jne pu_clear
    mov eax, [ebx + qhead - vars]
    cmp eax, [ebx + qtail - vars]
    jne pu_clear
    cmp byte ptr [ebx + state - vars], 2
    jne pu_clear
    cmp byte ptr [ebx + did_save - vars], 0
    jne pu_clear
    call save_cache
    mov byte ptr [ebx + did_save - vars], 1
pu_clear:
    mov byte ptr [ebx + in_pump - vars], 0
pu_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = CServerListEntry. Ask Steam for rules and store the handle.
# 0x102409b0 also logs and writes "Querying..." into the row. That label
# update is built for the one selected row, and running it for every server
# crashes the panel system a few seconds after the list appears.
issue_rules:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    call base
    cmp byte ptr [eax + saw_rules - vars], 0
    jne ir_known
    mov byte ptr [eax + saw_rules - vars], 1
    lea eax, [eax + s_tr_rules - vars]
    call trace
ir_known:
    cmp dword ptr [ebx + 0x1f0], -1
    je ir_send
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ir_send
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ir_send
    mov eax, [ecx]
    push dword ptr [ebx + 0x1f0]
    call dword ptr [eax + 0x40]
    mov dword ptr [ebx + 0x1f0], -1
ir_send:
    mov dword ptr [ebx + 0x1f4], 3
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ir_fail
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ir_fail
    lea eax, [ebx + 0x188]
    push eax
    movzx eax, word ptr [ebx + 0x1fe]
    push eax
    push dword ptr [ebx + 0x200]
    mov eax, [ecx]
    call dword ptr [eax + 0x3c]
    mov [ebx + 0x1f0], eax
    jmp ir_out
ir_fail:
    mov dword ptr [ebx + 0x1f0], -1
ir_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = entry. Cancel the ping handle. Preserves ebx, esi, edi, ebp, ecx.
cancel_ping:
    push eax
    push edx
    cmp dword ptr [ecx + 0x1f8], -1
    je cpi_out
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz cpi_clear
    mov edx, [eax + 0x1c]
    test edx, edx
    jz cpi_clear
    mov eax, [edx]
    push ecx
    push dword ptr [ecx + 0x1f8]
    mov ecx, edx
    call dword ptr [eax + 0x40]
    pop ecx
cpi_clear:
    mov dword ptr [ecx + 0x1f8], -1
cpi_out:
    pop edx
    pop eax
    ret

# A new refresh must not leave a ping aimed at an entry it is about to drop.
# Preserves ebx, esi, edi, ebp, ecx.
stop_ping:
    push ebx
    push ecx
    call base
    mov ebx, eax
    mov dword ptr [ebx + ping_at - vars], 0
    mov ecx, [ebx + ping_ent - vars]
    mov dword ptr [ebx + ping_ent - vars], 0
    test ecx, ecx
    jz spn_out
    call cancel_ping
spn_out:
    pop ecx
    pop ebx
    ret

# ecx = entry. PingServer, handle at entry+0x1f8, callback at entry+0x18c.
# No log: the game's wrapper prints one line per server. Preserves
# ebx, esi, edi, ebp.
issue_ping:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    call cancel_ping
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ipi_fail
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ipi_fail
    lea eax, [ebx + 0x18c]
    push eax
    movzx eax, word ptr [ebx + 0x1fe]
    push eax
    push dword ptr [ebx + 0x200]
    mov eax, [ecx]
    call dword ptr [eax + 0x34]
    mov [ebx + 0x1f8], eax
    jmp ipi_out
ipi_fail:
    mov dword ptr [ebx + 0x1f8], -1
ipi_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. eax = 1 when some saved row still has an entry object.
# Preserves ebx, ebp.
any_entry:
    push esi
    push edi
    xor esi, esi
ae_loop:
    cmp esi, [ebx + count - vars]
    jge ae_no
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp dword ptr [edi + O_ENTRY], 0
    jne ae_yes
    cmp dword ptr [edi + O_ENTRY2], 0
    jne ae_yes
    inc esi
    jmp ae_loop
ae_yes:
    mov eax, 1
    jmp ae_out
ae_no:
    xor eax, eax
ae_out:
    pop edi
    pop esi
    ret

# eax = pointer to a curtime stamp. eax = 1 when that stamp is at least
# ping_lim seconds old, or when gpGlobals is missing. Preserves
# ebx, ecx, edx, esi, edi, ebp.
timed_out:
    push ecx
    push edx
    mov ecx, eax
    call globals
    test eax, eax
    jz to_yes
    movss xmm0, dword ptr [eax + 0xc]
    ucomiss xmm0, dword ptr [ecx]
    jb to_yes
    subss xmm0, dword ptr [ecx]
    ucomiss xmm0, dword ptr [ebx + ping_lim - vars]
    jb to_no
to_yes:
    mov eax, 1
    jmp to_out
to_no:
    xor eax, eax
to_out:
    pop edx
    pop ecx
    ret

# edx = pointer. Stores gpGlobals curtime, or 0 when globals is missing.
# Preserves ebx, ecx, edx, esi, edi, ebp.
stamp_now:
    push eax
    call globals
    test eax, eax
    jz sn_zero
    mov eax, [eax + 0xc]
    mov [edx], eax
    jmp sn_out
sn_zero:
    mov dword ptr [edx], 0
sn_out:
    pop eax
    ret

# ebx = vars. One saved server of the current pass. A ping is finished when
# its handle is -1 or when 3 seconds have passed. Does not restore the page.
# Preserves ebx, ebp.
pass_step:
    push esi
    push edi
    push ecx
    cmp byte ptr [ebx + ping_gate - vars], 0
    je ps_out
    cmp dword ptr [ebx + ping_at - vars], -1
    je ps_out
    cmp byte ptr [ebx + state - vars], 1
    je ps_out
    cmp dword ptr [ebx + inflight - vars], 0
    je ps_wait
    lea eax, [ebx + pass_t0 - vars]
    call timed_out
    test eax, eax
    jz ps_out
    mov dword ptr [ebx + inflight - vars], 0
    xor esi, esi
ps_fly:
    cmp esi, [ebx + count - vars]
    jge ps_wait
    imul edi, esi, ESIZE
    and dword ptr [ebx + edi + tab - vars + O_FLAGS], 0xfffffffb
    inc esi
    jmp ps_fly
ps_wait:
    mov ecx, [ebx + ping_ent - vars]
    test ecx, ecx
    jz ps_next
    cmp dword ptr [ecx + 0x1f8], -1
    je ps_clear
    lea eax, [ebx + ping_t0 - vars]
    call timed_out
    test eax, eax
    jz ps_out
    mov ecx, [ebx + ping_ent - vars]
    call cancel_ping
ps_clear:
    mov dword ptr [ebx + ping_ent - vars], 0
ps_next:
    mov esi, [ebx + ping_at - vars]
    cmp esi, [ebx + count - vars]
    jge ps_fin
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    inc dword ptr [ebx + ping_at - vars]
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jz ps_next
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz ps_next
    mov ecx, [eax + 0x194]
    test ecx, ecx
    jz ps_next
    call bind_get
    test edx, edx
    jz ps_next
    cmp dword ptr [edx + 0x200], 0
    je ps_next
    cmp word ptr [edx + 0x1fe], 0
    je ps_next
    mov [ebx + ping_ent - vars], edx
    lea edx, [ebx + ping_t0 - vars]
    call stamp_now
    mov ecx, [ebx + ping_ent - vars]
    inc byte ptr [ebx + cb_depth - vars]
    call issue_ping
    dec byte ptr [ebx + cb_depth - vars]
    # A reply that ran inside PingServer cleared F_AWAIT and left the
    # handle unread. Cancel that id so the next tick is not a 3 second wait.
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jnz ps_out
    mov ecx, [ebx + ping_ent - vars]
    test ecx, ecx
    jz ps_out
    call cancel_ping
    mov dword ptr [ebx + ping_ent - vars], 0
    jmp ps_out
ps_fin:
    call pass_finish
ps_out:
    pop ecx
    pop edi
    pop esi
    ret

# ebx = vars. The walk is done. Drop rows still marked F_AWAIT, destroy
# only that row's child on the pass page, and draw whoever answered.
# Preserves ebx.
pass_finish:
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 8
    mov dword ptr [ebp - 4], 0
    mov dword ptr [ebp - 8], 0
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz pf_pack
    mov eax, [eax + 0x194]
    mov [ebp - 8], eax
pf_pack:
    xor esi, esi
pf_pl:
    cmp esi, [ebx + count - vars]
    jge pf_counted
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jnz pf_drop
    mov eax, [ebp - 4]
    cmp eax, esi
    je pf_held
    push esi
    mov esi, edi
    mov ecx, ESIZE
    mov eax, [ebp - 4]
    imul eax, eax, ESIZE
    lea edi, [ebx + eax + tab - vars]
    cld
    rep movsb
    pop esi
pf_held:
    inc dword ptr [ebp - 4]
    jmp pf_step
pf_drop:
    mov ecx, [ebp - 8]
    test ecx, ecx
    jz pf_zero
    call bind_get
    test edx, edx
    jz pf_zero
    push eax
    push edx
    mov ecx, edx
    call cancel_ping
    mov ecx, [esp]
    call cancel_query
    pop edx
    pop eax
    cmp dword ptr [edx + 0x1f0], -1
    jne pf_zero
    mov edx, [ebp - 8]
    cmp eax, [edx + 0x190]
    jge pf_zero
    cmp eax, [edx + 0x1ac]
    jg pf_zero
    push edx
    mov edx, [edx + 0x18c]
    test edx, edx
    jz pf_pop
    push eax
    mov ecx, eax
    add ecx, ecx
    cmp dword ptr [edx + ecx * 8], 0
    pop eax
    jz pf_pop
    pop edx
    mov ecx, edx
    mov edx, eax
    mov eax, [ecx]
    push edx
    call dword ptr [eax + 0x3bc]
    jmp pf_zero
pf_pop:
    pop edx
pf_zero:
    mov dword ptr [edi + O_ENTRY], 0
    mov dword ptr [edi + O_HANDLE], 0
    mov dword ptr [edi + O_PANEL], 0
    mov dword ptr [edi + O_ENTRY2], 0
    mov dword ptr [edi + O_HANDLE2], 0
    mov dword ptr [edi + O_PANEL2], 0
pf_step:
    inc esi
    jmp pf_pl
pf_counted:
    mov eax, [ebp - 4]
    mov [ebx + count - vars], eax
    mov dword ptr [ebx + inflight - vars], 0
    mov dword ptr [ebx + qhead - vars], 0
    mov dword ptr [ebx + qtail - vars], 0
    xor esi, esi
pf_re:
    cmp esi, [ebx + count - vars]
    jge pf_fly
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    and dword ptr [edi + O_FLAGS], 0xfffffffd
    call enqueue
    inc esi
    jmp pf_re
pf_fly:
    xor esi, esi
pf_fly_loop:
    cmp esi, [ebx + count - vars]
    jge pf_paint
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ecx, [edi + O_ENTRY]
    test ecx, ecx
    jz pf_fly2
    cmp dword ptr [ecx + 0x1f0], -1
    jne pf_fly_set
pf_fly2:
    mov ecx, [edi + O_ENTRY2]
    test ecx, ecx
    jz pf_fly_next
    cmp dword ptr [ecx + 0x1f0], -1
    je pf_fly_next
pf_fly_set:
    or dword ptr [edi + O_FLAGS], F_FLY
    mov dword ptr [ebx + inflight - vars], 1
pf_fly_next:
    inc esi
    jmp pf_fly_loop
pf_paint:
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + pass_list - vars]
    jne pf_save
    test eax, eax
    jz pf_save
    mov ecx, eax
    call rebuild_visible
pf_save:
    call save_cache
    mov byte ptr [ebx + did_save - vars], 1
    mov byte ptr [ebx + ping_gate - vars], 0
    mov dword ptr [ebx + pass_list - vars], 0
    mov dword ptr [ebx + ping_ent - vars], 0
    mov dword ptr [ebx + ping_at - vars], 0
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    ret

# esi = entry that was pinged, eax = gameserveritem. Copies the new counts
# into the saved row and onto the other page's entry. Preserves ebx, ebp, ecx.
absorb_item:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    push eax
    call base
    mov ebx, eax
    pop eax
    test eax, eax
    jz ai_out
    test esi, esi
    jz ai_out
    xor ecx, ecx
ai_loop:
    cmp ecx, [ebx + count - vars]
    jge ai_out
    imul edi, ecx, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp dword ptr [edi + O_ENTRY], esi
    je ai_hit
    cmp dword ptr [edi + O_ENTRY2], esi
    je ai_hit
    inc ecx
    jmp ai_loop
ai_hit:
    # The answer clears the wait. It is not a master-reply mark, and the
    # row tick outside this callback is what draws the row.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je ai_copy
    and dword ptr [edi + O_FLAGS], 0xffffff7f
ai_copy:
    mov edx, eax
    mov eax, [edx + 8]
    mov [edi + O_PING], eax
    mov eax, [edx + 0x94]
    mov [edi + O_PLAYERS], eax
    mov eax, [edx + 0x98]
    mov [edi + O_MAXP], eax
    mov eax, [edx + 0x9c]
    mov [edi + O_BOTS], eax
    mov al, [edx + 0xa0]
    mov [edi + O_PASS], al
    push edx
    push edi
    lea esi, [edx + 0xac]
    lea edi, [edi + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edi
    pop edx
    push edx
    push edi
    lea esi, [edx + 0x2e]
    lea edi, [edi + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edi
    pop edx
    mov ecx, [edi + O_ENTRY]
    cmp ecx, [esp + 12]
    jne ai_mirror
    mov ecx, [edi + O_ENTRY2]
ai_mirror:
    test ecx, ecx
    jz ai_tags
    cmp ecx, [esp + 12]
    je ai_tags
    push edx
    push edi
    push edx
    call ITEMCOPY
    pop edi
    pop edx
ai_tags:
    mov ecx, edx
    call parse_tags
ai_out:
    pop ecx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Ping reply. ecx is the callback object (entry + 0x18c). The server item
# is the one argument. The original body then copies that item onto the
# entry that was queried.
.globl hook_ping
hook_ping:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    mov esi, ecx
    sub esi, 0x18c
    mov eax, [esp + 24]
    call absorb_item
    pop ecx
    pop ebp
    pop edi
    pop esi
    pop ebx
    push ebp
    mov ebp, esp
    push ecx
    push esi
    jmp 0x10240355

# edi = rules-response object (entry + 0x188).
rules_finished:
    push ebx
    push esi
    push edi
    push ebp
    mov esi, edi
    sub esi, 0x188
    call base
    mov ebx, eax
    inc byte ptr [ebx + cb_depth - vars]
    xor ecx, ecx
rf_loop:
    cmp ecx, [ebx + count - vars]
    jge rf_out
    imul eax, ecx, ESIZE
    lea edx, [ebx + eax + tab - vars]
    cmp dword ptr [edx + O_ENTRY], esi
    je rf_hit
    cmp dword ptr [edx + O_ENTRY2], esi
    je rf_hit
    inc ecx
    jmp rf_loop
rf_hit:
    push edx
    mov ecx, esi
    call cancel_query
    pop edx
    test dword ptr [edx + O_FLAGS], F_FLY
    jz rf_out
    and dword ptr [edx + O_FLAGS], 0xfffffffb
    cmp dword ptr [ebx + inflight - vars], 0
    je rf_keep
    dec dword ptr [ebx + inflight - vars]
rf_keep:
    # A rules reply that never sent sv_playlist keeps the saved name.
    test dword ptr [edx + O_FLAGS], F_PL
    jnz rf_pump
    cmp byte ptr [edx + O_PL], 0
    jz rf_pump
    or dword ptr [edx + O_FLAGS], F_PL
    # The reply-end save ran before this playlist was known. One later
    # idle pump writes the table again. A ping does not clear the flag.
    # The open tab was built before this name existed, so the next tick
    # rebuilds it.
    mov byte ptr [ebx + did_save - vars], 0
    mov byte ptr [ebx + need_list - vars], 1
    push edx
    lea ecx, [edx + O_PL]
    lea edx, [edx + O_MODE]
    call match_show
    pop edx
    xor ecx, ecx
    test al, al
    setnz cl
    mov edi, edx
    mov edx, ecx
    call safe_show
rf_pump:
rf_out:
    dec byte ptr [ebx + cb_depth - vars]
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# esi = src, edi = dst, ecx = cap including the NUL. Preserves ebx.
copy_cap:
    push ebx
    xor eax, eax
    test ecx, ecx
    jz cc_out
    dec ecx
cc_loop:
    mov al, [esi]
    mov [edi], al
    test al, al
    jz cc_out
    inc esi
    inc edi
    dec ecx
    jnz cc_loop
    mov byte ptr [edi], 0
cc_out:
    pop ebx
    ret

# Remove panels created from the cache so a live reply does not duplicate them.
# ebx = vars. Preserves ebx.
drop_spawned:
    push ebx
    push esi
    push edi
    push ebp
    movzx eax, byte ptr [ebx + in_pump - vars]
    push eax
    mov byte ptr [ebx + in_pump - vars], 1
    cmp byte ptr [ebx + dropped - vars], 0
    jne ds_out
    mov byte ptr [ebx + dropped - vars], 1
    mov eax, [ebx + list - vars]
    test eax, eax
    jz ds_out
    mov ebp, [eax + 0x194]
    test ebp, ebp
    jz ds_out
    xor esi, esi
ds_loop:
    cmp esi, [ebx + count - vars]
    jge ds_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    test dword ptr [edi + O_FLAGS], F_SPAWNED
    jz ds_next
    mov ecx, ebp
    call bind_get
    test edx, edx
    jz ds_next
    mov ecx, edx
    call cancel_query
    mov ecx, ebp
    call bind_get
    mov edx, eax
    test edx, edx
    js ds_zap
    cmp edx, [ebp + 0x190]
    jge ds_zap
    cmp edx, [ebp + 0x1ac]
    jg ds_zap
    mov eax, [ebp + 0x18c]
    test eax, eax
    jz ds_zap
    mov ecx, edx
    add ecx, ecx
    cmp dword ptr [eax + ecx * 8], 0
    jz ds_zap
    mov ecx, ebp
    mov eax, [ecx]
    push edx
    call dword ptr [eax + 0x3bc]
ds_zap:
    and dword ptr [edi + O_FLAGS], 0xfffffff7
    and dword ptr [edi + O_FLAGS], 0xfffffffb
    mov ecx, ebp
    call bind_clear
ds_next:
    inc esi
    jmp ds_loop
ds_out:
    pop eax
    mov byte ptr [ebx + in_pump - vars], al
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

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

# No-match return of the playlist ranker. edi is the id, ebx is the playlist.
# Official ids get ranks 0 through 8. Rank 0 is training, which is a solo
# tab, so a union tab with that rank sorts first on its own page. A
# remembered tab still opens.
.globl hook_rank
hook_rank:
    push edi
    lea_va eax, s_all
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jz hr_first
    push edi
    lea_va eax, s_pvp
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jnz hr_leave
hr_first:
    mov dword ptr [ebx + 0x294], 0
hr_leave:
    pop edi
    pop esi
    mov eax, ebx
    pop ebx
    mov esp, ebp
    pop ebp
    ret 0x10

# ebx = vars. eax = 1 unless the stamped delta is in [0, 30). Preserves
# ebx, esi, edi, ebp.
full_due:
    call globals
    test eax, eax
    jz fdue_yes
    cmp byte ptr [ebx + full_ok - vars], 0
    je fdue_yes
    movss xmm0, dword ptr [eax + 0xc]
    ucomiss xmm0, dword ptr [ebx + full_time - vars]
    jb fdue_yes
    movss xmm1, xmm0
    subss xmm1, dword ptr [ebx + full_time - vars]
    ucomiss xmm1, dword ptr [ebx + full_gap - vars]
    jb fdue_no
fdue_yes:
    mov eax, 1
    jmp fdue_out
fdue_no:
    xor eax, eax
fdue_out:
    ret

# ebx = vars. Mark this page's visible rows and take them off the screen.
# Widgets stay, so the ping has a callback object. Does not touch the other
# page. Preserves ebx.
blank_page:
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 12
    mov eax, [ebx + mm - vars]
    mov [ebp - 4], eax
    mov eax, [ebx + list - vars]
    mov [ebp - 8], eax
    mov dword ptr [ebp - 12], 0
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz bp_restore
    mov edx, [eax + 0x194]
    mov [ebp - 12], edx
    mov ecx, [ebx + held1 - vars]
    test ecx, ecx
    jz bp_held2
    cmp eax, [ecx + 0x3e8]
    je bp_adopt
bp_held2:
    mov ecx, [ebx + held2 - vars]
    test ecx, ecx
    jz bp_rows
    cmp eax, [ecx + 0x3e8]
    jne bp_rows
bp_adopt:
    call adopt_page
bp_rows:
    xor esi, esi
bp_loop:
    cmp esi, [ebx + count - vars]
    jge bp_hide
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + pass_list - vars]
    jne bp_bound
    call should_show
    test eax, eax
    jnz bp_mark
    # A master reply still in flight shows untagged rows. should_show
    # rejects those, and they are part of this pass when they sit here.
    cmp byte ptr [ebx + in_list - vars], 0
    je bp_clear
    test dword ptr [edi + O_FLAGS], F_PL
    jnz bp_clear
    jmp bp_bound
bp_bound:
    mov ecx, [ebp - 12]
    call bind_get
    test edx, edx
    jz bp_clear
bp_mark:
    or dword ptr [edi + O_FLAGS], F_AWAIT
    jmp bp_next
bp_clear:
    and dword ptr [edi + O_FLAGS], 0xffffff7f
bp_next:
    inc esi
    jmp bp_loop
bp_hide:
    mov ecx, [ebp - 12]
    test ecx, ecx
    jz bp_time
    mov dword ptr [ecx + 0x1c0], 0
    call hide_outside
bp_time:
    lea edx, [ebx + pass_t0 - vars]
    call stamp_now
bp_restore:
    mov eax, [ebp - 4]
    mov [ebx + mm - vars], eax
    mov eax, [ebp - 8]
    mov [ebx + list - vars], eax
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    ret

# ecx = page, ebx = vars. Blank this page and arm one ping per tick.
# Does not ask Steam. Does not call prepare, invalidate, or the list-clear
# continuations. A click inside a callback waits for the row tick to hide.
# Preserves ebx, esi, edi, ebp.
soft_ping:
    push esi
    push edi
    push ebp
    call adopt_page
    call stop_ping
    mov eax, [ebx + list - vars]
    mov [ebx + pass_list - vars], eax
    mov byte ptr [ebx + ping_gate - vars], 1
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne sping_defer
    call blank_page
    mov dword ptr [ebx + ping_at - vars], 0
    jmp sping_out
sping_defer:
    mov dword ptr [ebx + ping_at - vars], -1
sping_out:
    pop ebp
    pop edi
    pop esi
    ret

# --- master-request gates -------------------------------------------------
# Full master updates wait 30 seconds. full_ok is 0 until hook_req stamps
# curtime, so a stored 0.0 does not skip the first request.
.globl hook_refresh
hook_refresh:
    call base
    cmp byte ptr [esi + 0x2d5], 0
    je hr_go
    cmp byte ptr [eax + state - vars], 1
    je hr_inflight
    push ebx
    mov ebx, eax
    cmp dword ptr [ebx + count - vars], 0
    jle hr_full
    call full_due
    test eax, eax
    jnz hr_full
    mov ecx, esi
    call soft_ping
    pop ebx
    jmp hr_abort
hr_full:
    pop ebx
    mov ecx, esi
    call prepare
hr_go:
    mov ecx, [esi + 0x3e8]
    jmp R_CLEAR
hr_inflight:
    # The open page is the one this request is filling. Blank it now.
    # The walk waits until the reply leaves state 1.
    mov ecx, [esi + 0x3e8]
    cmp ecx, [eax + refreshing - vars]
    jne hr_other
    push ebx
    mov ebx, eax
    mov ecx, esi
    call soft_ping
    pop ebx
    jmp hr_abort
hr_other:
    push ebx
    mov ecx, esi
    call ensure_page
    pop ebx
hr_abort:
    pop esi
    mov esp, ebp
    pop ebp
    ret

.globl hook_filter
hook_filter:
    cmp byte ptr [edi + 0x2d5], 0
    je hf_go
    call base
    cmp byte ptr [eax + state - vars], 0
    jne hf_local
    push ebx
    mov ebx, eax
    cmp dword ptr [ebx + count - vars], 0
    jle hf_full
    call full_due
    test eax, eax
    jnz hf_full
    mov ecx, edi
    call soft_ping
    pop ebx
    jmp hf_done
hf_full:
    pop ebx
    mov ecx, edi
    call prepare
hf_go:
    mov ecx, [edi + 0x3e8]
    jmp F_CLEAR
# Player minimum crosses zero on the way to 1 and back to 0. That sets the
# heavy flag, and argument 0 only stores the new keys. The row walk never
# runs, so minimum 1 changes nothing and a reset keeps the old hides.
# Argument 1 is the walk the soft path already uses for a higher minimum.
# Playlist changes stay at argument 0: that walk hides rows whose gamemode
# tag is still empty.
hf_local:
    mov ecx, edi
    call ensure_page
    test eax, eax
    jnz hf_done
    mov ecx, edi
    call adopt_page
    push 1
    mov ecx, edi
    call REFILTER
    mov ecx, edi
    call FILTERBUILD
    push ebx
    call base
    mov ebx, eax
    call spawn_missing
    pop ebx
    mov ecx, [edi + 0x3e8]
    call rebuild_visible
hf_done:
    jmp F_EPI

.globl hook_playlist
hook_playlist:
    cmp byte ptr [edi + 0x2d5], 0
    je hp_go
    call base
    cmp byte ptr [eax + state - vars], 0
    jne hp_local
    push ebx
    mov ebx, eax
    cmp dword ptr [ebx + count - vars], 0
    jle hp_full
    call full_due
    test eax, eax
    jnz hp_full
    mov ecx, edi
    call soft_ping
    pop ebx
    jmp hp_done
hp_full:
    pop ebx
    mov ecx, edi
    call prepare
hp_go:
    mov ecx, [edi + 0x3e8]
    jmp P_CLEAR
hp_local:
    mov ecx, edi
    call ensure_page
    test eax, eax
    jnz hp_done
    mov ecx, edi
    call adopt_page
    push 0
    mov ecx, edi
    call REFILTER
    mov ecx, edi
    call FILTERBUILD
    push ebx
    call base
    mov ebx, eax
    call spawn_missing
    pop ebx
    mov ecx, [edi + 0x3e8]
    call rebuild_visible
hp_done:
    jmp P_CONT

.globl hook_click
hook_click:
    push ebx
    push esi
    push edi
    push ebp
    mov edi, ecx
    call base
    cmp byte ptr [eax + state - vars], 0
    jne hc_local
    mov ecx, edi
    call REFRESH
    jmp hc_out
hc_local:
    mov ecx, edi
    call ensure_page
    test eax, eax
    jnz hc_out
    mov ecx, edi
    call adopt_page
    push 0
    mov ecx, edi
    call REFILTER
    mov ecx, edi
    call FILTERBUILD
    push ebx
    call base
    mov ebx, eax
    call spawn_missing
    pop ebx
    mov ecx, [edi + 0x3e8]
    call rebuild_visible
hc_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Same stack as RequestInternetServerList's caller: ret 8, ecx = list.
.globl hook_req
hook_req:
    call menu_cancel
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    mov esi, ecx
    lea_va eax, s_tr_req
    call trace
    call base
    inc byte ptr [eax + in_req - vars]
    push dword ptr [ebp + 12]
    push dword ptr [ebp + 8]
    mov ecx, esi
    call REQUEST
    call base
    dec byte ptr [eax + in_req - vars]
    mov ebx, eax
    # esi is the list. globals leaves it. A null globals keeps the old stamp.
    call globals
    test eax, eax
    jz hrq_keep
    mov eax, [eax + 0xc]
    mov [ebx + full_time - vars], eax
    mov byte ptr [ebx + full_ok - vars], 1
hrq_keep:
    # No server arrived. Put the saved list on this page now. A later real
    # reply removes those stand-ins. A refused reply leaves them.
    cmp dword ptr [ebx + responded - vars], 0
    jg hrq_done
    cmp dword ptr [ebx + count - vars], 0
    jle hrq_empty
    mov ecx, [ebx + refreshing - vars]
    test ecx, ecx
    jz hrq_paint
    cmp dword ptr [ecx + 0x1d8], 0
    jne hrq_paint
    mov byte ptr [ebx + state - vars], 2
    call log_saved
    # The saved rows are already the cache. Do not rewrite it from every
    # row tick that follows this empty reply.
    mov byte ptr [ebx + did_save - vars], 1
hrq_paint:
    # A refresh the user already started owns the page.
    cmp byte ptr [ebx + ping_gate - vars], 0
    jne hrq_done
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne hrq_defer
    call restore_paint
    test eax, eax
    jz hrq_defer
    mov byte ptr [ebx + need_paint - vars], 0
    jmp hrq_done
hrq_defer:
    mov byte ptr [ebx + need_paint - vars], 1
    jmp hrq_done
hrq_empty:
    mov ecx, [ebx + refreshing - vars]
    test ecx, ecx
    jz hrq_nostate
    cmp dword ptr [ecx + 0x1d8], 0
    jne hrq_done
hrq_nostate:
    cmp byte ptr [ebx + state - vars], 1
    jne hrq_done
    mov byte ptr [ebx + state - vars], 0
hrq_done:
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 8

# Gamemode and soft-filter clicks already avoid the master. Re-apply playlist.
# The game's own walk already showed or hid rows. Rebuilding the index
# array is the list; calling show/hide here cleared it.
.globl hook_refilter
hook_refilter:
    push esi
    mov esi, ecx
    mov ecx, esi
    call ensure_page
    test eax, eax
    jnz hrf_out
    mov ecx, esi
    call adopt_page
    push dword ptr [esp + 8]
    mov ecx, esi
    call REFILTER
    push ebx
    call base
    mov ebx, eax
    call spawn_missing
    pop ebx
    mov ecx, [esi + 0x3e8]
    call rebuild_visible
hrf_out:
    pop esi
    ret 4

# The menu shows a page. The caller has already pushed one argument, and
# the virtual function removes only the copy pushed below. The page function
# then pops edi, esi, and ebx off the current stack, so the original
# argument has to be dropped or those registers come back wrong.
.globl hook_show
hook_show:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    call hs_pic
hs_pic:
    pop eax
    add eax, 0x10220541 - hs_pic
    mov eax, [eax]
    cmp eax, [ebx]
    jne hs_call
    mov ecx, ebx
    call ensure_page
hs_call:
    mov eax, [ebx]
    mov ecx, ebx
    push dword ptr [esp + 16]
    call dword ptr [eax + 0x460]
    pop ebp
    pop edi
    pop esi
    pop ebx
    add esp, 4
    jmp 0x1020c33e

# ecx = gameserveritem, edi = 32-byte destination. Copies the g: token, or
# writes a NUL when the item has none. Preserves ebx, ecx, esi, edi, ebp.
grab_mode:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    mov byte ptr [edi], 0
    test ecx, ecx
    jz gm_out
    cmp byte ptr [ecx + 0xec], 0
    jz gm_out
    lea esi, [ecx + 0xec]
    lea edx, [esi + 128]
gm_tok:
    mov eax, esi
    inc eax
    cmp eax, edx
    jae gm_out
    cmp byte ptr [esi], 0
    jz gm_out
    cmp byte ptr [esi], 0x67
    jne gm_skip
    cmp byte ptr [esi + 1], 0x3a
    jne gm_skip
    add esi, 2
    cmp esi, edx
    jae gm_out
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 31
    jbe gm_lim
    mov ecx, 31
gm_lim:
    call tok_copy
    jmp gm_out
gm_skip:
    cmp esi, edx
    jae gm_out
    mov al, [esi]
    test al, al
    jz gm_out
    inc esi
    cmp al, 0x2c
    jne gm_skip
    jmp gm_tok
gm_out:
    pop ecx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# esi = source, edi = destination, ecx = max characters. Stops at a comma or
# a NUL and writes the NUL. esi is left on that comma or NUL. Preserves ebx.
tok_copy:
    push ebx
    test ecx, ecx
    jz tc_z
tc_loop:
    mov al, [esi]
    cmp al, 0x2c
    je tc_z
    test al, al
    jz tc_z
    mov [edi], al
    inc esi
    inc edi
    dec ecx
    jnz tc_loop
tc_z:
    mov byte ptr [edi], 0
    pop ebx
    ret

# ecx = gameserveritem, edi = row. Copies p: into the playlist and g: into
# the mode. A tag matches only at the start of a comma-separated token, so
# cp:123 is not a playlist. Tags with no p: leave a saved playlist in place.
# Preserves ebx, edi, and ebp.
parse_tags:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 8
    mov [ebp - 4], ecx
    mov dword ptr [ebp - 8], 0
    test ecx, ecx
    jz pt_out
    cmp byte ptr [ecx + 0xec], 0
    jz pt_out
    lea esi, [ecx + 0xec]
    lea edx, [esi + 128]
pt_tok:
    mov eax, esi
    inc eax
    cmp eax, edx
    jae pt_done
    cmp byte ptr [esi], 0
    jz pt_done
    cmp byte ptr [esi], 0x70
    jne pt_try_g
    cmp byte ptr [esi + 1], 0x3a
    jne pt_skip
    add esi, 2
    cmp esi, edx
    jae pt_done
    mov edi, [ebp + 4]
    lea edi, [edi + O_PL]
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 63
    jbe pt_plim
    mov ecx, 63
pt_plim:
    call tok_copy
    mov edi, [ebp + 4]
    cmp byte ptr [edi + O_PL], 0
    jz pt_between
    or dword ptr [edi + O_FLAGS], F_PL
    jmp pt_between
pt_try_g:
    cmp byte ptr [esi], 0x67
    jne pt_skip
    cmp byte ptr [esi + 1], 0x3a
    jne pt_skip
    add esi, 2
    cmp esi, edx
    jae pt_done
    mov edi, [ebp + 4]
    lea edi, [edi + O_MODE]
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 31
    jbe pt_mlim
    mov ecx, 31
pt_mlim:
    call tok_copy
    mov byte ptr [ebp - 8], 1
    jmp pt_between
pt_skip:
    cmp esi, edx
    jae pt_done
    mov al, [esi]
    test al, al
    jz pt_done
    inc esi
    cmp al, 0x2c
    jne pt_skip
    jmp pt_tok
pt_between:
    cmp byte ptr [esi], 0
    jz pt_done
    cmp byte ptr [esi], 0x2c
    je pt_comma
pt_find:
    cmp esi, edx
    jae pt_done
    mov al, [esi]
    test al, al
    jz pt_done
    inc esi
    cmp al, 0x2c
    jne pt_find
pt_comma:
    cmp esi, edx
    jae pt_done
    inc esi
    jmp pt_tok
pt_done:
    cmp byte ptr [ebp - 8], 0
    jne pt_out
    mov edi, [ebp + 4]
    mov byte ptr [edi + O_MODE], 0
pt_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edx = fake gameserveritem, edi = row. Writes g:mode,p:playlist into the
# tag field so a restored row paints its mode. pure:0 is appended when the
# saved mod bit is set, so the other page's copy paints mods enabled.
# Preserves ebx, edx, edi, ebp.
write_tags:
    push ebx
    push esi
    push eax
    lea eax, [edx + 0xec]
    mov byte ptr [eax], 0
    cmp byte ptr [edi + O_MODE], 0
    jz wt_pl
    mov byte ptr [eax], 0x67
    mov byte ptr [eax + 1], 0x3a
    add eax, 2
    lea esi, [edi + O_MODE]
    mov ecx, 31
wt_m:
    mov bl, [esi]
    test bl, bl
    jz wt_sep
    mov [eax], bl
    inc esi
    inc eax
    dec ecx
    jnz wt_m
wt_sep:
    cmp byte ptr [edi + O_PL], 0
    jz wt_z
    mov byte ptr [eax], 0x2c
    inc eax
wt_pl:
    cmp byte ptr [edi + O_PL], 0
    jz wt_z
    mov byte ptr [eax], 0x70
    mov byte ptr [eax + 1], 0x3a
    add eax, 2
    lea esi, [edi + O_PL]
    mov ecx, 63
wt_p:
    mov bl, [esi]
    test bl, bl
    jz wt_z
    mov [eax], bl
    inc esi
    inc eax
    dec ecx
    jnz wt_p
wt_z:
    cmp byte ptr [edi + O_MOD], 0
    jz wt_end
    lea ecx, [edx + 0xec]
    cmp eax, ecx
    je wt_pure
    mov byte ptr [eax], 0x2c
    inc eax
wt_pure:
    lea_va esi, s_pure0
wt_pc:
    mov bl, [esi]
    test bl, bl
    jz wt_end
    mov [eax], bl
    inc esi
    inc eax
    jmp wt_pc
wt_end:
    mov byte ptr [eax], 0
    pop eax
    pop esi
    pop ebx
    ret

# edi = row. eax = child panel, or 0. Preserves ebx, esi, edi, ebp.
# The child is the one on the current list. Index 0 is a real child.
row_child:
    push esi
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz rc_no
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz rc_no
    test eax, eax
    js rc_no
    mov esi, [ebx + list - vars]
    mov esi, [esi + 0x194]
    cmp eax, [esi + 0x190]
    jge rc_no
    cmp eax, [esi + 0x1ac]
    jg rc_no
    mov ecx, [esi + 0x18c]
    test ecx, ecx
    jz rc_no
    mov edx, eax
    add edx, edx
    mov eax, [ecx + edx * 8]
    test eax, eax
    jz rc_dead
    push eax
    lea_va ecx, 0x1058b4c0
    pop eax
    cmp [eax], ecx
    je rc_out
rc_dead:
    # The index is in range but the child is gone. Drop the binding so a
    # later spawn can build a new one. The other page is not touched.
    mov ecx, esi
    call bind_clear
rc_no:
    xor eax, eax
rc_out:
    pop esi
    ret

# eax = child index. edi = row or 0. The panel is the current list's.
# Both pages reuse the same indexes, so the other page's slot does not match.
# Preserves eax, ebx, esi, ebp, ecx.
find_by_handle:
    push esi
    push ecx
    mov esi, eax
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz fh_no
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz fh_no
    xor edx, edx
fh_loop:
    cmp edx, [ebx + count - vars]
    jge fh_no
    imul edi, edx, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp ecx, [edi + O_PANEL]
    jne fh_slot2
    cmp dword ptr [edi + O_HANDLE], esi
    je fh_yes
fh_slot2:
    cmp ecx, [edi + O_PANEL2]
    jne fh_next
    cmp dword ptr [edi + O_HANDLE2], esi
    je fh_yes
fh_next:
    inc edx
    jmp fh_loop
fh_no:
    xor edi, edi
fh_yes:
    pop ecx
    pop esi
    ret

# eax = child index, ecx = panel. edi = row or 0.
# The panel is the list being sorted, which is not always vars.list.
# Preserves eax, ebx, esi, ebp, ecx, edx.
find_on_panel:
    push esi
    push ecx
    push edx
    mov esi, eax
    test ecx, ecx
    jz fop_no
    xor edx, edx
fop_loop:
    cmp edx, [ebx + count - vars]
    jge fop_no
    imul edi, edx, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp ecx, [edi + O_PANEL]
    jne fop_2
    cmp dword ptr [edi + O_HANDLE], esi
    je fop_yes
fop_2:
    cmp ecx, [edi + O_PANEL2]
    jne fop_next
    cmp dword ptr [edi + O_HANDLE2], esi
    je fop_yes
fop_next:
    inc edx
    jmp fop_loop
fop_no:
    xor edi, edi
fop_yes:
    pop edx
    pop ecx
    pop esi
    ret

# ebx = vars. eax = the player-fail bit for the open page, or 0.
# Preserves ebx, esi, edi, ebp, ecx.
pf_bit:
    push ecx
    mov ecx, [ebx + mm - vars]
    test ecx, ecx
    jz pfb_none
    mov eax, [ecx + 0x404]
    cmp eax, 1
    je pfb_1
    cmp eax, 2
    je pfb_2
pfb_none:
    xor eax, eax
    jmp pfb_out
pfb_1:
    mov eax, F_PF1
    jmp pfb_out
pfb_2:
    mov eax, F_PF2
pfb_out:
    pop ecx
    ret

# edi = row, ebx = vars. eax = 1 when this page's player range rejects the
# row. Humans are players minus bots, floored at 0, matching the game's
# own check. No key object means the range is not applied. The names are
# copies here: the game's string addresses move when the DLL is rebased.
# Preserves ebx, esi, edi, ebp.
player_fail:
    push ebx
    push esi
    push edi
    push ebp
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz plf_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz plf_ok
    push 0
    lea_va eax, s_minp
    push eax
    call KV_INT
    mov edx, eax
    mov eax, [edi + O_PLAYERS]
    sub eax, [edi + O_BOTS]
    jns plf_min
    xor eax, eax
plf_min:
    cmp eax, edx
    jl plf_bad
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz plf_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz plf_ok
    push 0x31
    lea_va eax, s_maxp
    push eax
    call KV_INT
    mov edx, eax
    mov eax, [edi + O_PLAYERS]
    sub eax, [edi + O_BOTS]
    jns plf_max
    xor eax, eax
plf_max:
    cmp eax, edx
    jg plf_bad
plf_ok:
    xor eax, eax
    jmp plf_out
plf_bad:
    mov eax, 1
plf_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, ebx = vars. eax = 1 when the open page's mode list rejects the
# row. An empty mode is not a rejection. No modes key is not a rejection.
# A named playlist hides a mode that is missing or set to 0. Custom shows
# a mode that is missing. Preserves ebx, esi, edi, ebp.
mode_fail:
    push ebx
    push esi
    push edi
    push ebp
    cmp byte ptr [edi + O_MODE], 0
    je mf_ok
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz mf_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz mf_ok
    mov esi, ecx
    push edi
    push 0
    lea_va eax, s_modes
    push eax
    call FINDKEY
    test eax, eax
    jz mf_popok
    push eax
    push 0
    lea_va eax, s_excl
    push eax
    mov ecx, esi
    call KV_INT
    test eax, eax
    setz al
    movzx edx, al
    mov eax, [esp + 4]
    add eax, O_MODE
    push edx
    push eax
    mov ecx, [esp + 8]
    call KV_INT
    test eax, eax
    jz mf_popbad
    add esp, 8
    jmp mf_ok
mf_popbad:
    add esp, 8
    mov eax, 1
    jmp mf_out
mf_popok:
    pop edi
mf_ok:
    xor eax, eax
mf_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, ebx = vars. eax = 1 when passworded servers are hidden and this
# row has a password. A missing key hides them, matching the game. Preserves
# ebx, esi, edi, ebp.
pass_fail:
    push ebx
    push esi
    push edi
    push ebp
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz pw_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz pw_ok
    push 0
    lea_va eax, s_pw
    push eax
    call KV_INT
    test eax, eax
    jnz pw_ok
    cmp byte ptr [edi + O_PASS], 0
    je pw_ok
    mov eax, 1
    jmp pw_out
pw_ok:
    xor eax, eax
pw_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, edx = entry. Copies official and mod_support from the keyvalues
# the row copy just wrote. A missing key stores 0. Preserves ebx, esi, edi,
# ebp, and edx.
capture_om:
    push ebx
    push esi
    push edi
    push ebp
    push edx
    test edx, edx
    jz com_out
    mov ecx, [edx + 0x1d0]
    test ecx, ecx
    jz com_out
    push 0
    lea_va eax, s_official
    push eax
    call KV_INT
    test eax, eax
    setnz al
    mov [edi + O_OFFICIAL], al
    mov edx, [esp]
    mov ecx, [edx + 0x1d0]
    test ecx, ecx
    jz com_out
    push 0
    lea_va eax, s_mod
    push eax
    call KV_INT
    test eax, eax
    setnz al
    mov [edi + O_MOD], al
com_out:
    pop edx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, ebx = vars. eax = 1 when the official or mod filter rejects the
# row. A missing key, or a value at or below -1, does not reject. Zero shows
# only the false servers. Any other value shows only the true ones. This does
# not set a player-fail bit. Preserves ebx, esi, edi, ebp.
om_fail:
    push ebx
    push esi
    push edi
    push ebp
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz om_ok
    mov ecx, [ecx + 0x1dc]
    test ecx, ecx
    jz om_ok
    mov esi, ecx
    push -1
    lea_va eax, s_official
    push eax
    call KV_INT
    cmp eax, -1
    jle om_mod
    test eax, eax
    setnz al
    cmp byte ptr [edi + O_OFFICIAL], al
    jne om_bad
om_mod:
    mov ecx, esi
    push -1
    lea_va eax, s_mod
    push eax
    call KV_INT
    cmp eax, -1
    jle om_ok
    test eax, eax
    setnz al
    cmp byte ptr [edi + O_MOD], al
    jne om_bad
om_ok:
    xor eax, eax
    jmp om_out
om_bad:
    mov eax, 1
om_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# edi = row, ebx = vars. in_list byte is 1 when any saved row has a playlist.
# eax = 1 to show. A row with no widget on this list stays off it.
# A passing player check does not clear the page bit. hide_outside clears a
# stale hide once the mode, password, official, mod, and player checks all
# pass. An official or mod reject does not set a player-fail bit.
# Preserves ebx, esi, edi, ebp.
should_show:
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz sh_no
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz sh_no
    mov ecx, [ebx + mm - vars]
    test ecx, ecx
    jz sh_players
    cmp byte ptr [ecx + 0x2d5], 0
    jz sh_players
    test dword ptr [edi + O_FLAGS], F_PL
    jz sh_unknown
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call match_show
    test eax, eax
    jz sh_no
    jmp sh_players
sh_unknown:
    cmp byte ptr [ebx + in_list - vars], 0
    jz sh_players
sh_no:
    xor eax, eax
    ret
sh_players:
    call mode_fail
    test eax, eax
    jnz sh_no
    call pass_fail
    test eax, eax
    jnz sh_no
    call om_fail
    test eax, eax
    jnz sh_no
    call player_fail
    test eax, eax
    jz sh_yes
    call pf_bit
    test eax, eax
    jz sh_no
    or dword ptr [edi + O_FLAGS], eax
    xor eax, eax
    ret
sh_yes:
    mov eax, 1
    ret

# eax = child index, ecx = panel. Drops that index from the visible vector.
# The server that just arrived is the last entry. Preserves ebx, esi, edi, ebp.
vec_drop:
    push ebx
    push esi
    push edi
    test ecx, ecx
    jz vd_out
    test eax, eax
    jle vd_out
    mov esi, ecx
    mov edx, [esi + 0x1b4]
    test edx, edx
    jz vd_out
    mov ecx, [esi + 0x1c0]
    test ecx, ecx
    jle vd_out
    cmp dword ptr [edx + ecx * 4 - 4], eax
    jne vd_scan
    dec dword ptr [esi + 0x1c0]
    jmp vd_out
vd_scan:
    xor edi, edi
vd_loop:
    cmp edi, ecx
    jge vd_out
    cmp dword ptr [edx + edi * 4], eax
    je vd_shift
    inc edi
    jmp vd_loop
vd_shift:
    lea ebx, [edi + 1]
vd_mv:
    cmp ebx, ecx
    jge vd_dec
    mov eax, [edx + ebx * 4]
    mov [edx + ebx * 4 - 4], eax
    inc ebx
    jmp vd_mv
vd_dec:
    dec dword ptr [esi + 0x1c0]
vd_out:
    pop edi
    pop esi
    pop ebx
    ret

# eax = child index, esi = visible vector. Preserves ebx, esi, edi, ebp.
vec_push:
    push edi
    push esi
    mov edi, eax
    mov edx, [esi + 0xc]
    mov ecx, [esi + 4]
    lea eax, [edx + 1]
    cmp eax, ecx
    jle vp_fit
    mov eax, edx
    sub eax, ecx
    inc eax
    push eax
    mov ecx, esi
    call GROW
vp_fit:
    mov eax, [esi]
    test eax, eax
    jz vp_out
    mov edx, [esi + 0xc]
    mov [eax + edx * 4], edi
    inc dword ptr [esi + 0xc]
    mov [esi + 0x10], eax
vp_out:
    pop esi
    pop edi
    ret

# eax = entry. edi = the saved row that owns it, or 0. ebx = vars.
# Preserves eax, ebx, ecx, edx, esi, ebp.
find_by_entry:
    push esi
    push edx
    test eax, eax
    jz fbe_no
    xor edx, edx
fbe_loop:
    cmp edx, [ebx + count - vars]
    jge fbe_no
    imul edi, edx, ESIZE
    lea edi, [ebx + edi + tab - vars]
    cmp eax, [edi + O_ENTRY]
    je fbe_yes
    cmp eax, [edi + O_ENTRY2]
    je fbe_yes
    inc edx
    jmp fbe_loop
fbe_no:
    xor edi, edi
fbe_yes:
    pop edx
    pop esi
    ret

# eax = child index, ecx = panel. eax = the server-row entry, or 0.
# GetChild plus the same dynamic cast the game sort uses. A row whose
# cast misses is still accepted when the slot itself is a server entry.
# Preserves ebx, esi, edi, ebp.
resolve_entry:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 16
    mov [ebp - 4], eax
    mov [ebp - 8], ecx
    lea_va eax, 0x106aa2a8
    mov [ebp - 12], eax
    lea_va eax, 0x106a3be4
    mov [ebp - 16], eax
    mov ecx, [ebp - 8]
    test ecx, ecx
    jz re_no
    mov eax, [ecx]
    test eax, eax
    jz re_no
    push 0
    push dword ptr [ebp - 12]
    push dword ptr [ebp - 16]
    push 0
    push dword ptr [ebp - 4]
    mov ecx, [ebp - 8]
    call dword ptr [eax + 0x3b8]
    mov [ebp - 4], eax
    push eax
    call DYNCAST
    add esp, 0x14
    test eax, eax
    jnz re_out
    mov eax, [ebp - 4]
    test eax, eax
    jz re_no
    lea_va edx, 0x1058b4c0
    cmp [eax], edx
    je re_out
re_no:
    xor eax, eax
re_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# eax = saved row or 0, edi = sort record. The child index is already at [edi].
# Name, mode, and map point into that row. The column comparators read those
# pointers, plus ping and players. A row with no saved record gets ping 999,
# no players, and the empty string, on every column.
# Preserves ebx, esi, edi, ebp.
fill_keys:
    push esi
    test eax, eax
    jz fk_miss
    lea esi, [eax + O_NAME]
    mov [edi + 4], esi
    mov esi, [eax + O_PING]
    mov [edi + 8], esi
    mov esi, [eax + O_PLAYERS]
    mov [edi + 0xc], esi
    lea esi, [eax + O_MODE]
    mov [edi + 0x10], esi
    lea esi, [eax + O_MAP]
    mov [edi + 0x14], esi
    jmp fk_out
fk_miss:
    lea_va eax, s_empty
    mov [edi + 4], eax
    mov dword ptr [edi + 8], 999
    mov dword ptr [edi + 0xc], 0
    mov [edi + 0x10], eax
    mov [edi + 0x14], eax
fk_out:
    pop esi
    ret

# ecx = panel, ebx = vars. Layout when this panel has not been laid out yet,
# or when curtime has moved by at least lay_gap. No gpGlobals lays out every
# time. Preserves ebx, esi, edi, ebp.
layout_if_due:
    push esi
    push edi
    push ebp
    push ecx
    call globals
    test eax, eax
    jz li_now
    movss xmm0, dword ptr [eax + 0xc]
    cmp dword ptr [ebx + lay_time - vars], 0
    je li_mark
    movss xmm1, xmm0
    subss xmm1, dword ptr [ebx + lay_time - vars]
    ucomiss xmm1, dword ptr [ebx + lay_gap - vars]
    jb li_out
li_mark:
    movss dword ptr [ebx + lay_time - vars], xmm0
li_now:
    pop ecx
    call layout_now
    jmp li_ret
li_out:
    add esp, 4
li_ret:
    pop ebp
    pop edi
    pop esi
    ret

# ecx = panel. PerformLayout reads the scrollbar with no null check, so a
# missing scrollbar only marks the panel dirty. Otherwise layout runs now,
# with +0x1e9 set, so rows that were hidden get bounds. Preserves
# ebx, esi, edi, ebp.
layout_now:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    test ebx, ebx
    jz ln_out
    mov byte ptr [ebx + 0x1e9], 1
    cmp dword ptr [ebx + 0x1c8], 0
    jz ln_defer
    push 0
    push 1
    mov eax, [ebx]
    mov ecx, ebx
    call dword ptr [eax + 0x108]
    jmp ln_out
ln_defer:
    push 0
    push 0
    mov eax, [ebx]
    mov ecx, ebx
    call dword ptr [eax + 0x108]
    mov ecx, ebx
    mov eax, [ebx]
    call dword ptr [eax + 0x10]
ln_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = server list. edx = 0 shows by playlist. edx = 1 also hides a row
# whose game-filter byte is 0, so a gamemode click is not undone.
# Walks the game's item records and show/hides the live child index.
# A null child is left alone: SHOWHIDE would load it and close the game.
# No request handle, or no rows, falls back to the saved table so a failed
# master reply still shows the cache. Preserves ebx, esi, edi, ebp.
live_show:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 32
    mov [ebp - 4], ecx
    mov [ebp - 8], edx
    call base
    mov ebx, eax
    mov esi, [ebp - 4]
    test esi, esi
    jz ls_fb
    mov eax, [esi + 0x194]
    test eax, eax
    jz ls_fb
    mov [ebp - 20], eax
    cmp dword ptr [esi + 0x1d8], 0
    jz ls_fb
    cmp word ptr [esi + 0x1a8], 0
    jz ls_fb
    mov eax, [esi + 0x1a4]
    test eax, eax
    jz ls_fb
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ls_fb
    cmp dword ptr [eax + 0x1c], 0
    jz ls_fb
    mov eax, [ebp - 20]
    mov dword ptr [eax + 0x1c0], 0
    mov dword ptr [ebp - 12], 0
ls_loop:
    movzx eax, word ptr [esi + 0x1a8]
    cmp dword ptr [ebp - 12], eax
    jae ls_lay
    mov eax, [ebp - 12]
    cmp ax, word ptr [esi + 0x1b6]
    ja ls_next
    mov eax, [esi + 0x1a4]
    test eax, eax
    jz ls_next
    mov edx, [ebp - 12]
    lea ecx, [edx + edx * 2]
    lea edi, [eax + ecx * 8]
    movzx eax, word ptr [edi]
    cmp eax, [ebp - 12]
    je ls_next
    mov [ebp - 16], edi
    mov eax, [edi + 0xc]
    test eax, eax
    jle ls_next
    cmp dword ptr [ebp - 8], 0
    je ls_details
    cmp byte ptr [edi + 0x15], 0
    jne ls_details
    mov edx, 1
    jmp ls_vis
ls_details:
    push ebx
    push esi
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ls_steam_miss
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ls_steam_miss
    mov eax, [ecx]
    mov edx, [ebp - 16]
    push dword ptr [edx + 0x10]
    push dword ptr [esi + 0x1d8]
    call dword ptr [eax + 0x1c]
    pop esi
    pop ebx
    test eax, eax
    jz ls_hide
    mov ecx, eax
    call item_show
    test eax, eax
    jz ls_hide
    xor edx, edx
    jmp ls_vis
ls_steam_miss:
    pop esi
    pop ebx
ls_hide:
    mov edx, 1
ls_vis:
    mov edi, [ebp - 16]
    mov eax, [edi + 0xc]
    mov ecx, [ebp - 20]
    cmp eax, [ecx + 0x190]
    jge ls_next
    cmp eax, [ecx + 0x1ac]
    jg ls_next
    mov ecx, [ecx + 0x18c]
    test ecx, ecx
    jz ls_next
    mov edi, eax
    add edi, edi
    cmp dword ptr [ecx + edi * 8], 0
    jz ls_next
    cmp dword ptr [ecx + edi * 8 + 8], eax
    jne ls_child
    cmp dword ptr [ecx + edi * 8 + 0xc], eax
    jne ls_next
ls_child:
    mov edi, [ebp - 20]
    push edx
    push eax
    push edx
    push eax
    mov ecx, edi
    call SHOWHIDE
    pop eax
    pop edx
    test edx, edx
    jnz ls_next
    push esi
    mov esi, [ebp - 20]
    add esi, 0x1b4
    call vec_push
    pop esi
ls_next:
    inc dword ptr [ebp - 12]
    mov esi, [ebp - 4]
    jmp ls_loop
ls_lay:
    mov ecx, [ebp - 20]
    call layout_now
    jmp ls_out
ls_fb:
    call apply_all
    mov ecx, [ebp - 4]
    call rebuild_visible
ls_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = server list. Saved-table fallback when the game has no item records.
# The visible vector stores child indexes. While a master reply is still
# arriving this does not sort. An empty saved result clears the vector.
# Preserves ebx, esi, edi, ebp.
rebuild_visible:
    xor eax, eax
    jmp rv_start
# Same rebuild, but a saved result with nothing to show leaves the vector
# already built while servers were arriving.
rebuild_keep:
    mov eax, 1
rv_start:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 48
    mov [ebp - 24], eax
    mov dword ptr [ebp - 8], 0
    mov dword ptr [ebp - 28], 0
    mov dword ptr [ebp - 32], 0
    mov byte ptr [ebp - 36], 0
    mov byte ptr [ebp - 44], 0
    mov [ebp - 4], ecx
    call base
    mov ebx, eax
    mov ecx, [ebp - 4]
    test ecx, ecx
    jz rv_out
    call page_for_list
    test eax, eax
    jz rv_panel
    mov ecx, eax
    call adopt_page
rv_panel:
    mov ecx, [ebp - 4]
    mov eax, [ecx + 0x194]
    test eax, eax
    jz rv_out
    mov [ebp - 28], eax
    lea esi, [eax + 0x1b4]
    mov [ebp - 8], esi
    xor eax, eax
    xor ecx, ecx
rv_any:
    cmp ecx, [ebx + count - vars]
    jge rv_any_done
    imul edx, ecx, ESIZE
    test dword ptr [ebx + edx + tab - vars + O_FLAGS], F_PL
    jz rv_any_next
    mov eax, 1
    jmp rv_any_done
rv_any_next:
    inc ecx
    jmp rv_any
rv_any_done:
    # should_show reads in_list as "some row has a playlist". The master
    # reply flag is saved across that and restored before the column sort.
    mov cl, [ebx + in_list - vars]
    mov byte ptr [ebp - 12], cl
    mov byte ptr [ebx + in_list - vars], al
    xor ecx, ecx
    mov dword ptr [ebp - 16], 0
    mov dword ptr [ebp - 20], 0
rv_scan:
    cmp ecx, [ebx + count - vars]
    jge rv_scanned
    push ecx
    imul eax, ecx, ESIZE
    lea edi, [ebx + eax + tab - vars]
    mov ecx, [ebp - 28]
    call bind_get
    test edx, edx
    jz rv_scan_miss
    mov dword ptr [ebp - 32], 1
    call should_show
    test eax, eax
    jz rv_scan_next
    inc dword ptr [ebp - 20]
    call row_child
    test eax, eax
    jz rv_scan_next
    inc dword ptr [ebp - 16]
    jmp rv_scan_next
rv_scan_miss:
    cmp dword ptr [edi + O_PANEL], 0
    jne rv_scan_other
    cmp dword ptr [edi + O_PANEL2], 0
    je rv_scan_next
rv_scan_other:
    mov byte ptr [ebp - 36], 1
rv_scan_next:
    pop ecx
    inc ecx
    jmp rv_scan
rv_scanned:
    # This refresh owns the page. Do not leave the vector Steam just filled.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je rv_decide
    mov eax, [ebp - 4]
    cmp eax, [ebx + pass_list - vars]
    je rv_fill
rv_decide:
    # A Multiplayer page has its own list panel. Row handles saved for Coop
    # are indexes into that other panel. Build widgets on this panel instead
    # of copying those indexes. The list being refreshed keeps the rows Steam
    # is still delivering.
    cmp dword ptr [ebp - 32], 0
    jne rv_owned
    cmp byte ptr [ebp - 36], 0
    je rv_owned
    cmp byte ptr [ebp - 44], 0
    jne rv_foreign_leave
    cmp byte ptr [ebx + state - vars], 1
    jne rv_foreign_spawn
    mov eax, [ebp - 4]
    cmp eax, [ebx + refreshing - vars]
    jne rv_foreign_spawn
    # A reply that already has rows on screen keeps them. An empty list is
    # the reopen after the clear: build the saved servers the reply has
    # not reconfirmed. The other page's widgets are what made this look
    # like a foreign list.
    cmp dword ptr [ebx + responded - vars], 0
    jle rv_foreign_spawn
    mov eax, [ebp - 8]
    cmp dword ptr [eax + 0xc], 0
    jg rv_foreign_leave
rv_foreign_spawn:
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne rv_foreign_leave
    cmp dword ptr [ebx + count - vars], 0
    jle rv_foreign_leave
    mov byte ptr [ebp - 44], 1
    call clear_page_slots
    call spawn_missing
    mov dword ptr [ebp - 32], 0
    mov byte ptr [ebp - 36], 0
    mov dword ptr [ebp - 16], 0
    mov dword ptr [ebp - 20], 0
    xor ecx, ecx
    jmp rv_scan
rv_foreign_leave:
    # Steam is still delivering this page and no saved row is bound to it.
    # Leave that vector alone. The arrival pass tries again on the next one.
    mov byte ptr [ebx + arrival_kept - vars], 1
    mov al, [ebp - 12]
    mov byte ptr [ebx + in_list - vars], al
    jmp rv_pop
rv_owned:
    # During the reply, a row we want whose widget is not ready stays out of
    # this rebuild. Cutting a list that already has rows would drop one
    # until the reply ends. An empty list has nothing to drop, so the rows
    # that are ready go back on it.
    cmp byte ptr [ebx + state - vars], 1
    jne rv_bound
    mov eax, [ebp - 20]
    cmp eax, [ebp - 16]
    je rv_bound
    mov eax, [ebp - 8]
    cmp dword ptr [eax + 0xc], 0
    jg rv_foreign_leave
rv_bound:
    cmp dword ptr [ebp - 16], 0
    jg rv_fill
    # A tab with no saved rows is an empty list. Rows we wanted to show,
    # but whose child index no longer resolves, stay on the game's list.
    # The end of a reply also keeps that list when no saved row resolves,
    # because the arrival pass already dropped other playlists.
    cmp dword ptr [ebp - 20], 0
    jg rv_sort
    cmp dword ptr [ebp - 24], 0
    jne rv_sort
    mov esi, [ebp - 8]
    mov dword ptr [esi + 0xc], 0
    jmp rv_sort
rv_fill:
    mov esi, [ebp - 8]
    mov dword ptr [esi + 0xc], 0
    xor ecx, ecx
rv_add:
    cmp ecx, [ebx + count - vars]
    jge rv_sort
    push ecx
    imul eax, ecx, ESIZE
    lea edi, [ebx + eax + tab - vars]
    mov ecx, [ebp - 28]
    call bind_get
    test edx, edx
    jz rv_next
    mov [ebp - 40], eax
    call should_show
    test eax, eax
    jz rv_next
    # Hide only rows this pass has not heard from, and only on its page.
    # The other page shares this rebuild and does not look at the bit.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je rv_child
    mov eax, [ebp - 4]
    cmp eax, [ebx + pass_list - vars]
    jne rv_child
    test dword ptr [edi + O_FLAGS], F_AWAIT
    jnz rv_next
rv_child:
    call row_child
    test eax, eax
    jz rv_next
    mov eax, [ebp - 40]
    mov esi, [ebp - 8]
    call vec_push
rv_next:
    pop ecx
    inc ecx
    jmp rv_add
rv_sort:
    mov al, [ebp - 12]
    mov byte ptr [ebx + in_list - vars], al
    test al, al
    jnz rv_out
    cmp byte ptr [ebx + no_sort - vars], 0
    jne rv_out
    # Item records reuse child indexes that now belong to the shared rows.
    # Order the indexes already in this page's visible list. The game sort
    # is not called: it clears that list and rebuilds it from the items.
rv_insert:
    mov ecx, [ebp - 4]
    call order_saved
rv_out:
    mov ecx, [ebp - 8]
    test ecx, ecx
    jz rv_pop
    sub ecx, 0x1b4
    push ecx
    call clear_pinned
    pop ecx
    push ecx
    call hide_outside
    pop ecx
    # settle_fill lays out on a timer. Every other rebuild lays out now.
    # The status line is written after that, from the vector just built.
    # The call at the start of RefreshComplete still sees the old rows.
    cmp byte ptr [ebx + no_lay - vars], 0
    jne rv_status
    call layout_now
rv_status:
    mov ecx, [ebp - 4]
    call POSTRULE
rv_pop:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = panel. Deselect a row that this rebuild is about to drop. The selected
# row is 56px tall and its layout file puts it at ypos 0. Left visible outside
# the index, it paints over the first servers of the new tab. SetSelected
# reloads that file and shows the row, so this has to run before hide_outside.
# The child pointer comes from this panel's own slots. Preserves ebx, esi, edi, ebp.
clear_pinned:
    push ebx
    push esi
    push edi
    push ebp
    mov esi, ecx
    test esi, esi
    jz pin_out
    mov eax, [esi + 0x18c]
    test eax, eax
    jz pin_out
    xor edi, edi
pin_loop:
    cmp edi, [esi + 0x190]
    jge pin_out
    cmp edi, [esi + 0x1ac]
    jg pin_out
    mov eax, [esi + 0x18c]
    mov ecx, edi
    add ecx, ecx
    mov ecx, [eax + ecx * 8]
    test ecx, ecx
    jz pin_next
    push ecx
    lea_va eax, 0x1058b4c0
    pop ecx
    cmp [ecx], eax
    jne pin_next
    cmp byte ptr [ecx + 0x1c8], 0
    je pin_next
    mov edx, [esi + 0x1b4]
    test edx, edx
    jz pin_drop
    xor eax, eax
    mov ebx, [esi + 0x1c0]
pin_scan:
    cmp eax, ebx
    jge pin_drop
    cmp edi, [edx + eax * 4]
    je pin_next
    inc eax
    jmp pin_scan
pin_drop:
    push 0
    call SETSEL
    push 0
    lea ecx, [esi + 0x1d0]
    call SETPH
pin_next:
    inc edi
    jmp pin_loop
pin_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = panel. A child in the visible vector is shown. Any other child is
# hidden, including child index 0. That index is a real row when it is the
# first one added. SHOWHIDE passes its flag straight to SetVisible, and 1 is visible.
# Passing 0 for a playlist row hides it; layout then skips hidden rows and
# the scroll area collapses, which is the list vanishing at the end of a
# refresh. A stale hide byte is cleared when the mode, password, and player
# checks all pass. A row that still fails one of those stays hidden.
# The game stores its decision in the item record: 0 means show.
# Preserves ebx, esi, edi, ebp.
hide_outside:
    push ebx
    push esi
    push edi
    push ebp
    test ecx, ecx
    jz ho_out
    mov esi, ecx
    mov eax, [esi + 0x18c]
    test eax, eax
    jz ho_out
    call base
    mov ebx, [eax + list - vars]
    test ebx, ebx
    jz ho_nolist
    cmp esi, [ebx + 0x194]
    je ho_indexed
ho_nolist:
    xor ebx, ebx
ho_indexed:
    xor edi, edi
ho_loop:
    cmp edi, [esi + 0x190]
    jge ho_out
    cmp edi, [esi + 0x1ac]
    jg ho_out
    mov eax, [esi + 0x18c]
    mov ecx, edi
    add ecx, ecx
    cmp dword ptr [eax + ecx * 8], 0
    jz ho_next
    mov edx, [esi + 0x1b4]
    test edx, edx
    jz ho_hide
    xor ecx, ecx
    mov eax, [esi + 0x1c0]
ho_scan:
    cmp ecx, eax
    jge ho_hide
    cmp edi, [edx + ecx * 4]
    je ho_member
    inc ecx
    jmp ho_scan
ho_member:
    mov eax, 1
    test ebx, ebx
    jz ho_do
    mov ecx, [ebx + 0x1a4]
    test ecx, ecx
    jz ho_do
    xor edx, edx
ho_rec:
    movzx eax, word ptr [ebx + 0x1a8]
    cmp edx, eax
    jae ho_show
    mov eax, [ebx + 0x1a4]
    mov ecx, edx
    lea ecx, [ecx + ecx * 2]
    lea eax, [eax + ecx * 8]
    movzx ecx, word ptr [eax]
    cmp ecx, edx
    je ho_rec_next
    cmp edi, [eax + 0xc]
    jne ho_rec_next
    cmp byte ptr [eax + 0x15], 0
    je ho_show
    # eax = item, edi = child index, ebx = list. find_by_handle needs the
    # child index in eax and vars in ebx, and it overwrites edi with the row.
    push eax
    push edi
    push ebx
    call base
    mov ebx, eax
    mov eax, [esp + 4]
    call find_by_handle
    test edi, edi
    jz ho_pf_hide
    call mode_fail
    test eax, eax
    jnz ho_pf_hide
    call pass_fail
    test eax, eax
    jnz ho_pf_hide
    call om_fail
    test eax, eax
    jnz ho_pf_hide
    call player_fail
    test eax, eax
    jnz ho_pf_hide
    call pf_bit
    test eax, eax
    jz ho_pf_clear
    test dword ptr [edi + O_FLAGS], eax
    jz ho_pf_clear
    not eax
    and dword ptr [edi + O_FLAGS], eax
ho_pf_clear:
    mov ecx, [esp + 8]
    mov byte ptr [ecx + 0x15], 0
    pop ebx
    pop edi
    pop eax
    jmp ho_show
ho_pf_hide:
    pop ebx
    pop edi
    pop eax
    jmp ho_hide
ho_rec_next:
    inc edx
    jmp ho_rec
ho_show:
    mov eax, 1
    jmp ho_do
ho_hide:
    xor eax, eax
ho_do:
    push ebx
    push edi
    mov ecx, esi
    push eax
    push edi
    call SHOWHIDE
    pop edi
    pop ebx
ho_next:
    inc edi
    jmp ho_loop
ho_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = list. ebx = vars. The game sort inserts every server, in the right
# order. Keep that order and drop rows the open playlist does not show.
# Preserves ebx, esi, edi, ebp.
keep_shown:
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 16
    mov eax, [ecx + 0x194]
    test eax, eax
    jz ks_out
    mov [ebp - 16], eax
    lea esi, [eax + 0x1b4]
    movzx eax, byte ptr [ebx + in_list - vars]
    mov [ebp - 12], eax
    xor eax, eax
    xor ecx, ecx
ks_any:
    cmp ecx, [ebx + count - vars]
    jge ks_flag
    imul edx, ecx, ESIZE
    test dword ptr [ebx + edx + tab - vars + O_FLAGS], F_PL
    jz ks_any_next
    mov eax, 1
    jmp ks_flag
ks_any_next:
    inc ecx
    jmp ks_any
ks_flag:
    mov byte ptr [ebx + in_list - vars], al
    mov dword ptr [ebp - 4], 0
    mov dword ptr [ebp - 8], 0
ks_loop:
    mov eax, [ebp - 8]
    cmp eax, [esi + 0xc]
    jge ks_done
    mov ecx, [esi]
    test ecx, ecx
    jz ks_done
    mov eax, [ecx + eax * 4]
    push eax
    call find_by_handle
    test edi, edi
    jz ks_drop
    call should_show
    test eax, eax
    jz ks_drop
    pop eax
    mov ecx, [esi]
    mov edx, [ebp - 4]
    mov [ecx + edx * 4], eax
    inc dword ptr [ebp - 4]
    inc dword ptr [ebp - 8]
    jmp ks_loop
ks_drop:
    pop eax
    inc dword ptr [ebp - 8]
    jmp ks_loop
ks_done:
    mov eax, [ebp - 4]
    mov [esi + 0xc], eax
    mov eax, [ebp - 12]
    mov byte ptr [ebx + in_list - vars], al
ks_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    ret

# ecx = list. eax = 1 when every visible child index belongs to an item
# record. An empty vector does not. Preserves ebx, esi, edi, ebp, ecx.
items_visible:
    push ebx
    push esi
    push edi
    push ebp
    mov esi, ecx
    mov eax, [esi + 0x194]
    test eax, eax
    jz iv_no
    mov ebx, [eax + 0x1b4]
    test ebx, ebx
    jz iv_no
    mov edi, [eax + 0x1c0]
    test edi, edi
    jz iv_no
    cmp word ptr [esi + 0x1a8], 0
    je iv_no
    cmp dword ptr [esi + 0x1a4], 0
    je iv_no
    xor ebp, ebp
iv_v:
    cmp ebp, edi
    jge iv_yes
    mov ecx, [ebx + ebp * 4]
    push ecx
    xor edx, edx
iv_i:
    movzx eax, word ptr [esi + 0x1a8]
    cmp edx, eax
    jge iv_miss
    mov eax, edx
    lea eax, [eax + eax * 2]
    shl eax, 3
    add eax, [esi + 0x1a4]
    mov ecx, [esp]
    cmp ecx, [eax + 0xc]
    je iv_hit
    inc edx
    jmp iv_i
iv_hit:
    pop ecx
    inc ebp
    jmp iv_v
iv_miss:
    pop ecx
iv_no:
    xor eax, eax
    jmp iv_out
iv_yes:
    mov eax, 1
iv_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = list. Orders the visible rows with the game's column comparators.
# The compared fields are the ones already stored on the saved row. This
# does not add or remove, and it does not clear the visible count. A master
# reply stays in arrival order unless the arrival pass set sort_force.
# The game sort is not called. Preserves ebx, esi, edi, ebp.
order_saved:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 24
    mov [ebp - 4], ecx
    call base
    mov ebx, eax
    cmp byte ptr [ebx + sort_force - vars], 0
    jne os_go
    cmp byte ptr [ebx + state - vars], 1
    je os_out
os_go:
    mov ecx, [ebp - 4]
    test ecx, ecx
    jz os_out
    mov eax, [ecx + 0x194]
    test eax, eax
    jz os_out
    mov [ebp - 8], eax
    mov ecx, [eax + 0x1c0]
    cmp ecx, 2
    jl os_out
    cmp ecx, MAXN
    jle os_n
    mov ecx, MAXN
os_n:
    mov [ebp - 12], ecx
    mov eax, [ebp - 8]
    mov eax, [eax + 0x1b4]
    test eax, eax
    jz os_out
    mov [ebp - 16], eax
    mov dword ptr [ebp - 20], 0
os_fill:
    mov eax, [ebp - 20]
    cmp eax, [ebp - 12]
    jge os_sort
    mov ecx, [ebp - 16]
    mov ecx, [ecx + eax * 4]
    mov [ebp - 24], ecx
    lea_va edi, sortbuf
    imul eax, eax, 24
    add edi, eax
    mov eax, [ebp - 24]
    mov [edi], eax
    mov ecx, [ebp - 8]
    push edi
    call find_on_panel
    mov eax, edi
    pop edi
    call fill_keys
    inc dword ptr [ebp - 20]
    jmp os_fill
os_sort:
    mov ecx, [ebp - 4]
    mov eax, [ecx + 0x31c]
    cmp eax, 4
    jbe os_col
    xor eax, eax
os_col:
    add eax, eax
    cmp byte ptr [ecx + 0x320], 0
    jz os_cmp
    inc eax
os_cmp:
    lea_va edx, 0x10650d20
    mov eax, [edx + eax * 4]
    test eax, eax
    jz os_out
    push eax
    push 24
    push dword ptr [ebp - 12]
    lea_va eax, sortbuf
    push eax
    call QSORT
    add esp, 16
    mov eax, [ebp - 8]
    mov ecx, [eax + 0x1c0]
    cmp ecx, [ebp - 12]
    jl os_out
    mov edi, [eax + 0x1b4]
    test edi, edi
    jz os_out
    xor ecx, ecx
os_write:
    cmp ecx, [ebp - 12]
    jge os_out
    lea_va edx, sortbuf
    imul eax, ecx, 24
    mov eax, [edx + eax]
    mov [edi + ecx * 4], eax
    inc ecx
    jmp os_write
os_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Column header. During the master reply, skip it: that walk froze the menu.
# The header has already stored the column and the direction. The rows
# already on screen are ordered with the game's column comparison.
# The game sort is not called: it would rebuild this list from item records.
# Preserves ebx, esi, edi, ebp.
.globl hook_sort
hook_sort:
    push ebx
    push esi
    push edi
    push ebp
    mov esi, ecx
    call base
    mov ebx, eax
    cmp byte ptr [ebx + state - vars], 1
    je so_idle
so_saved:
    mov ecx, esi
    call page_for_list
    mov edi, eax
    test edi, edi
    jz so_nosave
    mov ecx, edi
    call adopt_page
so_nosave:
    mov eax, [esi + 0x194]
    test eax, eax
    jz so_idle
    cmp dword ptr [eax + 0x1c0], 1
    jg so_order
    test edi, edi
    jz so_idle
    mov ecx, esi
    call rebuild_visible
    jmp so_idle
so_order:
    mov ecx, esi
    call order_saved
    mov ecx, [esi + 0x194]
    call clear_pinned
    mov ecx, [esi + 0x194]
    call hide_outside
    mov ecx, [esi + 0x194]
    call layout_now
    mov ecx, esi
    call POSTRULE
so_idle:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ecx = gameserveritem. eax = 1 when this item belongs on the selected
# playlist. ebx = vars. A missing p: tag stays visible until some saved row
# has a playlist. Preserves ebx, esi, edi, ebp.
item_show:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 112
    test ecx, ecx
    jz is_yes
    lea edi, [ebp - 96]
    call grab_mode
    cmp byte ptr [ecx + 0xec], 0
    jz is_missing
    lea esi, [ecx + 0xec]
    lea edx, [esi + 128]
is_tok:
    mov eax, esi
    inc eax
    cmp eax, edx
    jae is_missing
    cmp byte ptr [esi], 0
    jz is_missing
    cmp byte ptr [esi], 0x70
    jne is_skip
    cmp byte ptr [esi + 1], 0x3a
    jne is_skip
    add esi, 2
    cmp esi, edx
    jae is_missing
    lea edi, [ebp - 64]
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 63
    jbe is_plim
    mov ecx, 63
is_plim:
    call tok_copy
    cmp byte ptr [ebp - 64], 0
    jz is_skip
    lea ecx, [ebp - 64]
    lea edx, [ebp - 96]
    call match_show
    jmp is_out
is_skip:
    cmp esi, edx
    jae is_missing
    mov al, [esi]
    test al, al
    jz is_missing
    inc esi
    cmp al, 0x2c
    jne is_skip
    jmp is_tok
is_missing:
    xor ecx, ecx
is_scan:
    cmp ecx, [ebx + count - vars]
    jge is_yes
    imul eax, ecx, ESIZE
    test dword ptr [ebx + eax + tab - vars + O_FLAGS], F_PL
    jnz is_no
    inc ecx
    jmp is_scan
is_yes:
    mov eax, 1
    jmp is_out
is_no:
    xor eax, eax
is_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Replaces `test al, al; mov [esi+9], al` in ServerResponded.
# The game has already appended this row to the on-screen index. Taking
# the index back out, or hiding the row, collapses that list to one row
# painted at the default spot. Leave the game's own show/hide byte alone.
# The saved p: tags rebuild the index once the reply has finished.
# Flags from `test al, al` are what `sete` at VIS_CONT reads.
.globl hook_vis
hook_vis:
    test al, al
    mov [esi + 9], al
    jmp VIS_CONT

# edi = row, ebx = vars. eax = 1 when this tagged row should not be
# constructed. An untagged row returns 0: the rules query needs the entry.
# Official and mod are not applied here. Those bytes are 0 until the row
# exists, so they would reject every server. Preserves ebx, esi, edi, ebp.
open_reject:
    test dword ptr [edi + O_FLAGS], F_PL
    jz rej_no
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call match_show
    test eax, eax
    jz rej_yes
    call mode_fail
    test eax, eax
    jnz rej_yes
    call pass_fail
    test eax, eax
    jnz rej_yes
    call player_fail
    test eax, eax
    jnz rej_yes
rej_no:
    xor eax, eax
    ret
rej_yes:
    mov eax, 1
    ret

# ebx = vars, esi = gameserveritem. edi = row, or 0 when the table is full.
# An existing row is updated and not wiped: the other page's panel slots
# stay. Does not bind a panel and does not count the arrival. Preserves
# ebx, esi, ebp.
note_item:
    push ebp
    mov eax, [esi + 4]
    movzx edx, word ptr [esi + 2]
    call find_row
    test edi, edi
    jnz ni_fill
    cmp dword ptr [ebx + count - vars], MAXN
    jge ni_full
    mov ecx, [ebx + count - vars]
    inc dword ptr [ebx + count - vars]
    imul eax, ecx, ESIZE
    lea edi, [ebx + eax + tab - vars]
    push edi
    xor eax, eax
ni_z:
    mov byte ptr [edi + eax], 0
    inc eax
    cmp eax, ESIZE
    jb ni_z
    pop edi
ni_fill:
    mov ax, [esi]
    mov [edi + O_CPORT], ax
    mov ax, [esi + 2]
    mov [edi + O_QPORT], ax
    mov eax, [esi + 4]
    mov [edi + O_IP], eax
    mov eax, [esi + 8]
    mov [edi + O_PING], eax
    mov eax, [esi + 0x94]
    mov [edi + O_PLAYERS], eax
    mov eax, [esi + 0x98]
    mov [edi + O_MAXP], eax
    mov eax, [esi + 0x9c]
    mov [edi + O_BOTS], eax
    mov al, [esi + 0xa0]
    mov [edi + O_PASS], al
    push esi
    push edi
    lea esi, [esi + 0xac]
    lea edi, [edi + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edi
    pop esi
    push esi
    push edi
    lea esi, [esi + 0x2e]
    lea edi, [edi + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edi
    pop esi
    mov ecx, esi
    call parse_tags
    or dword ptr [edi + O_FLAGS], F_SEEN
    jmp ni_out
ni_full:
    xor edi, edi
ni_out:
    pop ebp
    ret

# ecx = gameserveritem. eax = 1 when a p: tag is present and the open
# playlist hides it. No p: tag returns 0, so the row is still built and
# the rules query can name it. Players and official are not applied: this
# path has no saved row. The g: tag is still read so custom coop is hidden
# on All of pvp. Preserves ebx, esi, edi, ebp.
tag_rejects:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 112
    test ecx, ecx
    jz tj_none
    lea edi, [ebp - 96]
    call grab_mode
    cmp byte ptr [ecx + 0xec], 0
    jz tj_none
    lea esi, [ecx + 0xec]
    lea edx, [esi + 128]
tj_tok:
    mov eax, esi
    inc eax
    cmp eax, edx
    jae tj_none
    cmp byte ptr [esi], 0
    jz tj_none
    cmp byte ptr [esi], 0x70
    jne tj_skip
    cmp byte ptr [esi + 1], 0x3a
    jne tj_skip
    add esi, 2
    cmp esi, edx
    jae tj_none
    lea edi, [ebp - 64]
    mov ecx, edx
    sub ecx, esi
    cmp ecx, 63
    jbe tj_lim
    mov ecx, 63
tj_lim:
    call tok_copy
    cmp byte ptr [ebp - 64], 0
    jz tj_skip
    lea ecx, [ebp - 64]
    lea edx, [ebp - 96]
    call match_show
    test eax, eax
    jnz tj_none
    mov eax, 1
    jmp tj_out
tj_skip:
    cmp esi, edx
    jae tj_none
    mov al, [esi]
    test al, al
    jz tj_none
    inc esi
    cmp al, 0x2c
    jne tj_skip
    jmp tj_tok
tj_none:
    xor eax, eax
tj_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Replaces push 0x218 in ServerResponded, before the row constructor.
# Records the server from the item, then skips the constructor when the
# open filters reject a tagged row. Untagged rows are built so one rules
# query can run. A row past the table is built unless its p: tag is hidden.
# Does not show, hide, or sort. The game's esi, edi, ebx, and ebp stay.
.globl hook_alloc
hook_alloc:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    call base
    mov ebx, eax
    mov eax, [ebp]
    mov esi, [eax + 8]
    test esi, esi
    jz ha_build
    # Drop a listed address before it is recorded. Count it anyway so an
    # all-spam reply does not look empty and restore the saved list.
    lea_va ecx, spam_state
    push ecx
    mov eax, [esi + 4]
    push eax
    call spam_hit
    add esp, 8
    test eax, eax
    jnz ha_spam
    call note_item
    call ha_aim
    test edi, edi
    jz ha_cap
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz ha_new
    mov ecx, [ecx + 0x194]
    test ecx, ecx
    jz ha_new
    call bind_get
    test edx, edx
    jz ha_new
    # This reply found the stand-in already on the page. Copy the live item
    # onto that widget and do not construct a second row. ITEMCOPY pops the
    # item pointer.
    push esi
    push edi
    push edx
    push esi
    mov ecx, edx
    call ITEMCOPY
    pop edx
    pop edi
    pop esi
    call capture_om
    jmp ha_skip
ha_new:
    test dword ptr [edi + O_FLAGS], F_PL
    jz ha_build
    call open_reject
    test eax, eax
    jnz ha_skip
    jmp ha_build
ha_cap:
    mov ecx, esi
    call tag_rejects
    test eax, eax
    jnz ha_skip
ha_build:
    call ha_restore
    pop ebp
    pop edi
    pop esi
    pop ebx
    push 0x218
    jmp 0x10240285
ha_spam:
    inc dword ptr [ebx + responded - vars]
    pop ebp
    pop edi
    pop esi
    pop ebx
    jmp 0x10240345
ha_skip:
    # A constructed row is counted from hook_sr. A recorded row that never
    # reaches it still arrived, so the reply is not treated as empty and the
    # cache is written once from RefreshComplete.
    test edi, edi
    jz ha_untracked
    inc dword ptr [ebx + responded - vars]
ha_untracked:
    call ha_restore
    pop ebp
    pop edi
    pop esi
    pop ebx
    jmp 0x10240345

# Point mm and list at the page that owns this reply. The page on screen
# can be the other one, and its filters must not decide which servers the
# reply builds. Preserves ebx, esi, edi, ebp.
ha_aim:
    mov byte ptr [ebx + reply_swap - vars], 0
    cmp byte ptr [ebx + state - vars], 1
    jne ha_aim_out
    mov eax, [ebx + refreshing - vars]
    test eax, eax
    jz ha_aim_out
    mov ecx, [ebx + held1 - vars]
    test ecx, ecx
    jz ha_aim_2
    cmp eax, [ecx + 0x3e8]
    je ha_aim_set
ha_aim_2:
    mov ecx, [ebx + held2 - vars]
    test ecx, ecx
    jz ha_aim_out
    cmp eax, [ecx + 0x3e8]
    jne ha_aim_out
ha_aim_set:
    cmp ecx, [ebx + mm - vars]
    jne ha_aim_do
    cmp eax, [ebx + list - vars]
    je ha_aim_out
ha_aim_do:
    mov edx, [ebx + mm - vars]
    mov [ebx + saved_mm - vars], edx
    mov edx, [ebx + list - vars]
    mov [ebx + saved_list - vars], edx
    mov [ebx + mm - vars], ecx
    mov [ebx + list - vars], eax
    mov byte ptr [ebx + reply_swap - vars], 1
ha_aim_out:
    ret

ha_restore:
    cmp byte ptr [ebx + reply_swap - vars], 0
    je ha_res_out
    mov eax, [ebx + saved_mm - vars]
    mov [ebx + mm - vars], eax
    mov eax, [ebx + saved_list - vars]
    mov [ebx + list - vars], eax
    mov byte ptr [ebx + reply_swap - vars], 0
ha_res_out:
    ret

# Called in place of the postrule call inside ServerResponded.
# ecx is the server list. ebx is the row entry, esi is the list record,
# edi is the response object, and the caller's ebp frame holds the item.
.globl hook_sr
hook_sr:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    push eax
    call base
    inc byte ptr [eax + cb_depth - vars]
    mov byte ptr [eax + in_list - vars], 1
    pop eax
    call POSTRULE
    call base
    cmp byte ptr [eax + in_spawn - vars], 0
    jne hs_leave
    mov ebx, eax
    call drop_spawned
    mov ecx, [ebp + 12]
    mov eax, [ecx + 0x200]
    movzx edx, word ptr [ecx + 0x1fe]
    call find_row
    test edi, edi
    jnz hs_have
    cmp dword ptr [ebx + count - vars], MAXN
    jge hs_cap
    mov ecx, [ebx + count - vars]
    inc dword ptr [ebx + count - vars]
    imul eax, ecx, ESIZE
    lea edi, [ebx + eax + tab - vars]
    push edi
    xor eax, eax
hs_z:
    mov byte ptr [edi + eax], 0
    inc eax
    cmp eax, ESIZE
    jb hs_z
    pop edi
hs_have:
    mov ecx, [ebp + 12]
    mov eax, [ecx + 0x200]
    mov [edi + O_IP], eax
    mov ax, [ecx + 0x1fc]
    mov [edi + O_CPORT], ax
    mov ax, [ecx + 0x1fe]
    mov [edi + O_QPORT], ax
    mov edx, ecx
    mov eax, [ebp + 8]
    mov eax, [eax]
    push eax
    mov eax, [ebp + 4]
    mov ecx, [eax + 0xc]
    pop eax
    call bind_set
    or dword ptr [edi + O_FLAGS], F_SEEN
    and dword ptr [edi + O_FLAGS], 0xfffffff7
    # A live tag overwrites the saved playlist. A reply with no p: tag
    # keeps the saved name; rules are only a fallback for that case.
    and dword ptr [edi + O_FLAGS], 0xfffffffd
    mov ecx, [ebp]
    mov ecx, [ecx + 8]
    test ecx, ecx
    jz hs_vis
    mov eax, [ecx + 8]
    mov [edi + O_PING], eax
    mov eax, [ecx + 0x94]
    mov [edi + O_PLAYERS], eax
    mov eax, [ecx + 0x98]
    mov [edi + O_MAXP], eax
    mov eax, [ecx + 0x9c]
    mov [edi + O_BOTS], eax
    mov al, [ecx + 0xa0]
    mov [edi + O_PASS], al
    push ecx
    push edi
    lea esi, [ecx + 0xac]
    lea edi, [edi + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edi
    pop ecx
    push ecx
    push edi
    lea esi, [ecx + 0x2e]
    lea edi, [edi + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edi
    pop ecx
    call parse_tags
    mov edx, [ebp + 12]
    call capture_om
hs_vis:
    inc dword ptr [ebx + responded - vars]
    # The game already showed or hid this row. Hiding it again here runs
    # inside Steam's list callback and closes the game.
    cmp byte ptr [ebx + saw_row - vars], 0
    jne hs_q
    mov byte ptr [ebx + saw_row - vars], 1
    lea eax, [ebx + s_tr_row - vars]
    call trace
hs_q:
    mov eax, edi
    sub eax, ebx
    sub eax, tab - vars
    xor edx, edx
    mov ecx, ESIZE
    div ecx
    mov esi, eax
    # An arrival during the pass stays in the pool and off this page.
    # Hiding here is inside ServerResponded, which collapses the list.
    # The next tick's rebuild leaves the row out.
    cmp byte ptr [ebx + ping_gate - vars], 0
    je hs_q_go
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz hs_q_go
    mov ecx, [eax + 0x194]
    call bind_get
    test edx, edx
    jz hs_q_go
    or dword ptr [edi + O_FLAGS], F_AWAIT
hs_q_go:
    call enqueue
    jmp hs_leave
hs_cap:
    # Past 512 tracked rows the game's own filter stands. Hiding from this
    # callback is the path that was closing the game.
    inc dword ptr [ebx + responded - vars]
hs_leave:
    push eax
    call base
    dec byte ptr [eax + cb_depth - vars]
    pop eax
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. eax = 1 if some row already has a rules query. Preserves
# ebx, esi, edi, and ebp.
rules_busy:
    push esi
    push edi
    push ebp
    xor esi, esi
    xor eax, eax
    mov ebp, [ebx + list - vars]
    test ebp, ebp
    jz rb_nopanel
    mov ebp, [ebp + 0x194]
rb_nopanel:
rb_loop:
    cmp esi, [ebx + count - vars]
    jge rb_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    test dword ptr [edi + O_FLAGS], F_FLY
    jz rb_next
    mov ecx, [edi + O_PANEL]
    test ecx, ecx
    jz rb_slot2
    cmp ecx, ebp
    jne rb_other
    jmp rb_this
rb_slot2:
    mov ecx, [edi + O_PANEL2]
    test ecx, ecx
    jz rb_clear
    cmp ecx, ebp
    jne rb_other
rb_this:
    push ecx
    call bind_get
    test edx, edx
    jz rb_dead
    push edx
    call row_child
    pop edx
    test eax, eax
    jz rb_dead
    pop ecx
    cmp dword ptr [edx + 0x1f0], -1
    jne rb_yes
    jmp rb_next
rb_dead:
    pop ecx
    call bind_clear
rb_clear:
    and dword ptr [edi + O_FLAGS], 0xfffffffb
    jmp rb_next
rb_other:
    mov eax, 1
    jmp rb_out
rb_yes:
    mov eax, 1
rb_next:
    inc esi
    jmp rb_loop
rb_out:
    pop ebp
    pop edi
    pop esi
    ret

# Show or hide every saved row with the same rule as a live p: tag.
# A row with no playlist stays shown until some saved row has one.
# Does not rebuild the visible vector. Preserves ebx, esi, edi, ebp.
apply_saved:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    xor eax, eax
    xor ecx, ecx
as_any:
    cmp ecx, [ebx + count - vars]
    jge as_flag
    imul edx, ecx, ESIZE
    test dword ptr [ebx + edx + tab - vars + O_FLAGS], F_PL
    jz as_any_next
    mov eax, 1
    jmp as_flag
as_any_next:
    inc ecx
    jmp as_any
as_flag:
    mov cl, [ebx + in_list - vars]
    push ecx
    mov byte ptr [ebx + in_list - vars], al
    xor esi, esi
as_loop:
    cmp esi, [ebx + count - vars]
    jge as_restore
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz as_next
    mov ecx, [ecx + 0x194]
    call bind_get
    test edx, edx
    jz as_next
    call should_show
    xor ecx, ecx
    test al, al
    setnz cl
    mov edx, ecx
    call safe_show
as_next:
    inc esi
    jmp as_loop
as_restore:
    pop ecx
    mov byte ptr [ebx + in_list - vars], cl
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. One pass, after the master reply has finished. Preserves ebx.
# Ping is lowest at the top. If the player has already switched pages, the
# column is still forced and the list is sorted the next time it is shown.
hide_unknown:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + did_hide - vars], 0
    jne hu_out
    mov byte ptr [ebx + did_hide - vars], 1
    lea eax, [ebx + s_tr_hide - vars]
    call trace
    mov byte ptr [ebx + in_list - vars], 0
    mov ecx, [ebx + refreshing - vars]
    test ecx, ecx
    jnz hu_col
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz hu_out
hu_col:
    cmp ecx, [ebx + list - vars]
    jne hu_force
    cmp dword ptr [ebx + responded - vars], 0
    jle hu_force
    mov eax, [ebx + responded - vars]
    cmp eax, [ebx + settled - vars]
    jne hu_force
    cmp dword ptr [ecx + 0x31c], 0
    jne hu_force
    cmp byte ptr [ecx + 0x320], 0
    jne hu_force
    jmp hu_paint
hu_force:
    mov dword ptr [ecx + 0x31c], 0
    mov byte ptr [ecx + 0x320], 0
    mov eax, [ebx + list - vars]
    test eax, eax
    jz hu_out
    cmp eax, ecx
    je hu_paint
    mov dword ptr [eax + 0x31c], 0
    mov byte ptr [eax + 0x320], 0
hu_paint:
    # Drop servers the reply did not include, and build the tab on screen
    # even when that tab is not the page the reply was filling.
    call spawn_missing
    mov ecx, [ebx + list - vars]
    test ecx, ecx
    jz hu_out
    call rebuild_visible
hu_out:
    pop ebp
    pop edi
    pop esi
    ret

# eax = asciz message. Overwrites insurgency/cfg/serverbrowser_trace.txt
# with that word so a crash leaves the last stage. Preserves ebx, ecx,
# esi, edi, and ebp.
trace:
    push ebx
    push ecx
    push esi
    push edi
    push ebp
    push eax
    call base
    mov ebx, eax
    lea esi, [ebx + s_trace - vars]
    call build_path
    test eax, eax
    jz tr_drop
    call write_open
    test eax, eax
    jz tr_drop
    mov ebp, eax
    pop esi
    xor ecx, ecx
tr_len:
    cmp byte ptr [esi + ecx], 0
    je tr_wr
    inc ecx
    cmp ecx, 32
    jb tr_len
tr_wr:
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push ecx
    push esi
    push ebp
    call_iat IAT_WRITE
    push ebp
    call_iat IAT_CLOSE
    jmp tr_out
tr_drop:
    pop eax
tr_out:
    pop ebp
    pop edi
    pop esi
    pop ecx
    pop ebx
    ret

# Client frame. HudUpdate calls the getter at 0x101e5f20. That getter ignores
# the double the caller left on the stack and returns with ret, so this
# wrapper restores every register and jumps there. It does not pop the
# double. The walk runs only while a pass is open. ecx on entry is the
# client object and has to reach the getter unchanged.
.globl hook_frame
hook_frame:
    push eax
    push ecx
    push edx
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    cmp byte ptr [ebx + ping_gate - vars], 0
    je hf_leave
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne hf_leave
    cmp byte ptr [ebx + in_pump - vars], 0
    jne hf_leave
    call pump
hf_leave:
    pop ebp
    pop edi
    pop esi
    pop ebx
    pop edx
    pop ecx
    pop eax
    jmp 0x101e5f20

# Browser page Think. The thunk at 0x1023bd20 jumps to Panel::Think.
# The client frame is what advances the pass. This pumps the same walk when
# this page's Think runs and its list is the open pass.
# ecx stays the page for the base Think. Preserves ebx, esi, edi, ebp.
.globl hook_page_think
hook_page_think:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    call base
    mov ebx, eax
    pop ecx
    cmp byte ptr [ebx + ping_gate - vars], 0
    je hpt_leave
    cmp byte ptr [ebx + cb_depth - vars], 0
    jne hpt_leave
    cmp byte ptr [ebx + in_pump - vars], 0
    jne hpt_leave
    mov eax, [ebx + pass_list - vars]
    test eax, eax
    jz hpt_leave
    cmp eax, [ecx + 0x3e8]
    jne hpt_leave
    call adopt_page
    push ecx
    call pump
    pop ecx
hpt_leave:
    pop ebp
    pop edi
    pop esi
    pop ebx
    jmp 0x103fbe50

# CServerListEntry tick. The client frame advances the pass. A visible row
# still ticks, and this hook pumps once per curtime value. Later ticks in
# that frame still run the original Think. One ServerRules is started from
# pump, never from a Steam callback. ecx is the entry and has to reach the
# replayed prologue.
.globl hook_think
hook_think:
    push ecx
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    call globals
    test eax, eax
    jz ht_pump
    mov eax, [eax + 0xc]
    cmp byte ptr [ebx + saw_tick - vars], 0
    je ht_new
    cmp eax, [ebx + seen_time - vars]
    je ht_skip
ht_new:
    mov [ebx + seen_time - vars], eax
    mov byte ptr [ebx + saw_tick - vars], 1
ht_pump:
    call pump
ht_skip:
    pop ebp
    pop edi
    pop esi
    pop ebx
    pop ecx
    push ebp
    mov ebp, esp
    push ecx
    push esi
    mov esi, ecx
    jmp THINK_CONT

# RulesResponded. The original prologue is replayed on the way out.
# Stack on entry: ret, rule, value. ecx is the rules response object.
.globl hook_rules
hook_rules:
    push ebx
    push esi
    push edi
    push ebp
    sub esp, 8
    push eax
    call base
    inc byte ptr [eax + cb_depth - vars]
    pop eax
    mov [esp], ecx
    mov esi, [esp + 28]
    mov edi, [esp + 32]
    test esi, esi
    jz hr_restore
    test edi, edi
    jz hr_restore
    call base
    mov [esp + 4], eax
    push edi
    lea ecx, [eax + s_sv - vars]
    push ecx
    push esi
    call STRICMP
    add esp, 8
    pop edi
    test eax, eax
    jnz hr_restore
    mov esi, edi
    mov ebx, [esp + 4]
    mov ecx, [esp]
    mov eax, [ecx + 0x78]
    movzx edx, word ptr [ecx + 0x76]
    call find_row
    test edi, edi
    jz hr_restore
    push edi
    lea edi, [edi + O_PL]
    mov ecx, 64
    call copy_cap
    pop edi
    test dword ptr [edi + O_FLAGS], F_PL
    jnz hr_flagged
    mov byte ptr [ebx + did_save - vars], 0
    mov byte ptr [ebx + need_list - vars], 1
hr_flagged:
    or dword ptr [edi + O_FLAGS], F_PL
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call match_show
    xor ecx, ecx
    test al, al
    setnz cl
    mov edx, ecx
    call safe_show
hr_restore:
    mov ecx, [esp]
    # Unselected rows only need sv_playlist. The original body logs every
    # rule and SetText's the row, which crashes once replies start arriving.
    cmp byte ptr [ecx + 0x40], 0
    jnz hr_orig
    add esp, 8
    pop ebp
    pop edi
    pop esi
    pop ebx
    push eax
    call base
    dec byte ptr [eax + cb_depth - vars]
    pop eax
    ret 8
hr_orig:
    add esp, 8
    pop ebp
    pop edi
    pop esi
    pop ebx
    push ebp
    mov ebp, esp
    sub esp, 0x228
    jmp RULES_CONT

# Prologue of RulesFailedToRespond. Skip the status-text body unless this
# row is the selected one. edi is not live yet; ecx is the response object.
.globl hook_fail_head
hook_fail_head:
    cmp byte ptr [ecx + 0x40], 0
    jnz fh_orig
    push ebx
    push esi
    push edi
    push ebp
    mov edi, ecx
    call rules_finished
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret
fh_orig:
    push ebp
    mov ebp, esp
    sub esp, 0x110
    jmp FAIL_CONT

# Selected-row RulesResponded returns here. hook_rules raised cb_depth.
.globl hook_rules_epi
hook_rules_epi:
    push eax
    call base
    dec byte ptr [eax + cb_depth - vars]
    pop eax
    mov esp, ebp
    pop ebp
    ret 8

.globl hook_fail
hook_fail:
    call rules_finished
    pop edi
    pop esi
    pop ebx
    mov esp, ebp
    pop ebp
    ret

.globl hook_done
hook_done:
    mov edi, esi
    call rules_finished
    pop esi
    ret

.equ SNW, 0x103deb20
.equ CONSTRUCT, 0x100e6540
.equ FMTD, 0x105316ac
.equ TOK_REQ, 0x1058b9dc
.equ TOK_DONE, 0x1058ba00
.equ LOCALE, 0x1075bd58

# ecx = server list. Writes the status label and returns to the caller.
# The same early exits as the game: no request, or no label, and it does
# nothing. A progress string already stored on the list is shown as-is.
# Otherwise the first number is the visible vector length and the second
# is the master total. A nested call, from inside the label update, returns
# without writing. Preserves ebx, esi, edi, ebp.
write_status:
    push ebx
    push esi
    push edi
    push ebp
    lea_va eax, post_busy
    cmp byte ptr [eax], 0
    jne ws_out
    mov byte ptr [eax], 1
    test ecx, ecx
    jz ws_clear
    mov esi, ecx
    cmp dword ptr [esi + 0x1d8], 0
    je ws_clear
    mov ecx, [esi + 0x198]
    test ecx, ecx
    jz ws_clear
    cmp word ptr [esi + 0x1f4], 0
    je ws_nums
    mov eax, [ecx]
    push 0
    lea edx, [esi + 0x1f4]
    push edx
    call dword ptr [eax + 0x34c]
    jmp ws_clear
ws_nums:
    xor ebx, ebx
    mov eax, [esi + 0x194]
    test eax, eax
    jz ws_store
    mov ebx, [eax + 0x1c0]
    test ebx, ebx
    jns ws_store
    xor ebx, ebx
ws_store:
    movzx edi, word ptr [esi + 0x1b2]
    lea_va eax, post_left
    mov [eax], ebx
    lea_va eax, post_right
    mov [eax], edi
    lea_va eax, post_req
    mov byte ptr [eax], 0
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ws_tok
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz ws_tok
    mov eax, [ecx]
    test eax, eax
    jz ws_tok
    push dword ptr [esi + 0x1d8]
    mov eax, [eax + 0x28]
    call eax
    test al, al
    jz ws_tok
    lea_va eax, post_req
    mov byte ptr [eax], 1
ws_tok:
    lea_va ecx, LOCALE
    mov ecx, [ecx]
    test ecx, ecx
    jz ws_clear
    lea_va edx, TOK_DONE
    lea_va eax, post_req
    cmp byte ptr [eax], 0
    je ws_find
    lea_va edx, TOK_REQ
ws_find:
    push edx
    mov eax, [ecx]
    call dword ptr [eax + 0x2c]
    test eax, eax
    jz ws_clear
    lea_va ecx, post_fmt
    mov [ecx], eax
    lea_va eax, post_left
    push dword ptr [eax]
    lea_va eax, FMTD
    push eax
    push 8
    lea_va eax, post_a
    push eax
    lea_va eax, SNW
    call eax
    add esp, 16
    lea_va eax, post_right
    push dword ptr [eax]
    lea_va eax, FMTD
    push eax
    push 8
    lea_va eax, post_b
    push eax
    lea_va eax, SNW
    call eax
    add esp, 16
    lea_va eax, post_line
    mov word ptr [eax], 0
    lea_va eax, post_b
    push eax
    lea_va eax, post_a
    push eax
    push 2
    lea_va eax, post_fmt
    push dword ptr [eax]
    push 0x100
    lea_va eax, post_line
    push eax
    lea_va eax, LOCALE
    push dword ptr [eax]
    lea_va eax, CONSTRUCT
    call eax
    add esp, 28
    mov ecx, [esi + 0x198]
    test ecx, ecx
    jz ws_clear
    mov eax, [ecx]
    test eax, eax
    jz ws_clear
    push 0
    lea_va edx, post_line
    push edx
    call dword ptr [eax + 0x34c]
ws_clear:
    lea_va eax, post_busy
    mov byte ptr [eax], 0
ws_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# Replaces the status function. Callers still use call, and ret goes back
# to them. The original body is not entered.
.globl hook_post
hook_post:
    call write_status
    ret

# ebx = vars. eax = 1 when a saved row has F_SEEN. Preserves esi, edi, ebp.
any_seen:
    push esi
    push edi
    xor esi, esi
seen_loop:
    cmp esi, [ebx + count - vars]
    jge seen_no
    imul edi, esi, ESIZE
    test dword ptr [ebx + edi + tab - vars + O_FLAGS], F_SEEN
    jnz seen_yes
    inc esi
    jmp seen_loop
seen_yes:
    mov eax, 1
    jmp seen_out
seen_no:
    xor eax, eax
seen_out:
    pop edi
    pop esi
    ret

# --- refresh finished -----------------------------------------------------
# The stolen `push imm32` has a HIGHLOW relocation. build.py turns that
# relocation into padding. If it stays, a rebased DLL adds the load delta
# to this jump and RefreshComplete lands in steamclient.
.globl hook_complete
hook_complete:
    push esi
    mov esi, ecx
    push eax
    lea_va eax, s_tr_done
    call trace
    call base
    inc byte ptr [eax + cb_depth - vars]
    pop eax
    lea_va eax, LOGTEXT
    push eax
    call_iat IAT_LOG
    add esp, 4
    lea ecx, [esi - 0x188]
    call POSTRULE
    push ebx
    push edi
    push ebp
    call base
    mov ebx, eax
    mov byte ptr [ebx + in_list - vars], 0
    # The user already blanked this page. Do not compact it and do not
    # paint the save. The walk starts now that state is no longer 1.
    cmp byte ptr [ebx + ping_gate - vars], 0
    jne hc_pass
    cmp dword ptr [ebx + responded - vars], 0
    jle hc_empty
    # Spam increments responded and never sets F_SEEN. Keep the pool.
    call any_seen
    test eax, eax
    jz hc_empty
    call compact
    call save_cache
    mov byte ptr [ebx + state - vars], 2
    mov byte ptr [ebx + logged - vars], 0
    mov byte ptr [ebx + need_paint - vars], 0
    mov byte ptr [ebx + want_auto - vars], 0
    jmp hc_end
hc_pass:
    mov byte ptr [ebx + state - vars], 2
    mov byte ptr [ebx + need_paint - vars], 0
    mov byte ptr [ebx + want_auto - vars], 0
    jmp hc_end
hc_empty:
    # An empty reply must not compact the saved servers away, and it does
    # not start a ping pass.
    cmp dword ptr [ebx + count - vars], 0
    jg hc_keep
    mov byte ptr [ebx + loaded - vars], 0
    call load_cache
    cmp dword ptr [ebx + count - vars], 0
    jle hc_none
hc_keep:
    mov byte ptr [ebx + state - vars], 2
    mov byte ptr [ebx + want_auto - vars], 0
    call log_saved
    mov byte ptr [ebx + need_paint - vars], 1
    jmp hc_end
hc_none:
    mov byte ptr [ebx + state - vars], 0
hc_end:
    # Success already wrote the file. An empty reply must not. Either way
    # the row tick must not write it again until a rules reply learns a
    # playlist.
    mov byte ptr [ebx + did_save - vars], 1
    push eax
    call base
    dec byte ptr [eax + cb_depth - vars]
    pop eax
    cmp byte ptr [ebx + need_paint - vars], 0
    je hc_ret
    cmp byte ptr [ebx + in_req - vars], 0
    jne hc_ret
    cmp byte ptr [ebx + ping_gate - vars], 0
    je hc_restore
    mov eax, [ebx + list - vars]
    cmp eax, [ebx + pass_list - vars]
    jne hc_restore
    mov byte ptr [ebx + need_paint - vars], 0
    jmp hc_ret
hc_restore:
    call restore_paint
    test eax, eax
    jz hc_ret
    mov byte ptr [ebx + need_paint - vars], 0
hc_ret:
    lea ecx, [esi - 0x188]
    call POSTRULE
    pop ebp
    pop edi
    pop ebx
    pop esi
    ret 8

# ecx = server playlist, edx = mode. eax = 1 when a miss should drop the
# row. The page name is the one prepare copied. A row with no playlist is
# not another mode's server, so a miss still drops it. ebx = vars.
# Preserves ebx, esi, edi, ebp.
req_covers:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 8
    mov edi, ecx
    mov [ebp - 4], edx
    cmp byte ptr [edi], 0
    jz rq_yes
    lea esi, [ebx + req_pl - vars]
    push esi
    lea_va eax, s_all
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jz rq_coop
    lea esi, [ebx + req_pl - vars]
    push esi
    lea_va eax, s_pvp
    push eax
    call STRICMP
    add esp, 8
    test eax, eax
    jnz rq_exact
    lea_va eax, s_sus
    call ms_is
    jz rq_yes
    lea_va eax, s_tac
    call ms_is
    jz rq_yes
    lea_va eax, s_comp
    call ms_is
    jz rq_yes
    lea_va eax, s_custom
    call ms_is
    jnz rq_no
    mov ecx, [ebp - 4]
    test ecx, ecx
    jz rq_yes
    cmp byte ptr [ecx], 0
    jz rq_yes
    call mode_is_coop
    test eax, eax
    jnz rq_no
    jmp rq_yes
rq_coop:
    lea_va eax, s_conq
    call ms_is
    jz rq_yes
    lea_va eax, s_coop
    call ms_is
    jz rq_yes
    lea_va eax, s_hard
    call ms_is
    jz rq_yes
    lea_va eax, s_elite
    call ms_is
    jz rq_yes
    jmp rq_no
rq_exact:
    lea esi, [ebx + req_pl - vars]
    push edi
    push esi
    call STRICMP
    add esp, 8
    test eax, eax
    jnz rq_no
rq_yes:
    mov eax, 1
    jmp rq_out
rq_no:
    xor eax, eax
rq_out:
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. A finished reply keeps every server that answered. A server
# the open playlist did not ask for stays: the master filter is
# mm/playlist:<page name>, so a PvP reply never returns coop. An empty
# reply does not call this. The rules queue is rebuilt from what remains.
# The cap stays 512.
compact:
    push esi
    push edi
    push ebp
    xor esi, esi
    xor ebp, ebp
cp_pack:
    cmp esi, [ebx + count - vars]
    jge cp_counted
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    test dword ptr [edi + O_FLAGS], F_SEEN
    jnz cp_keep
    cmp byte ptr [ebx + req_scoped - vars], 0
    je cp_drop
    lea ecx, [edi + O_PL]
    lea edx, [edi + O_MODE]
    call req_covers
    test eax, eax
    jz cp_keep
cp_drop:
    mov dword ptr [edi + O_ENTRY], 0
    mov dword ptr [edi + O_HANDLE], 0
    mov dword ptr [edi + O_PANEL], 0
    mov dword ptr [edi + O_ENTRY2], 0
    mov dword ptr [edi + O_HANDLE2], 0
    mov dword ptr [edi + O_PANEL2], 0
    jmp cp_step
cp_keep:
    cmp ebp, esi
    je cp_held
    push esi
    mov esi, edi
    mov ecx, ESIZE
    imul eax, ebp, ESIZE
    lea edi, [ebx + eax + tab - vars]
    cld
    rep movsb
    pop esi
cp_held:
    inc ebp
cp_step:
    inc esi
    jmp cp_pack
cp_counted:
    mov [ebx + count - vars], ebp
    pop ebp
    mov dword ptr [ebx + qhead - vars], 0
    mov dword ptr [ebx + qtail - vars], 0
    xor esi, esi
cp_re:
    cmp esi, [ebx + count - vars]
    jge cp_out
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    and dword ptr [edi + O_FLAGS], 0xfffffffd
    call enqueue
    inc esi
    jmp cp_re
cp_out:
    pop edi
    pop esi
    ret

# ebx = vars. Log the saved-list line once per failed reply.
log_saved:
    push eax
    cmp byte ptr [ebx + logged - vars], 0
    jne lg_out
    mov byte ptr [ebx + logged - vars], 1
    lea eax, [ebx + s_log - vars]
    push eax
    call_iat IAT_LOG
    add esp, 4
lg_out:
    pop eax
    ret

# --- cache file -----------------------------------------------------------
# Build pathbuf from the exe directory plus the wchar suffix in esi.
# eax = 1 on success. ebx = vars. Preserves ebx.
build_path:
    push ecx
    push edx
    push edi
    push 300
    lea eax, [ebx + pathbuf - vars]
    push eax
    push 0
    call_iat IAT_MODNAME
    test eax, eax
    jz bp_fail
    cmp eax, 290
    jae bp_fail
    lea edi, [ebx + pathbuf - vars]
    xor ecx, ecx
    xor edx, edx
bp_scan:
    cmp ecx, eax
    jae bp_cut
    cmp word ptr [edi + ecx * 2], 0x5c
    jne bp_sl
    mov edx, ecx
bp_sl:
    cmp word ptr [edi + ecx * 2], 0x2f
    jne bp_nx
    mov edx, ecx
bp_nx:
    inc ecx
    jmp bp_scan
bp_cut:
    inc edx
    lea edi, [edi + edx * 2]
    mov ecx, 80
bp_app:
    mov ax, [esi]
    mov [edi], ax
    test ax, ax
    jz bp_ok
    add esi, 2
    add edi, 2
    dec ecx
    jnz bp_app
    mov word ptr [edi], 0
bp_ok:
    mov eax, 1
    jmp bp_out
bp_fail:
    xor eax, eax
bp_out:
    pop edi
    pop edx
    pop ecx
    ret

# ebx = vars. Load once. A bad file leaves the table empty.
load_cache:
    cmp byte ptr [ebx + loaded - vars], 0
    jne lc_ret
    mov byte ptr [ebx + loaded - vars], 1
    cmp dword ptr [ebx + count - vars], 0
    jne lc_ret
    push esi
    push edi
    push ebp
    lea esi, [ebx + s_txt - vars]
    call build_path
    test eax, eax
    jz lc_end
    push 0
    push 0x80
    push 3
    push 0
    push 1
    push 0x80000000
    lea eax, [ebx + pathbuf - vars]
    push eax
    call_iat IAT_CREATE
    cmp eax, -1
    je lc_end
    mov ebp, eax
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push 8
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_READ
    test eax, eax
    jz lc_bad
    cmp dword ptr [ebx + nread - vars], 8
    jne lc_bad
    cmp dword ptr [ebx + scratch - vars], 0x31584253
    je lc_v1
    cmp dword ptr [ebx + scratch - vars], 0x32584253
    jne lc_bad
    mov byte ptr [ebx + in_list - vars], 1
    jmp lc_count
lc_v1:
    mov byte ptr [ebx + in_list - vars], 0
lc_count:
    mov edx, [ebx + scratch + 4 - vars]
    cmp edx, 1
    jb lc_bad
    cmp edx, MAXN
    ja lc_bad
    mov [ebx + count - vars], edx
    xor esi, esi
lc_rec:
    cmp esi, [ebx + count - vars]
    jge lc_tail
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    mov eax, 192
    cmp byte ptr [ebx + in_list - vars], 0
    je lc_wide
    mov eax, 224
lc_wide:
    push eax
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_READ
    test eax, eax
    jz lc_bad
    mov eax, 192
    cmp byte ptr [ebx + in_list - vars], 0
    je lc_wcmp
    mov eax, 224
lc_wcmp:
    cmp [ebx + nread - vars], eax
    jne lc_bad
    imul eax, esi, ESIZE
    lea edx, [ebx + eax + tab - vars]
    xor eax, eax
lc_zz:
    mov byte ptr [edx + eax], 0
    inc eax
    cmp eax, ESIZE
    jb lc_zz
    mov eax, [ebx + scratch - vars]
    mov [edx + O_IP], eax
    mov ax, [ebx + scratch + 4 - vars]
    mov [edx + O_CPORT], ax
    mov ax, [ebx + scratch + 6 - vars]
    mov [edx + O_QPORT], ax
    mov eax, [ebx + scratch + 8 - vars]
    mov [edx + O_PING], eax
    mov eax, [ebx + scratch + 12 - vars]
    mov [edx + O_PLAYERS], eax
    mov eax, [ebx + scratch + 16 - vars]
    mov [edx + O_MAXP], eax
    mov eax, [ebx + scratch + 20 - vars]
    mov [edx + O_BOTS], eax
    mov al, [ebx + scratch + 24 - vars]
    mov [edx + O_PASS], al
    mov al, [ebx + scratch + 25 - vars]
    mov [edx + O_OFFICIAL], al
    mov al, [ebx + scratch + 26 - vars]
    mov [edx + O_MOD], al
    push esi
    push edx
    lea esi, [ebx + scratch + 28 - vars]
    lea edi, [edx + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edx
    pop esi
    push esi
    push edx
    lea esi, [ebx + scratch + 92 - vars]
    lea edi, [edx + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edx
    pop esi
    push esi
    push edx
    lea esi, [ebx + scratch + 124 - vars]
    lea edi, [edx + O_PL]
    mov ecx, 64
    call copy_cap
    pop edx
    pop esi
    cmp byte ptr [ebx + in_list - vars], 0
    jz lc_nomode
    push esi
    push edx
    lea esi, [ebx + scratch + 192 - vars]
    lea edi, [edx + O_MODE]
    mov ecx, 32
    call copy_cap
    pop edx
    pop esi
lc_nomode:
    cmp byte ptr [edx + O_PL], 0
    jz lc_next
    or dword ptr [edx + O_FLAGS], F_PL
lc_next:
    inc esi
    jmp lc_rec
lc_tail:
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push 4
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_READ
    test eax, eax
    jz lc_bad
    cmp dword ptr [ebx + nread - vars], 4
    jne lc_bad
    mov eax, 0x31584253
    cmp byte ptr [ebx + in_list - vars], 0
    je lc_tcmp
    mov eax, 0x32584253
lc_tcmp:
    cmp [ebx + scratch - vars], eax
    je lc_close
lc_bad:
    mov dword ptr [ebx + count - vars], 0
lc_close:
    push ebp
    call_iat IAT_CLOSE
lc_end:
    # in_list was the wide-record flag for this load. Leaving it set makes
    # the next rebuild skip its sort. The early return above does not come
    # through here, and it does not use that flag.
    mov byte ptr [ebx + in_list - vars], 0
    pop ebp
    pop edi
    pop esi
lc_ret:
    ret

# ebx = vars.
save_cache:
    push esi
    push edi
    push ebp
    cmp dword ptr [ebx + count - vars], 0
    je sv_end
    lea esi, [ebx + s_tmp - vars]
    call build_path
    test eax, eax
    jz sv_end
    call write_open
    test eax, eax
    jz sv_end
    mov ebp, eax
    call write_body
    push ebp
    call_iat IAT_CLOSE
    test edi, edi
    jz sv_end
    lea esi, [ebx + s_txt - vars]
    call build_path
    test eax, eax
    jz sv_end
    call write_open
    test eax, eax
    jz sv_end
    mov ebp, eax
    call write_body
    push ebp
    call_iat IAT_CLOSE
    # The menu page keeps its own table. This pool is one playlist's reply.
sv_end:
    pop ebp
    pop edi
    pop esi
    ret

# pathbuf is the filename. eax = handle or 0.
write_open:
    push 0
    push 0x80
    push 2
    push 0
    push 1
    push 0x40000000
    lea eax, [ebx + pathbuf - vars]
    push eax
    call_iat IAT_CREATE
    cmp eax, -1
    jne wo_ok
    xor eax, eax
wo_ok:
    ret

# ebp = handle. edi = 1 on success.
write_body:
    push esi
    mov dword ptr [ebx + scratch - vars], 0x32584253
    mov eax, [ebx + count - vars]
    mov [ebx + scratch + 4 - vars], eax
    push 0
    lea eax, [ebx + scratch + 8 - vars]
    push eax
    push 8
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_WRITE
    mov edi, 1
    xor esi, esi
wb_loop:
    cmp esi, [ebx + count - vars]
    jge wb_tail
    imul eax, esi, ESIZE
    lea edx, [ebx + eax + tab - vars]
    lea ecx, [ebx + scratch - vars]
    push edi
    mov edi, ecx
    xor eax, eax
    mov ecx, 56
wb_z:
    mov dword ptr [edi + eax * 4], 0
    inc eax
    cmp eax, ecx
    jb wb_z
    pop edi
    mov eax, [edx + O_IP]
    mov [ebx + scratch - vars], eax
    mov ax, [edx + O_CPORT]
    mov [ebx + scratch + 4 - vars], ax
    mov ax, [edx + O_QPORT]
    mov [ebx + scratch + 6 - vars], ax
    mov eax, [edx + O_PING]
    mov [ebx + scratch + 8 - vars], eax
    mov eax, [edx + O_PLAYERS]
    mov [ebx + scratch + 12 - vars], eax
    mov eax, [edx + O_MAXP]
    mov [ebx + scratch + 16 - vars], eax
    mov eax, [edx + O_BOTS]
    mov [ebx + scratch + 20 - vars], eax
    mov al, [edx + O_PASS]
    mov [ebx + scratch + 24 - vars], al
    mov al, [edx + O_OFFICIAL]
    mov [ebx + scratch + 25 - vars], al
    mov al, [edx + O_MOD]
    mov [ebx + scratch + 26 - vars], al
    push esi
    push edi
    push edx
    lea esi, [edx + O_NAME]
    lea edi, [ebx + scratch + 28 - vars]
    mov ecx, 64
    call copy_cap
    pop edx
    push edx
    lea esi, [edx + O_MAP]
    lea edi, [ebx + scratch + 92 - vars]
    mov ecx, 32
    call copy_cap
    pop edx
    lea esi, [edx + O_PL]
    lea edi, [ebx + scratch + 124 - vars]
    mov ecx, 64
    call copy_cap
    lea esi, [edx + O_MODE]
    lea edi, [ebx + scratch + 192 - vars]
    mov ecx, 32
    call copy_cap
    pop edi
    pop esi
    push 0
    lea eax, [ebx + scratch + 240 - vars]
    push eax
    push 224
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_WRITE
    inc esi
    jmp wb_loop
wb_tail:
    mov dword ptr [ebx + scratch - vars], 0x32584253
    push 0
    lea eax, [ebx + scratch + 8 - vars]
    push eax
    push 4
    lea eax, [ebx + scratch - vars]
    push eax
    push ebp
    call_iat IAT_WRITE
    pop esi
    ret

# Main-menu server list. news_home.html loads insurgency/html/menu_servers.js.
# One array entry is [ip, port, players, max, ping, mods, name, map, mode, fav].
# mods and fav are 1 or 0. A server with no players is left out unless it
# is a Steam favorite. The page sorts favorites first. Preserves ebx, esi,
# edi, ebp.
js_open:
    push esi
    push edi
    push ebp
    lea esi, [ebx + s_js - vars]
    call build_path
    test eax, eax
    jz jo_fail
    call write_open
    jmp jo_out
jo_fail:
    xor eax, eax
jo_out:
    pop ebp
    pop edi
    pop esi
    ret

# esi = C string, ebp = handle. Preserves ebx, esi, edi, ebp.
js_puts:
    push esi
    push edi
    xor ecx, ecx
jp_len:
    cmp byte ptr [esi + ecx], 0
    je jp_go
    inc ecx
    cmp ecx, 600
    jb jp_len
jp_go:
    test ecx, ecx
    jz jp_out
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push ecx
    push esi
    push ebp
    call_iat IAT_WRITE
jp_out:
    pop edi
    pop esi
    ret

# eax = unsigned value. Appends decimal digits at edi. Preserves ecx.
js_utoa:
    push ebx
    push ecx
    push edx
    push esi
    sub esp, 16
    lea ebx, [esp + 15]
    mov byte ptr [ebx], 0
    mov ecx, 10
ju_div:
    xor edx, edx
    div ecx
    add dl, 0x30
    dec ebx
    mov [ebx], dl
    test eax, eax
    jnz ju_div
ju_copy:
    mov al, [ebx]
    test al, al
    jz ju_done
    mov [edi], al
    inc edi
    inc ebx
    jmp ju_copy
ju_done:
    add esp, 16
    pop esi
    pop edx
    pop ecx
    pop ebx
    ret

# esi = source. Appends a JS string body at edi. eax = 0 when the line
# would pass the end of linebuf. Skips bytes below 0x20. Preserves esi.
js_esc:
    push esi
je_loop:
    lea edx, [ebx + linebuf + 560 - vars]
    cmp edi, edx
    jae je_clip
    mov al, [esi]
    test al, al
    jz je_ok
    inc esi
    cmp al, 0x20
    jb je_loop
    cmp al, 0x22
    je je_quote
    cmp al, 0x5c
    je je_quote
    mov [edi], al
    inc edi
    jmp je_loop
je_quote:
    mov byte ptr [edi], 0x5c
    inc edi
    mov [edi], al
    inc edi
    jmp je_loop
je_ok:
    mov eax, 1
    pop esi
    ret
je_clip:
    xor eax, eax
    pop esi
    ret

# edi = memory row, ebp = handle. Writes one line, or nothing.
# Preserves ebx, esi, edi, ebp.
js_row:
    push esi
    push edi
    push ebp
    cmp dword ptr [edi + O_IP], 0
    je jr_out
    cmp word ptr [edi + O_CPORT], 0
    je jr_out
    cmp dword ptr [edi + O_PLAYERS], 0
    jg jr_emit
    mov esi, edi
    call row_fav
    test eax, eax
    jz jr_out
    mov edi, esi
jr_emit:
    mov esi, edi
    lea edi, [ebx + linebuf - vars]
    mov byte ptr [edi], 0x5b
    inc edi
    mov byte ptr [edi], 0x22
    inc edi
    mov ecx, [esi + O_IP]
    mov eax, ecx
    shr eax, 24
    call js_utoa
    mov byte ptr [edi], 0x2e
    inc edi
    mov eax, ecx
    shr eax, 16
    and eax, 0xff
    call js_utoa
    mov byte ptr [edi], 0x2e
    inc edi
    mov eax, ecx
    shr eax, 8
    and eax, 0xff
    call js_utoa
    mov byte ptr [edi], 0x2e
    inc edi
    mov eax, ecx
    and eax, 0xff
    call js_utoa
    mov byte ptr [edi], 0x22
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    movzx eax, word ptr [esi + O_CPORT]
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    mov eax, [esi + O_PLAYERS]
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    mov eax, [esi + O_MAXP]
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    mov eax, [esi + O_PING]
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    movzx eax, byte ptr [esi + O_MOD]
    and eax, 1
    call js_utoa
    mov byte ptr [edi], 0x2c
    inc edi
    mov byte ptr [edi], 0x22
    inc edi
    push esi
    add esi, O_NAME
    call js_esc
    pop esi
    test eax, eax
    jz jr_out
    mov byte ptr [edi], 0x22
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    mov byte ptr [edi], 0x22
    inc edi
    push esi
    add esi, O_MAP
    call js_esc
    pop esi
    test eax, eax
    jz jr_out
    mov byte ptr [edi], 0x22
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    mov byte ptr [edi], 0x22
    inc edi
    push esi
    add esi, O_MODE
    call js_esc
    pop esi
    test eax, eax
    jz jr_out
    mov byte ptr [edi], 0x22
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    call row_fav
    call js_utoa
    mov byte ptr [edi], 0x5d
    inc edi
    mov byte ptr [edi], 0x2c
    inc edi
    mov byte ptr [edi], 10
    inc edi
    mov byte ptr [edi], 0
    lea esi, [ebx + linebuf - vars]
    call js_puts
jr_out:
    pop ebp
    pop edi
    pop esi
    ret

# ebx = vars. Rewrites menu_servers.js from the live table.
js_from_table:
    push esi
    push edi
    push ebp
    call js_open
    test eax, eax
    jz jft_out
    mov byte ptr [ebx + js_menu - vars], 0
    mov ebp, eax
    mov [ebx + js_out - vars], eax
    call fav_load
    mov al, 1
    call js_banner
    xor esi, esi
jft_loop:
    cmp esi, [ebx + count - vars]
    jge jft_tail
    push esi
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + tab - vars]
    mov ebp, [ebx + js_out - vars]
    call js_row
    pop esi
    inc esi
    jmp jft_loop
jft_tail:
    mov ebp, [ebx + js_out - vars]
    call fav_emit_missing
    lea_va esi, s_js_tail
    call js_puts
    push dword ptr [ebx + js_out - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_out - vars], 0
jft_out:
    pop ebp
    pop edi
    pop esi
    ret

# esi = one SBX2 disk record. Fills rowtmp. Preserves esi, edi, ebp.
disk_to_row:
    push esi
    push edi
    push ebp
    mov ebp, esi
    lea edi, [ebx + rowtmp - vars]
    xor eax, eax
dtr_z:
    mov byte ptr [edi + eax], 0
    inc eax
    cmp eax, ESIZE
    jb dtr_z
    mov eax, [ebp]
    mov [edi + O_IP], eax
    mov ax, [ebp + 4]
    mov [edi + O_CPORT], ax
    mov eax, [ebp + 8]
    mov [edi + O_PING], eax
    mov eax, [ebp + 12]
    mov [edi + O_PLAYERS], eax
    mov eax, [ebp + 16]
    mov [edi + O_MAXP], eax
    mov al, [ebp + 26]
    mov [edi + O_MOD], al
    lea esi, [ebp + 28]
    lea edi, [ebx + rowtmp + O_NAME - vars]
    mov ecx, 64
    call copy_cap
    lea esi, [ebp + 92]
    lea edi, [ebx + rowtmp + O_MAP - vars]
    mov ecx, 32
    call copy_cap
    lea esi, [ebp + 192]
    lea edi, [ebx + rowtmp + O_MODE - vars]
    mov ecx, 32
    call copy_cap
    pop ebp
    pop edi
    pop esi
    ret

# ebx = vars. Reads the cache file and writes menu_servers.js.
# Does not touch the browser table. eax = 1 when the file was written.
js_from_file:
    push esi
    push edi
    push ebp
    lea esi, [ebx + s_txt - vars]
    call build_path
    test eax, eax
    jz jff_fail
    push 0
    push 0x80
    push 3
    push 0
    push 3
    push 0x80000000
    lea eax, [ebx + pathbuf - vars]
    push eax
    call_iat IAT_CREATE
    cmp eax, -1
    je jff_fail
    mov [ebx + js_in - vars], eax
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push 8
    lea eax, [ebx + scratch - vars]
    push eax
    push dword ptr [ebx + js_in - vars]
    call_iat IAT_READ
    test eax, eax
    jz jff_close
    cmp dword ptr [ebx + nread - vars], 8
    jne jff_close
    cmp dword ptr [ebx + scratch - vars], 0x32584253
    jne jff_close
    mov eax, [ebx + scratch + 4 - vars]
    cmp eax, MAXN
    ja jff_close
    mov [ebx + js_n - vars], eax
    call js_open
    test eax, eax
    jz jff_close
    mov [ebx + js_out - vars], eax
    mov ebp, eax
    call fav_load
    mov al, 1
    call js_banner
    mov dword ptr [ebx + js_i - vars], 0
jff_rec:
    mov eax, [ebx + js_i - vars]
    cmp eax, [ebx + js_n - vars]
    jge jff_tail
    mov dword ptr [ebx + nread - vars], 0
    push 0
    lea eax, [ebx + nread - vars]
    push eax
    push 224
    lea eax, [ebx + scratch - vars]
    push eax
    push dword ptr [ebx + js_in - vars]
    call_iat IAT_READ
    test eax, eax
    jz jff_tail
    cmp dword ptr [ebx + nread - vars], 224
    jne jff_tail
    lea esi, [ebx + scratch - vars]
    call disk_to_row
    lea edi, [ebx + rowtmp - vars]
    mov ebp, [ebx + js_out - vars]
    call js_row
    inc dword ptr [ebx + js_i - vars]
    jmp jff_rec
jff_tail:
    mov ebp, [ebx + js_out - vars]
    test ebp, ebp
    jz jff_close
    call fav_emit_missing
    lea_va esi, s_js_tail
    call js_puts
    push dword ptr [ebx + js_out - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_out - vars], 0
    push dword ptr [ebx + js_in - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_in - vars], 0
    mov eax, 1
    jmp jff_out
jff_close:
    push dword ptr [ebx + js_in - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_in - vars], 0
jff_fail:
    xor eax, eax
jff_out:
    pop ebp
    pop edi
    pop esi
    ret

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

# ebp = file handle, ebx = vars, al = 1 when the launch query has finished.
# Writes the live-session marker in front of the server array. A file from
# the previous launch has no marker, and the page leaves those rows undrawn.
# Preserves ebx, esi, edi, ebp.
js_banner:
    push esi
    push eax
    lea_va esi, s_js_live
    call js_puts
    pop eax
    test al, al
    jz jb_zero
    lea_va esi, s_js_one
    jmp jb_put
jb_zero:
    lea_va esi, s_js_zero
jb_put:
    call js_puts
    lea_va esi, s_js_head
    call js_puts
    pop esi
    ret

# ebx = vars. Rewrites menu_servers.js from the menu table, not the browser
# table. mq_done selects the finished marker. While a refresh is waiting
# the finished marker stays clear, and every saved row is still written.
# Preserves ebx, esi, edi, ebp.
menu_flush:
    push esi
    push edi
    push ebp
    call js_open
    test eax, eax
    jz mfu_out
    mov byte ptr [ebx + js_menu - vars], 1
    mov ebp, eax
    mov [ebx + js_out - vars], eax
    mov al, [ebx + mq_done - vars]
    cmp byte ptr [ebx + mq_pend - vars], 0
    je mfu_banner
    xor al, al
mfu_banner:
    call js_banner
    xor esi, esi
mfu_loop:
    cmp esi, [ebx + mcount - vars]
    jge mfu_tail
    push esi
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    mov ebp, [ebx + js_out - vars]
    call js_row
    pop esi
    inc esi
    jmp mfu_loop
mfu_tail:
    mov ebp, [ebx + js_out - vars]
    lea_va esi, s_js_tail
    call js_puts
    push dword ptr [ebx + js_out - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_out - vars], 0
mfu_out:
    pop ebp
    pop edi
    pop esi
    ret

# eax = matchmaking vtable, ecx = interface. eax = 0 when Steam is not up.
# Preserves ebx, esi, edi, ebp.
steam_iface:
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz si_no
    mov ecx, [eax + 0x1c]
    test ecx, ecx
    jz si_no
    mov eax, [ecx]
    ret
si_no:
    xor eax, eax
    ret

# Release the menu list request and any rules query. A callback still on
# the stack only marks the release; its outermost return performs it.
# ebx = vars. Preserves ebx, esi, edi, ebp.
menu_release:
    push esi
    push edi
    cmp byte ptr [ebx + mq_depth - vars], 0
    je mr_now
    mov byte ptr [ebx + mq_rel - vars], 1
    jmp mr_out
mr_now:
    cmp dword ptr [ebx + mq_handle - vars], 0
    je mr_rules
    call steam_iface
    test eax, eax
    jz mr_clear
    push dword ptr [ebx + mq_handle - vars]
    call dword ptr [eax + 0x18]
mr_clear:
    mov dword ptr [ebx + mq_handle - vars], 0
mr_rules:
    cmp dword ptr [ebx + mq_query - vars], -1
    je mr_out
    call steam_iface
    test eax, eax
    jz mr_qclear
    push dword ptr [ebx + mq_query - vars]
    call dword ptr [eax + 0x40]
mr_qclear:
    mov dword ptr [ebx + mq_query - vars], -1
mr_out:
    pop edi
    pop esi
    ret

# The browser is about to send its own master request. Drop the menu
# request first. A refresh still waiting is put back to the list published
# before it started, so a half-merged table is not what the page keeps. A
# first load that has not finished is published as-is, so the page does not
# stay on "Checking servers." Preserves ebx, esi, edi, ebp, and ecx.
menu_cancel:
    push ebx
    push esi
    push edi
    push ebp
    push ecx
    call base
    mov ebx, eax
    mov byte ptr [ebx + mq_stop - vars], 1
    mov al, [ebx + mq_pend - vars]
    mov byte ptr [ebx + mq_pend - vars], 0
    call menu_release
    test al, al
    jz mc_idle
    call menu_restore
    call menu_flush
    jmp mc_out
mc_idle:
    cmp byte ptr [ebx + js_once - vars], 0
    je mc_out
    cmp byte ptr [ebx + mq_done - vars], 0
    jne mc_out
    mov byte ptr [ebx + mq_done - vars], 1
    mov byte ptr [ebx + mq_listed - vars], 1
    call menu_flush
mc_out:
    pop ecx
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# eax = ip, dx = port. esi = index, edi = row. esi = -1 when absent.
# Preserves ebx, ebp.
menu_lookup:
    push ebp
    xor esi, esi
mlu_loop:
    cmp esi, [ebx + mcount - vars]
    jge mlu_none
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    cmp eax, [edi + O_IP]
    jne mlu_next
    cmp dx, [edi + O_CPORT]
    je mlu_out
mlu_next:
    inc esi
    jmp mlu_loop
mlu_none:
    mov esi, -1
mlu_out:
    pop ebp
    ret

# esi = index to drop. ebx = vars. Preserves ebx, ebp.
menu_remove:
    push esi
    push edi
    dec dword ptr [ebx + mcount - vars]
    cmp esi, [ebx + mcount - vars]
    je mrm_out
    imul eax, [ebx + mcount - vars], ESIZE
    lea esi, [ebx + eax + mtab - vars]
    imul eax, [esp + 4], ESIZE
    lea edi, [ebx + eax + mtab - vars]
    mov ecx, ESIZE
    cld
    rep movsb
mrm_out:
    pop edi
    pop esi
    ret

# eax = matchmaking vtable, ecx = interface. eax = 0 when Steam is not up.
# Preserves ebx, esi, edi, ebp.
mm_iface:
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz mi_no
    mov ecx, [eax + 0x10]
    test ecx, ecx
    jz mi_no
    mov eax, [ecx]
    ret
mi_no:
    xor eax, eax
    ret

# Read Steam favorites (flag bit 0) into ftab. History rows are skipped.
# ebx = vars. Preserves ebx, esi, edi, ebp.
fav_load:
    push esi
    push edi
    push ebp
    mov dword ptr [ebx + fcount - vars], 0
    call mm_iface
    test eax, eax
    jz fl_out
    call dword ptr [eax]
    mov esi, eax
    xor edi, edi
fl_loop:
    cmp edi, esi
    jge fl_out
    cmp dword ptr [ebx + fcount - vars], FMAX
    jge fl_out
    mov dword ptr [ebx + fav_app - vars], 0
    mov dword ptr [ebx + fav_ip - vars], 0
    mov dword ptr [ebx + fav_cport - vars], 0
    mov dword ptr [ebx + fav_flags - vars], 0
    mov dword ptr [ebx + fav_time - vars], 0
    lea_va eax, fav_time
    push eax
    lea_va eax, fav_flags
    push eax
    lea_va eax, fav_qport
    push eax
    lea_va eax, fav_cport
    push eax
    lea_va eax, fav_ip
    push eax
    lea_va eax, fav_app
    push eax
    push edi
    call mm_iface
    test eax, eax
    jz fl_out
    call dword ptr [eax + 4]
    test eax, eax
    jz fl_next
    test byte ptr [ebx + fav_flags - vars], 1
    jz fl_next
    mov eax, [ebx + fcount - vars]
    imul ecx, eax, FSIZE
    lea ecx, [ebx + ecx + ftab - vars]
    mov eax, [ebx + fav_ip - vars]
    mov [ecx], eax
    mov ax, [ebx + fav_cport - vars]
    mov [ecx + 4], ax
    mov ax, [ebx + fav_qport - vars]
    mov [ecx + 6], ax
    mov eax, [ebx + fav_app - vars]
    mov [ecx + 8], eax
    inc dword ptr [ebx + fcount - vars]
fl_next:
    inc edi
    jmp fl_loop
fl_out:
    pop ebp
    pop edi
    pop esi
    ret

# eax = ip, dx = connection port. esi = index, edi = ftab row.
# esi = -1 when absent. Preserves ebx, ebp.
fav_find:
    push ebp
    xor esi, esi
ff_loop:
    cmp esi, [ebx + fcount - vars]
    jge ff_none
    imul edi, esi, FSIZE
    lea edi, [ebx + edi + ftab - vars]
    cmp eax, [edi]
    jne ff_next
    cmp dx, [edi + 4]
    je ff_out
ff_next:
    inc esi
    jmp ff_loop
ff_none:
    mov esi, -1
ff_out:
    pop ebp
    ret

# eax = ip, dx = connection port. eax = 1 when that server is a favorite.
# Preserves ebx, esi, edi, ebp.
fav_has:
    push esi
    push edi
    call fav_find
    cmp esi, -1
    je favh_no
    mov eax, 1
    jmp favh_out
favh_no:
    xor eax, eax
favh_out:
    pop edi
    pop esi
    ret

# esi = menu or browser row. eax = 1 when it is a favorite.
# Preserves ebx, esi, edi, ebp.
row_fav:
    push esi
    push edi
    push edx
    mov eax, [esi + O_IP]
    movzx edx, word ptr [esi + O_CPORT]
    call fav_has
    pop edx
    pop edi
    pop esi
    ret

# One empty menu row for a favorite Steam has not described yet.
# edi = ftab row. ebx = vars. Preserves ebx, ebp.
fav_insert:
    push esi
    push edi
    cmp dword ptr [ebx + mcount - vars], MMAX
    jge fin_out
    mov esi, [ebx + mcount - vars]
    imul eax, esi, ESIZE
    lea edx, [ebx + eax + mtab - vars]
    push edi
    mov edi, edx
    xor eax, eax
    mov ecx, ESIZE
    cld
    rep stosb
    pop edi
    mov eax, [edi]
    mov [edx + O_IP], eax
    mov ax, [edi + 4]
    mov [edx + O_CPORT], ax
    mov ax, [edi + 6]
    mov [edx + O_QPORT], ax
    inc dword ptr [ebx + mcount - vars]
fin_out:
    pop edi
    pop esi
    ret

# Put every favorite into the menu table. An address already there is left
# alone. ebx = vars. Preserves ebx, esi, edi, ebp.
fav_seed:
    push esi
    push edi
    push ebp
    xor ebp, ebp
fs_loop:
    cmp ebp, [ebx + fcount - vars]
    jge fs_out
    imul eax, ebp, FSIZE
    lea edi, [ebx + eax + ftab - vars]
    mov eax, [edi]
    movzx edx, word ptr [edi + 4]
    push edi
    call menu_lookup
    pop edi
    cmp esi, -1
    jne fs_next
    call fav_insert
fs_next:
    inc ebp
    jmp fs_loop
fs_out:
    pop ebp
    pop edi
    pop esi
    ret

# Favorites that the browser table does not contain still go on the page.
# ebp = file handle. ebx = vars. Preserves ebx, ebp.
fav_emit_missing:
    push esi
    push edi
    push ebp
    xor esi, esi
fem_loop:
    cmp esi, [ebx + fcount - vars]
    jge fem_out
    imul edi, esi, FSIZE
    lea edi, [ebx + edi + ftab - vars]
    xor ecx, ecx
fem_scan:
    cmp ecx, [ebx + count - vars]
    jge fem_miss
    imul eax, ecx, ESIZE
    lea eax, [ebx + eax + tab - vars]
    mov edx, [edi]
    cmp edx, [eax + O_IP]
    jne fem_step
    mov dx, [edi + 4]
    cmp dx, [eax + O_CPORT]
    je fem_next
fem_step:
    inc ecx
    jmp fem_scan
fem_miss:
    push esi
    push edi
    lea edi, [ebx + rowtmp - vars]
    xor eax, eax
    mov ecx, ESIZE
    cld
    rep stosb
    pop edi
    mov eax, [edi]
    mov [ebx + rowtmp + O_IP - vars], eax
    mov ax, [edi + 4]
    mov [ebx + rowtmp + O_CPORT - vars], ax
    mov ax, [edi + 6]
    mov [ebx + rowtmp + O_QPORT - vars], ax
    push edi
    lea edi, [ebx + rowtmp - vars]
    mov ebp, [ebx + js_out - vars]
    call js_row
    pop edi
    pop esi
fem_next:
    inc esi
    jmp fem_loop
fem_out:
    pop ebp
    pop edi
    pop esi
    ret

# eax = ip, dx = connection port, bl = 1 to add or 0 to remove.
# Rewrites the menu file. Preserves ebx, esi, edi, ebp.
fav_apply:
    push esi
    push edi
    push ebp
    push eax
    movzx eax, dx
    push eax
    movzx eax, bl
    push eax
    call base
    mov ebx, eax
    pop eax
    mov [ebx + fav_cmd - vars], al
    pop eax
    mov [ebx + fav_hold_port - vars], eax
    pop eax
    mov [ebx + fav_hold_ip - vars], eax
    call fav_load
    cmp byte ptr [ebx + fav_cmd - vars], 0
    je fa_del
    mov eax, [ebx + fav_hold_ip - vars]
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    call menu_lookup
    movzx ecx, word ptr [ebx + fav_hold_port - vars]
    cmp esi, -1
    je fa_qok
    cmp word ptr [edi + O_QPORT], 0
    je fa_qok
    movzx ecx, word ptr [edi + O_QPORT]
fa_qok:
    push ecx
    call mm_iface
    pop edx
    test eax, eax
    jz fa_out
    push 0
    push 1
    push edx
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    push edx
    push dword ptr [ebx + fav_hold_ip - vars]
    push 0x366a0
    call dword ptr [eax + 8]
    jmp fa_reload
fa_del:
    mov eax, [ebx + fav_hold_ip - vars]
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    call fav_find
    cmp esi, -1
    je fa_reload
    call mm_iface
    test eax, eax
    jz fa_out
    push 1
    movzx edx, word ptr [edi + 6]
    push edx
    movzx edx, word ptr [edi + 4]
    push edx
    push dword ptr [edi]
    push dword ptr [edi + 8]
    call dword ptr [eax + 0xc]
fa_reload:
    call fav_load
    mov eax, [ebx + fav_hold_ip - vars]
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    call menu_lookup
    cmp byte ptr [ebx + fav_cmd - vars], 0
    je fa_drop
    cmp esi, -1
    jne fa_flush
    mov eax, [ebx + fav_hold_ip - vars]
    movzx edx, word ptr [ebx + fav_hold_port - vars]
    call fav_find
    cmp esi, -1
    je fa_flush
    call fav_insert
    jmp fa_flush
fa_drop:
    cmp esi, -1
    je fa_flush
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    cmp dword ptr [edi + O_PLAYERS], 0
    jg fa_flush
    call menu_remove
fa_flush:
    call menu_flush
fa_out:
    pop ebp
    pop edi
    pop esi
    ret

# Drop menu rows that are on the page only because they were favorites.
# ebx = vars. Preserves ebx, esi, edi, ebp.
fav_prune:
    push esi
    push edi
    push ebp
    mov esi, [ebx + mcount - vars]
fpr_loop:
    test esi, esi
    jz fpr_out
    dec esi
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    cmp dword ptr [edi + O_PLAYERS], 0
    jg fpr_loop
    mov eax, [edi + O_IP]
    movzx edx, word ptr [edi + O_CPORT]
    call fav_has
    test eax, eax
    jnz fpr_loop
    call menu_remove
    cmp esi, [ebx + mcount - vars]
    jae fpr_loop
    inc esi
    jmp fpr_loop
fpr_out:
    pop ebp
    pop edi
    pop esi
    ret

# Read Steam favorites again and rewrite the menu file from the menu table.
# The browser pool is not that list. A missing matchmaking interface leaves
# the old list alone. ebx = vars. Preserves ebx, esi, edi, ebp.
fav_sync:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + js_once - vars], 0
    je fsy_out
    call mm_iface
    test eax, eax
    jz fsy_out
    call fav_load
    call fav_prune
    call fav_seed
    call menu_flush
fsy_out:
    pop ebp
    pop edi
    pop esi
    ret

# The stats panel paints again. A gap since the previous paint means the
# menu was closed, so the favorite list is read once on the way back.
# ebx = vars. Preserves ebx, esi, edi, ebp.
fav_on_menu:
    push esi
    push edi
    push ebp
    call globals
    test eax, eax
    jz fom_out
    movss xmm0, dword ptr [eax + 0xc]
    cmp dword ptr [ebx + fav_menu_time - vars], 0
    je fom_mark
    movss xmm1, xmm0
    subss xmm1, dword ptr [ebx + fav_menu_time - vars]
    ucomiss xmm1, dword ptr [ebx + fav_gap - vars]
    jae fom_sync
    ucomiss xmm0, dword ptr [ebx + fav_menu_time - vars]
    jb fom_sync
fom_mark:
    movss dword ptr [ebx + fav_menu_time - vars], xmm0
    jmp fom_out
fom_sync:
    movss dword ptr [ebx + fav_menu_time - vars], xmm0
    call fav_sync
fom_out:
    pop ebp
    pop edi
    pop esi
    ret

# esi = "a.b.c.d:port" and a NUL. ecx = 1 on success, eax = ip, edx = port.
# Preserves ebx, esi, edi, ebp.
parse_addr:
    push ebx
    push esi
    push edi
    push ebp
    xor edi, edi
    mov bl, 4
pa_oct:
    xor eax, eax
pa_dig:
    mov cl, [esi]
    cmp cl, 0x30
    jb pa_sep
    cmp cl, 0x39
    ja pa_sep
    inc esi
    imul eax, eax, 10
    movzx ecx, cl
    sub ecx, 0x30
    add eax, ecx
    cmp eax, 255
    ja pa_bad
    jmp pa_dig
pa_sep:
    cmp bl, 1
    je pa_colon
    cmp cl, 0x2e
    jne pa_bad
    inc esi
    shl edi, 8
    or edi, eax
    dec bl
    jmp pa_oct
pa_colon:
    cmp cl, 0x3a
    jne pa_bad
    inc esi
    shl edi, 8
    or edi, eax
    xor eax, eax
pa_port:
    mov cl, [esi]
    cmp cl, 0x30
    jb pa_pend
    cmp cl, 0x39
    ja pa_pend
    inc esi
    imul eax, eax, 10
    movzx ecx, cl
    sub ecx, 0x30
    add eax, ecx
    cmp eax, 65535
    ja pa_bad
    jmp pa_port
pa_pend:
    test eax, eax
    jz pa_bad
    cmp byte ptr [esi], 0
    jne pa_bad
    mov edx, eax
    mov eax, edi
    mov ecx, 1
    jmp pa_out
pa_bad:
    xor ecx, ecx
pa_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# esi = url, edi = literal. eax = 1 and esi is past the literal on a match.
# Preserves ebx, edi, ebp.
url_prefix:
    push edi
    push ebx
up_loop:
    mov al, [edi]
    test al, al
    jz up_yes
    cmp al, [esi]
    jne up_no
    inc esi
    inc edi
    jmp up_loop
up_yes:
    mov eax, 1
    jmp up_out
up_no:
    xor eax, eax
up_out:
    pop ebx
    pop edi
    ret

# eax = 0 writes the running version. eax = 1 checks for an update.
# Preserves ebx, esi, edi, and ebp. The manifest URL and the public key
# are temporary. Replace patch/upd_embed.h before any real release.
upd_call:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, eax
    cld
    # imp is ten pointers at esp+16. mode and the spam table sit in front.
    sub esp, 56
    lea_va eax, IAT_LOADLIB
    mov eax, [eax]
    mov [esp + 16], eax
    lea_va eax, IAT_GETPROC
    mov eax, [eax]
    mov [esp + 20], eax
    lea_va eax, IAT_VALLOC
    mov eax, [eax]
    mov [esp + 24], eax
    lea_va eax, IAT_VFREE
    mov eax, [eax]
    mov [esp + 28], eax
    lea_va eax, IAT_GETMOD
    mov eax, [eax]
    mov [esp + 32], eax
    lea_va eax, IAT_MODNAME
    mov eax, [eax]
    mov [esp + 36], eax
    lea_va eax, IAT_CREATE
    mov eax, [eax]
    mov [esp + 40], eax
    lea_va eax, IAT_WRITE
    mov eax, [eax]
    mov [esp + 44], eax
    lea_va eax, IAT_CLOSE
    mov eax, [eax]
    mov [esp + 48], eax
    lea_va eax, IAT_READ
    mov eax, [eax]
    mov [esp + 52], eax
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

# The news panel is about to open a link. fav:// adds a Steam favorite and
# unfav:// removes one. favs:// reads the Steam list again. update:// checks
# the signed manifest. restart:// quits and asks Steam to launch the game
# again. filt://coop, filt://pvp, and filt://both remember the main-menu
# mode filter. All of them stay on the page unless the restart exits. Any
# other URL runs the original handler. thiscall, four arguments, ret 0x10.
.globl hook_url
hook_url:
    push ecx
    push esi
    push edi
    push ebx
    mov esi, [esp + 20]
    test esi, esi
    jz hu_orig
    lea_va edi, s_unfav
    call url_prefix
    test eax, eax
    jz hu_try
    mov bl, 0
    jmp hu_go
hu_try:
    mov esi, [esp + 20]
    lea_va edi, s_restart
    call url_prefix
    test eax, eax
    jz hu_upd
    call upd_restart_go
    jmp hu_done
hu_upd:
    mov esi, [esp + 20]
    lea_va edi, s_update
    call url_prefix
    test eax, eax
    jz hu_favs
    call upd_click
    jmp hu_done
hu_favs:
    mov esi, [esp + 20]
    lea_va edi, s_favs
    call url_prefix
    test eax, eax
    jz hu_filt
    call base
    mov ebx, eax
    call fav_sync
    jmp hu_done
hu_filt:
    mov esi, [esp + 20]
    lea_va edi, s_filt
    call url_prefix
    test eax, eax
    jz hu_reload
    call filt_apply
    jmp hu_done
hu_reload:
    mov esi, [esp + 20]
    lea_va edi, s_reload
    call url_prefix
    test eax, eax
    jz hu_fav
    call menu_refresh
    jmp hu_done
hu_fav:
    mov esi, [esp + 20]
    lea_va edi, s_fav
    call url_prefix
    test eax, eax
    jz hu_orig
    mov bl, 1
hu_go:
    call parse_addr
    test ecx, ecx
    jz hu_done
    call fav_apply
hu_done:
    pop ebx
    pop edi
    pop esi
    pop ecx
    xor al, al
    ret 0x10
hu_orig:
    pop ebx
    pop edi
    pop esi
    pop ecx
    push ebp
    mov ebp, esp
    sub esp, 0x10c
    jmp 0x10232799

# esi = gameserveritem. Records a server into the menu table. A server
# with no players is kept only when it is a Steam favorite. ebx = vars.
# Preserves ebx, esi, edi, ebp.
menu_note:
    push esi
    push edi
    push ebp
    mov ebp, esi
    mov eax, [ebp + 4]
    test eax, eax
    jz mn_out
    movzx edx, word ptr [ebp]
    test dx, dx
    jz mn_out
    push eax
    call menu_lookup
    pop eax
    lea_va ecx, spam_state
    push ecx
    push eax
    call spam_hit
    add esp, 8
    test eax, eax
    jnz mn_drop
    cmp dword ptr [ebp + 0x94], 0
    jg mn_keep
    push esi
    push edi
    movzx edx, word ptr [ebp]
    call fav_has
    pop edi
    pop esi
    test eax, eax
    jz mn_empty
mn_keep:
    cmp esi, -1
    jne mn_fill
    cmp dword ptr [ebx + mcount - vars], MMAX
    jge mn_out
    mov esi, [ebx + mcount - vars]
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    push edi
    xor eax, eax
mn_z:
    mov byte ptr [edi + eax], 0
    inc eax
    cmp eax, ESIZE
    jb mn_z
    pop edi
    inc dword ptr [ebx + mcount - vars]
mn_fill:
    mov ax, [ebp]
    mov [edi + O_CPORT], ax
    mov ax, [ebp + 2]
    mov [edi + O_QPORT], ax
    mov eax, [ebp + 4]
    mov [edi + O_IP], eax
    mov eax, [ebp + 8]
    mov [edi + O_PING], eax
    mov eax, [ebp + 0x94]
    mov [edi + O_PLAYERS], eax
    mov eax, [ebp + 0x98]
    mov [edi + O_MAXP], eax
    mov eax, [ebp + 0x9c]
    mov [edi + O_BOTS], eax
    mov al, [ebp + 0xa0]
    mov [edi + O_PASS], al
    push esi
    push edi
    lea esi, [ebp + 0xac]
    lea edi, [edi + O_NAME]
    mov ecx, 64
    call copy_cap
    pop edi
    push edi
    lea esi, [ebp + 0x2e]
    lea edi, [edi + O_MAP]
    mov ecx, 32
    call copy_cap
    pop edi
    pop esi
    push edi
    lea edi, [edi + O_MODE]
    mov ecx, ebp
    call grab_mode
    pop edi
    # A refresh publishes this row once the bit is set. The finish drops
    # rows that never got it. The first query never compacts on it.
    or dword ptr [edi + O_FLAGS], F_SEEN
    call menu_flush
    jmp mn_out
mn_empty:
mn_drop:
    cmp esi, -1
    je mn_out
    # A refresh still has the saved row. Deleting it here is what cleared
    # the page before the reply could confirm the server.
    cmp byte ptr [ebx + mq_pend - vars], 0
    jne mn_out
    call menu_remove
    call menu_flush
mn_out:
    pop ebp
    pop edi
    pop esi
    ret

# Copy one filter. esi = key, eax = value, edi = record. Preserves ebx, ebp.
menu_pair:
    push esi
    push edi
    push eax
    mov ecx, 255
    call copy_cap
    pop eax
    pop edi
    push edi
    lea edi, [edi + 0x100]
    mov esi, eax
    mov ecx, 255
    call copy_cap
    pop edi
    pop esi
    ret

# Fill the internet-list filters the browser still sends: dedicated, secure,
# and not an ignored match. The version tag is added when the game adds it.
# eax = filter count. ebx = vars. Preserves ebx, esi, edi, ebp.
menu_filters:
    push esi
    push edi
    push ebp
    lea edi, [ebx + mfilt - vars]
    xor eax, eax
    mov ecx, 512
    cld
    rep stosd
    lea edi, [ebx + mfilt - vars]
    lea_va esi, s_f_ded
    lea_va eax, s_f_one
    call menu_pair
    lea edi, [ebx + mfilt + 0x200 - vars]
    lea_va esi, s_f_sec
    lea_va eax, s_f_one
    call menu_pair
    lea edi, [ebx + mfilt + 0x400 - vars]
    lea_va esi, s_f_nor
    lea_va eax, s_f_ign
    call menu_pair
    mov ebp, 3
    lea_va ecx, 0x1072cfc8
    mov eax, [ecx]
    test eax, eax
    jz mfl_out
    call dword ptr [eax + 0x34]
    test eax, eax
    jz mfl_out
    lea_va ecx, 0x106d33b8
    mov ecx, [ecx]
    test ecx, ecx
    jz mfl_out
    mov eax, [ecx]
    test eax, eax
    jz mfl_out
    call dword ptr [eax + 0x19c]
    push eax
    lea edi, [ebx + mfilt + 0x600 - vars]
    lea_va esi, s_f_and
    mov ecx, 255
    call copy_cap
    lea edi, [ebx + mfilt + 0x700 - vars]
    mov byte ptr [edi], 0x76
    inc edi
    mov byte ptr [edi], 0x3a
    inc edi
    pop eax
    call js_utoa
    mov byte ptr [edi], 0
    mov ebp, 4
mfl_out:
    mov eax, ebp
    pop ebp
    pop edi
    pop esi
    ret

# One rules query for the next populated menu row. ebx = vars.
# Preserves ebx, esi, edi, ebp.
menu_rules_next:
    push esi
    push edi
    push ebp
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne mrn_out
mrn_loop:
    mov esi, [ebx + mq_i - vars]
    cmp esi, [ebx + mcount - vars]
    jge mrn_out
    inc dword ptr [ebx + mq_i - vars]
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    cmp word ptr [edi + O_QPORT], 0
    je mrn_loop
    call steam_iface
    test eax, eax
    jz mrn_out
    lea_va edx, rules_cb
    push edx
    movzx edx, word ptr [edi + O_QPORT]
    push edx
    push dword ptr [edi + O_IP]
    call dword ptr [eax + 0x3c]
    cmp eax, -1
    je mrn_loop
    mov [ebx + mq_query - vars], eax
    mov [ebx + mq_row - vars], esi
mrn_out:
    pop ebp
    pop edi
    pop esi
    ret

# esi = key, edi = literal. eax = 1 when equal. Preserves ebx, ebp.
menu_streq:
    push esi
    push edi
    push ebx
mst_loop:
    mov al, [esi]
    mov bl, [edi]
    cmp al, bl
    jne mst_no
    test al, al
    jz mst_yes
    inc esi
    inc edi
    jmp mst_loop
mst_yes:
    mov eax, 1
    jmp mst_out
mst_no:
    xor eax, eax
mst_out:
    pop ebx
    pop edi
    pop esi
    ret

# Outermost callback return applies a cancel that arrived mid-call.
# ebx = vars. Preserves ebx, esi, edi, ebp.
menu_depth_leave:
    dec byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_depth - vars], 0
    jne mdl_out
    cmp byte ptr [ebx + mq_rel - vars], 0
    je mdl_out
    mov byte ptr [ebx + mq_rel - vars], 0
    call menu_release
mdl_out:
    ret

# thiscall ServerResponded(hRequest, iServer). ret 8.
menu_responded:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    call base
    mov ebx, eax
    inc byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne mrd_leave
    mov eax, [ebp + 8]
    cmp dword ptr [ebx + mq_handle - vars], 0
    jne mrd_have
    cmp byte ptr [ebx + mq_starting - vars], 0
    je mrd_leave
    mov [ebx + mq_handle - vars], eax
mrd_have:
    cmp eax, [ebx + mq_handle - vars]
    jne mrd_leave
    cmp byte ptr [ebx + mq_listed - vars], 0
    jne mrd_leave
    call steam_iface
    test eax, eax
    jz mrd_leave
    push dword ptr [ebp + 12]
    push dword ptr [ebp + 8]
    call dword ptr [eax + 0x1c]
    test eax, eax
    jz mrd_leave
    mov esi, eax
    call menu_note
mrd_leave:
    call menu_depth_leave
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 8

# thiscall ServerFailedToRespond(hRequest, iServer). ret 8.
menu_failed:
    ret 8

# thiscall RefreshComplete(hRequest, response). ret 8.
menu_complete:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    call base
    mov ebx, eax
    inc byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne mcp_leave
    mov eax, [ebp + 8]
    cmp dword ptr [ebx + mq_handle - vars], 0
    jne mcp_have
    cmp byte ptr [ebx + mq_starting - vars], 0
    je mcp_leave
    mov [ebx + mq_handle - vars], eax
mcp_have:
    cmp eax, [ebx + mq_handle - vars]
    jne mcp_leave
    cmp byte ptr [ebx + mq_listed - vars], 0
    jne mcp_leave
    mov byte ptr [ebx + mq_listed - vars], 1
    mov byte ptr [ebx + mq_done - vars], 1
    cmp byte ptr [ebx + mq_pend - vars], 0
    je mcp_flush
    # A reply that confirmed none of the saved servers puts that list back.
    # A reply that confirmed one drops only the saved rows it did not include.
    mov byte ptr [ebx + mq_pend - vars], 0
    cmp dword ptr [ebx + mstage_n - vars], 0
    je mcp_pack
    call menu_kept
    test eax, eax
    jnz mcp_pack
    call menu_restore
    jmp mcp_flush
mcp_pack:
    call menu_compact_seen
mcp_flush:
    call menu_flush
    mov dword ptr [ebx + mq_i - vars], 0
    call menu_rules_next
mcp_leave:
    call menu_depth_leave
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 8

# thiscall RulesResponded(key, value). ret 8.
rules_responded:
    push ebp
    mov ebp, esp
    push ebx
    push esi
    push edi
    call base
    mov ebx, eax
    inc byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne rrs_leave
    mov esi, [ebx + mq_row - vars]
    cmp esi, [ebx + mcount - vars]
    jae rrs_leave
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    mov esi, [ebp + 8]
    push edi
    lea_va edi, s_mod
    call menu_streq
    pop edi
    test eax, eax
    jz rrs_mode
    mov esi, [ebp + 12]
    xor eax, eax
rrs_dig:
    mov dl, [esi]
    cmp dl, 0x30
    jb rrs_mod
    cmp dl, 0x39
    ja rrs_mod
    lea eax, [eax + eax * 4]
    add eax, eax
    movzx edx, dl
    sub edx, 0x30
    add eax, edx
    inc esi
    jmp rrs_dig
rrs_mod:
    test eax, eax
    setnz al
    mov [edi + O_MOD], al
    jmp rrs_leave
rrs_mode:
    cmp byte ptr [edi + O_MODE], 0
    jne rrs_leave
    mov esi, [ebp + 8]
    push edi
    lea_va edi, s_gmode
    call menu_streq
    pop edi
    test eax, eax
    jz rrs_leave
    mov esi, [ebp + 12]
    push edi
    lea edi, [edi + O_MODE]
    mov ecx, 32
    call copy_cap
    pop edi
rrs_leave:
    call menu_depth_leave
    pop edi
    pop esi
    pop ebx
    pop ebp
    ret 8

# A finished or failed rules query moves on to the next populated server.
rules_advance:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    inc byte ptr [ebx + mq_depth - vars]
    cmp byte ptr [ebx + mq_stop - vars], 0
    jne rad_leave
    cmp dword ptr [ebx + mq_query - vars], -1
    je rad_next
    call steam_iface
    test eax, eax
    jz rad_q
    push dword ptr [ebx + mq_query - vars]
    call dword ptr [eax + 0x40]
rad_q:
    mov dword ptr [ebx + mq_query - vars], -1
rad_next:
    call menu_flush
    call menu_rules_next
rad_leave:
    call menu_depth_leave
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# ebx = vars. eax = 1 when a server from the refresh snapshot is back in
# the menu table and this reply marked it. Preserves ebx, esi, edi, ebp.
menu_kept:
    push esi
    push edi
    push ebp
    xor ebp, ebp
mk_loop:
    cmp ebp, [ebx + mstage_n - vars]
    jge mk_no
    imul edi, ebp, ESIZE
    lea edi, [ebx + edi + mstage - vars]
    mov eax, [edi + O_IP]
    movzx edx, word ptr [edi + O_CPORT]
    call menu_lookup
    cmp esi, -1
    je mk_next
    test dword ptr [edi + O_FLAGS], F_SEEN
    jnz mk_yes
mk_next:
    inc ebp
    jmp mk_loop
mk_yes:
    mov eax, 1
    jmp mk_done
mk_no:
    xor eax, eax
mk_done:
    pop ebp
    pop edi
    pop esi
    ret

# ebx = vars. A refresh that kept at least one row drops the rows this
# answer did not include. No kept row leaves the previous table alone.
# Preserves ebx, esi, edi, ebp.
menu_compact_seen:
    push esi
    push edi
    push ebp
    xor esi, esi
mcs_any:
    cmp esi, [ebx + mcount - vars]
    jge mcs_out
    imul edi, esi, ESIZE
    test dword ptr [ebx + edi + mtab - vars + O_FLAGS], F_SEEN
    jnz mcs_pack
    inc esi
    jmp mcs_any
mcs_pack:
    xor esi, esi
    xor ebp, ebp
mcs_loop:
    cmp esi, [ebx + mcount - vars]
    jge mcs_done
    imul edi, esi, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    test dword ptr [edi + O_FLAGS], F_SEEN
    jz mcs_step
    cmp ebp, esi
    je mcs_held
    push esi
    mov esi, edi
    mov ecx, ESIZE
    imul eax, ebp, ESIZE
    lea edi, [ebx + eax + mtab - vars]
    cld
    rep movsb
    pop esi
mcs_held:
    imul edi, ebp, ESIZE
    lea edi, [ebx + edi + mtab - vars]
    and dword ptr [edi + O_FLAGS], 0xffffffef
    inc ebp
mcs_step:
    inc esi
    jmp mcs_loop
mcs_done:
    mov [ebx + mcount - vars], ebp
mcs_out:
    pop ebp
    pop edi
    pop esi
    ret

# ebx = vars. Copy the published menu table aside. A cancelled refresh
# copies it back. Preserves ebx, esi, edi, ebp.
menu_snap:
    push esi
    push edi
    push ecx
    mov eax, [ebx + mcount - vars]
    mov [ebx + mstage_n - vars], eax
    lea esi, [ebx + mtab - vars]
    lea edi, [ebx + mstage - vars]
    imul ecx, eax, ESIZE
    cld
    rep movsb
    pop ecx
    pop edi
    pop esi
    ret

# ebx = vars. Put the snapshot back over the menu table. Preserves
# ebx, esi, edi, ebp.
menu_restore:
    push esi
    push edi
    push ecx
    mov eax, [ebx + mstage_n - vars]
    mov [ebx + mcount - vars], eax
    lea esi, [ebx + mstage - vars]
    lea edi, [ebx + mtab - vars]
    imul ecx, eax, ESIZE
    cld
    rep movsb
    pop ecx
    pop edi
    pop esi
    ret

# ebx = vars. Publish an empty menu list without changing the table.
# menu_refresh does not call this. Preserves ebx, esi, edi, ebp.
menu_blank:
    push esi
    push edi
    push ebp
    call js_open
    test eax, eax
    jz mbk_out
    mov ebp, eax
    mov [ebx + js_out - vars], eax
    xor al, al
    call js_banner
    lea_va esi, s_js_tail
    call js_puts
    push dword ptr [ebx + js_out - vars]
    call_iat IAT_CLOSE
    mov dword ptr [ebx + js_out - vars], 0
mbk_out:
    pop ebp
    pop edi
    pop esi
    ret

# Ask Steam for the menu list again. Saved servers stay on the page. A reply
# that confirms one of them drops only the saved rows it did not include.
# A reply that confirms none of them, and a refused request, publish the
# previous list. Does not call menu_begin: that zeros the table and flushes
# it before Steam answers. Preserves ebx, esi, edi, ebp.
menu_refresh:
    push ebx
    push esi
    push edi
    push ebp
    call base
    mov ebx, eax
    cmp byte ptr [ebx + js_once - vars], 0
    je mrf_out
    cmp byte ptr [ebx + mq_depth - vars], 0
    jne mrf_out
    cmp byte ptr [ebx + mq_starting - vars], 0
    jne mrf_out
    cmp byte ptr [ebx + mq_pend - vars], 0
    jne mrf_out
    call menu_release
    mov byte ptr [ebx + mq_stop - vars], 0
    mov byte ptr [ebx + mq_listed - vars], 0
    call menu_snap
    xor esi, esi
mrf_clr:
    cmp esi, [ebx + mcount - vars]
    jge mrf_arm
    imul edi, esi, ESIZE
    and dword ptr [ebx + edi + mtab - vars + O_FLAGS], 0xffffffef
    inc esi
    jmp mrf_clr
mrf_arm:
    mov byte ptr [ebx + mq_pend - vars], 1
    call menu_filters
    mov esi, eax
    lea_va eax, mfilt
    mov [ebx + mfilt_base - vars], eax
    mov byte ptr [ebx + mq_starting - vars], 1
    call steam_iface
    test eax, eax
    jz mrf_fail
    lea_va edx, menu_cb
    push edx
    push esi
    lea edx, [ebx + mfilt_base - vars]
    push edx
    push 0x366a0
    call dword ptr [eax]
    mov byte ptr [ebx + mq_starting - vars], 0
    cmp dword ptr [ebx + mq_handle - vars], 0
    jne mrf_out
    test eax, eax
    jz mrf_fail
    mov [ebx + mq_handle - vars], eax
    jmp mrf_out
mrf_fail:
    mov byte ptr [ebx + mq_starting - vars], 0
    mov byte ptr [ebx + mq_pend - vars], 0
    mov byte ptr [ebx + mq_listed - vars], 1
    call menu_restore
    call menu_flush
mrf_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# First main-menu paint. One internet list, written to menu_servers.js as
# answers arrive. The browser table is not used. ebx = vars.
menu_begin:
    push esi
    push edi
    push ebp
    call steam_iface
    test eax, eax
    jz mb_out
    mov byte ptr [ebx + js_once - vars], 1
    mov byte ptr [ebx + mq_stop - vars], 0
    mov byte ptr [ebx + mq_done - vars], 0
    mov byte ptr [ebx + mq_listed - vars], 0
    mov byte ptr [ebx + mq_rel - vars], 0
    mov byte ptr [ebx + mq_depth - vars], 0
    mov byte ptr [ebx + mq_pend - vars], 0
    mov dword ptr [ebx + mcount - vars], 0
    mov dword ptr [ebx + mq_handle - vars], 0
    mov dword ptr [ebx + mq_query - vars], -1
    mov dword ptr [ebx + mq_i - vars], 0
    lea_va eax, menu_responded
    mov [ebx + menu_vtbl - vars], eax
    lea_va eax, menu_failed
    mov [ebx + menu_vtbl + 4 - vars], eax
    lea_va eax, menu_complete
    mov [ebx + menu_vtbl + 8 - vars], eax
    lea_va eax, menu_vtbl
    mov [ebx + menu_cb - vars], eax
    lea_va eax, rules_responded
    mov [ebx + rules_vtbl - vars], eax
    lea_va eax, rules_advance
    mov [ebx + rules_vtbl + 4 - vars], eax
    mov [ebx + rules_vtbl + 8 - vars], eax
    lea_va eax, rules_vtbl
    mov [ebx + rules_cb - vars], eax
    call fav_load
    call fav_seed
    call menu_filters
    mov esi, eax
    lea_va eax, mfilt
    mov [ebx + mfilt_base - vars], eax
    call menu_flush
    mov byte ptr [ebx + mq_starting - vars], 1
    call steam_iface
    test eax, eax
    jz mb_fail
    lea_va edx, menu_cb
    push edx
    push esi
    lea edx, [ebx + mfilt_base - vars]
    push edx
    push 0x366a0
    call dword ptr [eax]
    mov byte ptr [ebx + mq_starting - vars], 0
    cmp dword ptr [ebx + mq_handle - vars], 0
    jne mb_out
    test eax, eax
    jz mb_fail
    mov [ebx + mq_handle - vars], eax
    jmp mb_out
mb_fail:
    mov byte ptr [ebx + mq_starting - vars], 0
    mov byte ptr [ebx + mq_done - vars], 1
    mov byte ptr [ebx + mq_listed - vars], 1
    call menu_flush
mb_out:
    pop ebp
    pop edi
    pop esi
    ret

# Main-menu stats panel. The stock paint waits for the NWI summary and
# then draws that record, including the rank image on the menu model.
# That service answers 503, so the labels stay at the layout default.
# Steam totals fill the labels once byte +0x60 is set. Deaths, shots,
# munitions, and rank are not Steam stats. A missing NWI row must not
# write tier 0 into the rank image: that shows a black panel over the
# character. The update check runs on boot_worker. Doing it here stalls
# the frame on WinHTTP and the character never gets drawn. esi is the
# panel. The caller's edi is saved for the paint tail.
.globl hook_menu
hook_menu:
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
    cmp byte ptr [ebx + js_once - vars], 0
    jne hm_js_skip
    call menu_begin
hm_js_skip:
    # Coming back to this panel after a gap is the menu list opening again.
    call fav_on_menu
    pop ebx
    pop edx
    pop ecx
    pop eax
    cmp byte ptr [esi + 0x1b0], 0
    jne menu_later
    call nwi_lookup
    test eax, eax
    jnz menu_realrec
    lea_va eax, STATS_OBJ
    cmp byte ptr [eax + 0x60], 0
    je menu_wait
    # No NWI row yet. Paint the Steam totals and leave the menu model
    # alone. A zero tier makes that panel SetVisible over a black image.
    lea_va ecx, menu_real
    mov byte ptr [ecx], 0
    lea_va ecx, menu_pending
    mov byte ptr [ecx], 1
    push edi
    push ebx
    mov ebx, eax
    lea_va edi, menu_rec
    push edi
    xor eax, eax
    mov ecx, 24
    cld
    rep stosd
    pop edi
    # Descriptor index 2 is TotalKills. PvP is [obj+index*4+0x80].
    mov eax, [ebx + 0x88]
    mov [edi + 0x30], eax
    mov eax, [ebx + 0x168]
    mov [edi + 0x10], eax
    # Index 9 is TotalCaptures. The objectives label is that count.
    mov eax, [ebx + 0xa4]
    mov [edi + 0x2c], eax
    mov eax, [ebx + 0x184]
    mov [edi + 0x0c], eax
    pop ebx
    mov byte ptr [esi + 0x1b0], 1
    jmp 0x10226c6c
menu_realrec:
    mov edi, eax
    lea_va eax, STATS_OBJ
    cmp byte ptr [eax + 0x60], 0
    je menu_real_go
    mov ecx, [eax + 0x88]
    mov [edi + 0x30], ecx
    mov ecx, [eax + 0x168]
    mov [edi + 0x10], ecx
    mov ecx, [eax + 0xa4]
    mov [edi + 0x2c], ecx
    mov ecx, [eax + 0x184]
    mov [edi + 0x0c], ecx
menu_real_go:
    lea_va eax, menu_real
    mov byte ptr [eax], 1
    lea_va eax, menu_pending
    mov byte ptr [eax], 0
    push edi
    mov byte ptr [esi + 0x1b0], 1
    jmp 0x10226c6c
menu_later:
    lea_va eax, menu_pending
    cmp byte ptr [eax], 0
    je menu_wait
    cmp byte ptr [esi + 0x1b1], 0
    je menu_wait
    call nwi_lookup
    test eax, eax
    jz menu_wait
    lea_va ecx, menu_pending
    mov byte ptr [ecx], 0
    jmp menu_realrec
menu_wait:
    jmp 0x10226ee2

# eax = the cached NWI row, or 0. esi, ebx, and ebp stay. The steam id
# lands in the paint frame at [ebp-0x1c], which the tail does not use.
nwi_lookup:
    push ebx
    push esi
    lea_va eax, STEAM
    mov eax, [eax]
    test eax, eax
    jz ml_none
    mov ecx, [eax + 4]
    test ecx, ecx
    jz ml_none
    lea edx, [ebp - 0x1c]
    push edx
    mov eax, [ecx]
    call dword ptr [eax + 8]
    lea eax, [ebp - 0x1c]
    push eax
    lea_va ecx, STATS_TAB
    call 0x10279f80
    jmp ml_out
ml_none:
    xor eax, eax
ml_out:
    pop esi
    pop ebx
    ret

# The paint tail writes the row's tier into the rank image and then shows
# it. A stand-in row has tier 0, so that image stays hidden and the score
# upload is not sent. A real row runs the original six bytes.
.globl hook_model
hook_model:
    lea_va eax, menu_real
    cmp byte ptr [eax], 0
    je hm_skip
    mov edx, dword ptr [esi + 0x1a8]
    jmp 0x10226ea0
hm_skip:
    jmp 0x10226ed3

# Main-menu version label. Both paths meet with the ANSI text in the
# 64-byte buffer at [ebp-0x60]: PatchVersion, then " CL%i" when
# cl_mychangelist is set. The " CL%i" scratch is only 12 bytes, so the
# insfix tag is appended here, before that buffer is localized into
# LblVersion. A full buffer keeps its existing text and a trailing NUL.
.globl hook_version
hook_version:
    push esi
    push edi
    lea edi, [ebp - 0x60]
    mov ecx, 63
    xor eax, eax
    cld
    repne scasb
    jne ver_placed
    dec edi
ver_placed:
    lea eax, [ebp - 0x60 + 63]
    sub eax, edi
    jle ver_term
    lea_va esi, s_patchver
ver_copy:
    mov dl, [esi]
    test dl, dl
    jz ver_term
    mov [edi], dl
    inc esi
    inc edi
    dec eax
    jnz ver_copy
ver_term:
    mov byte ptr [edi], 0
    pop edi
    pop esi
    lea_va ecx, 0x1075bd58
    mov ecx, [ecx]
    jmp 0x1020a683

# thiscall. ecx = playlist. Returns require_maxplayers_max. The players
# filter uses that when the playlist leaves max unset. Push stores 32, which
# hides a 48-player server. Only that 32 becomes 48. A missing key stays 49.
.globl hook_maxplayers
hook_maxplayers:
    push ebx
    push esi
    push edi
    push ebp
    mov eax, [ecx + 0x29c]
    test eax, eax
    jz hm_def
    mov ecx, eax
    push 0x31
    lea_va eax, s_reqmax
    push eax
    call KV_INT
    cmp eax, 32
    jne hm_out
    mov eax, 48
    jmp hm_out
hm_def:
    mov eax, 49
hm_out:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

# esi = text, edi = literal. eax = 1 when the text is exactly the literal.
# Preserves ebx, esi, edi, ebp.
filt_exact:
    push esi
    call url_prefix
    test eax, eax
    jz fe_no
    cmp byte ptr [esi], 0
    jne fe_no
    mov eax, 1
    jmp fe_out
fe_no:
    xor eax, eax
fe_out:
    pop esi
    ret

# esi = remainder after filt://. Writes insurgency/html/menu_filter.js when
# the remainder is exactly coop, pvp, or both. Preserves ebx, esi, edi, ebp.
filt_apply:
    push ebx
    push esi
    push edi
    push ebp
    push esi
    call base
    mov ebx, eax
    pop esi
    lea_va edi, s_fcoop
    call filt_exact
    test eax, eax
    jz zf_pvp
    lea_va eax, s_filt_js_coop
    jmp zf_write
zf_pvp:
    lea_va edi, s_fpvp
    call filt_exact
    test eax, eax
    jz zf_both
    lea_va eax, s_filt_js_pvp
    jmp zf_write
zf_both:
    lea_va edi, s_fboth
    call filt_exact
    test eax, eax
    jz zf_done
    lea_va eax, s_filt_js_both
zf_write:
    push eax
    lea esi, [ebx + s_filtjs - vars]
    call build_path
    test eax, eax
    jz zf_drop
    call write_open
    test eax, eax
    jz zf_drop
    mov ebp, eax
    pop esi
    call js_puts
    push ebp
    call_iat IAT_CLOSE
    jmp zf_done
zf_drop:
    add esp, 4
zf_done:
    pop ebp
    pop edi
    pop esi
    pop ebx
    ret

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

# Options::OnCommand. BtnInsFix hides the settings body and shows the
# toggle. SpamOff and SpamOn set the marker. SpamToggle still flips it.
# Every other command shows that body again, hides the toggle, and runs
# the original. The body is a page cached on the UI manager, parented
# above Options, so the overlay cannot cover it. FindChild takes the
# name and a recurse byte. Both are thiscall and pop their own arguments.
# DialogListButton::OnKeyCodePressed cycles its choices and divides by
# the count. An empty list is a divide by zero. Return before that.
.globl hook_cycle
hook_cycle:
    mov eax, [ecx + 0x270]
    test eax, eax
    jz cy_empty
    push ebp
    mov ebp, esp
    xor eax, eax
    cmp dword ptr [ebp + 8], eax
    jmp 0x102157c8
cy_empty:
    ret 4

# GameSettings::OnCommand. SpamOff and SpamOn set the marker. SpamToggle
# still flips it. Every other command replays the stolen prologue and
# continues at push edi. The row lives on this page, so the command does
# not reach Options::OnCommand.
.globl hook_gs_cmd
hook_gs_cmd:
    push ebx
    push esi
    push edi
    push ebp
    mov ebp, [esp + 20]
    test ebp, ebp
    jz hg_pass
    lea_va eax, s_cmd_off
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz hg_off
    lea_va eax, s_cmd_on
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz hg_on
    lea_va eax, s_spam_cmd
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz hg_spam
hg_pass:
    pop ebp
    pop edi
    pop esi
    pop ebx
    push ebp
    mov ebp, esp
    sub esp, 0x10
    jmp 0x10211146
hg_off:
    xor edx, edx
    jmp hg_set
hg_on:
    mov edx, 1
hg_set:
    call opt_set
    jmp hg_done
hg_spam:
    call opt_flip
hg_done:
    pop ebp
    pop edi
    pop esi
    pop ebx
    xor eax, eax
    ret 4

# Read cfg/insfix_spam.cfg into spam_on. '0' is the only off. A missing
# file, a short read, or any other byte is on. The path is built on the
# stack. pathbuf belongs to the worker. Preserves ebx, esi, edi, ebp.
mark_read:
    push esi
    push edi
    push ebp
    mov ebp, esp
    sub esp, 1056
    push 520
    lea eax, [ebp - 1040]
    push eax
    push 0
    call_iat IAT_MODNAME
    test eax, eax
    jz mr_on
    # 520 wchars, and the suffix is 31 including the null.
    cmp eax, 489
    jae mr_on
    lea edi, [ebp - 1040]
    xor ecx, ecx
    xor edx, edx
mr_scan:
    cmp ecx, eax
    jae mr_cut
    cmp word ptr [edi + ecx * 2], 0x5c
    jne mr_sl2
    mov edx, ecx
mr_sl2:
    cmp word ptr [edi + ecx * 2], 0x2f
    jne mr_nx
    mov edx, ecx
mr_nx:
    inc ecx
    jmp mr_scan
mr_cut:
    inc edx
    lea edi, [edi + edx * 2]
    lea_va esi, s_mark
    mov ecx, 40
mr_app:
    mov ax, [esi]
    mov [edi], ax
    test ax, ax
    jz mr_open
    add esi, 2
    add edi, 2
    dec ecx
    jnz mr_app
    mov word ptr [edi], 0
mr_open:
    push 0
    push 0x80
    push 3
    push 0
    push 1
    push 0x80000000
    lea eax, [ebp - 1040]
    push eax
    call_iat IAT_CREATE
    cmp eax, -1
    je mr_on
    mov esi, eax
    mov dword ptr [ebp - 1044], 0
    mov byte ptr [ebp - 1048], 0
    push 0
    lea eax, [ebp - 1044]
    push eax
    push 1
    lea eax, [ebp - 1048]
    push eax
    push esi
    call_iat IAT_READ
    push esi
    call_iat IAT_CLOSE
    cmp dword ptr [ebp - 1044], 0
    je mr_on
    cmp byte ptr [ebp - 1048], 0x30
    jne mr_on
    xor edx, edx
    jmp mr_store
mr_on:
    mov edx, 1
mr_store:
    lea_va eax, spam_on
    mov dword ptr [eax], edx
    mov esp, ebp
    pop ebp
    pop edi
    pop esi
    ret

# GameSettings::ApplySchemeSettings, at the call that loads the footer.
# esi is still the page. That call's result is stored over esi, and the
# epilogue only pops the caller's saved esi, so the hook cannot run there.
# The res list is already filled and its first choice is Disable. Replay
# the stolen call and continue at mov ecx, eax.
.globl hook_gs_sync
hook_gs_sync:
    call mark_read
    push esi
    lea_va eax, s_spam_row
    push 1
    push eax
    mov ecx, [esp + 8]
    call FINDCHILD
    call opt_rows
    pop esi
    call 0x1020abb0
    jmp 0x1021107e

.globl hook_opt
hook_opt:
    push ebx
    push esi
    push edi
    push ebp
    mov ebx, ecx
    mov ebp, [esp + 20]
    test ebp, ebp
    jz ho_pass
    lea_va eax, s_btn_ins
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz ho_page
    lea_va eax, s_spam_cmd
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz ho_spam
    lea_va eax, s_cmd_off
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz ho_off
    lea_va eax, s_cmd_on
    push eax
    push ebp
    call STRCMP
    add esp, 8
    test eax, eax
    jz ho_on
    mov edx, 1
    call opt_page
    xor edx, edx
    call opt_apply
ho_pass:
    mov ecx, ebx
    pop ebp
    pop edi
    pop esi
    pop ebx
    push ebp
    mov ebp, esp
    push esi
    mov esi, ecx
    jmp 0x10225b86
ho_page:
    xor edx, edx
    call opt_page
    mov edx, 1
    call opt_apply
    jmp ho_done
ho_off:
    xor edx, edx
    jmp ho_set
ho_on:
    mov edx, 1
ho_set:
    call opt_set
    jmp ho_refresh
ho_spam:
    call opt_flip
ho_refresh:
    xor edx, edx
    call opt_page
    mov edx, 1
    call opt_apply
ho_done:
    pop ebp
    pop edi
    pop esi
    pop ebx
    xor eax, eax
    ret 4

# edx = 0 hides the five settings bodies, 1 shows them. Empty slots are
# handle -1 and resolve to no panel. Preserves ebx, esi, edi, ebp.
opt_page:
    push ebx
    push esi
    push edi
    mov edi, edx
    call UIGET
    test eax, eax
    jz op_out
    mov ebx, eax
    mov ecx, 1
    call opt_one
    mov ecx, 6
    call opt_one
    mov ecx, 7
    call opt_one
    mov ecx, 8
    call opt_one
    mov ecx, 0xc
    call opt_one
op_out:
    pop edi
    pop esi
    pop ebx
    ret

# ebx = UI manager, ecx = page id, edi = visible byte.
# Preserves ebx, esi, edi, ebp.
opt_one:
    add ecx, 0x68
    lea ecx, [ebx + ecx * 4]
    call PAGEGET
    test eax, eax
    jz oo_ret
    mov ecx, eax
    mov edx, edi
    call opt_both
oo_ret:
    ret

# edx = 1 shows the InsFix controls, 0 hides them. ebx = options panel.
# Preserves ebx, esi, edi, ebp.
opt_apply:
    push esi
    push edi
    mov edi, edx
    lea_va esi, s_if_cover
    call opt_child
    mov edx, edi
    call opt_vis
    lea_va esi, s_if_title
    call opt_child
    mov edx, edi
    call opt_vis
    lea_va esi, s_if_btn
    call opt_child
    push eax
    test edi, edi
    jz oa_btn
    call opt_rows
oa_btn:
    pop eax
    mov edx, edi
    call opt_vis
    # The row draws Off or On itself. These labels would sit beside it.
    lea_va esi, s_if_on
    call opt_child
    xor edx, edx
    call opt_vis
    lea_va esi, s_if_off
    call opt_child
    xor edx, edx
    call opt_vis
    pop edi
    pop esi
    ret

# ebx = panel, esi = name. eax = child or 0. Preserves ebx, esi, edi, ebp.
opt_child:
    push 1
    push esi
    mov ecx, ebx
    call FINDCHILD
    ret

# eax = panel, edx = visible byte. Preserves ebx, esi, edi, ebp.
opt_vis:
    test eax, eax
    jz ov_ret
    mov ecx, eax
    call opt_both
ov_ret:
    ret

# ecx = panel, edx = 0 or 1. Surface first, then the flag bit.
# Both are thiscall ret 4 and preserve ebx, esi, edi, ebp.
opt_both:
    push esi
    mov esi, ecx
    push edx
    push edx
    mov ecx, esi
    call SETDRAW
    mov ecx, esi
    push dword ptr [esp]
    call SETFLAG
    add esp, 4
    pop esi
    ret

# eax = the Hide spam servers row, or 0. The first visit fills Off and On.
# Later visits only move the highlight to the saved choice. SETIDX does
# not see the command, so the matching index is stored at button+0x260
# and the row paints that label. Preserves ebx, esi, edi, ebp.
opt_rows:
    test eax, eax
    jz or_ret
    push ebx
    push esi
    push edi
    mov ebx, eax
    cmp dword ptr [ebx + 0x270], 0
    jne or_pick
    lea ecx, [ebx + 0x264]
    push 0
    call LISTADD
    mov esi, [ebx + 0x264]
    test esi, esi
    jz or_out
    lea_va eax, s_lab_off
    push eax
    mov ecx, esi
    call STRSET
    lea_va eax, s_cmd_off
    push eax
    lea ecx, [esi + 0x20]
    call STRSET
    lea ecx, [ebx + 0x264]
    push 1
    call LISTADD
    mov esi, [ebx + 0x264]
    test esi, esi
    jz or_out
    add esi, 0x34
    lea_va eax, s_lab_on
    push eax
    mov ecx, esi
    call STRSET
    lea_va eax, s_cmd_on
    push eax
    lea ecx, [esi + 0x20]
    call STRSET
or_pick:
    lea_va eax, s_cmd_off
    lea_va edx, spam_state
    cmp dword ptr [edx + spam_on - spam_state], 0
    je or_set
    lea_va eax, s_cmd_on
or_set:
    mov esi, eax
    push eax
    mov ecx, ebx
    call SETIDX
    mov eax, [ebx + 0x264]
    mov ecx, [ebx + 0x270]
    xor edi, edi
or_scan:
    test eax, eax
    jz or_out
    cmp edi, ecx
    jge or_out
    push eax
    push ecx
    imul ecx, edi, 0x34
    lea ecx, [eax + ecx + 0x20]
    call STRGET
    test eax, eax
    jz or_miss
    push eax
    push esi
    call STRCMP
    add esp, 8
    test eax, eax
    jz or_hit
or_miss:
    pop ecx
    pop eax
    inc edi
    jmp or_scan
or_hit:
    add esp, 8
    mov dword ptr [ebx + 0x260], edi
    mov ecx, ebx
    call ROWTEXT
or_out:
    pop edi
    pop esi
    pop ebx
or_ret:
    ret

# edx = 0 or 1. Writes that byte and, when turning on, fetches the list.
# A choice that is already current does neither. Preserves ebx, esi, edi.
opt_set:
    push ebx
    push edi
    call base
    mov ebx, eax
    lea_va edi, spam_state
    cmp dword ptr [edi + spam_on - spam_state], edx
    je st_out
    mov dword ptr [edi + spam_on - spam_state], edx
    call marker_save
    cmp dword ptr [edi + spam_on - spam_state], 0
    je st_out
    cmp byte ptr [ebx + spam_busy - vars], 0
    jne st_out
    mov byte ptr [ebx + spam_busy - vars], 1
    lea_va eax, spam_worker
    call upd_kick
    test eax, eax
    jnz st_out
    mov byte ptr [ebx + spam_busy - vars], 0
st_out:
    pop edi
    pop ebx
    ret

# Flip the in-memory flag, then the saved byte. Turning on fetches on
# a worker so the menu thread does not wait on the list. ebx and edi
# are restored.
opt_flip:
    push ebx
    push edi
    call base
    mov ebx, eax
    lea_va edi, spam_state
    xor dword ptr [edi + spam_on - spam_state], 1
    mov edx, [edi + spam_on - spam_state]
    call marker_save
    cmp dword ptr [edi + spam_on - spam_state], 0
    je of_out
    cmp byte ptr [ebx + spam_busy - vars], 0
    jne of_out
    mov byte ptr [ebx + spam_busy - vars], 1
    lea_va eax, spam_worker
    call upd_kick
    test eax, eax
    jnz of_out
    mov byte ptr [ebx + spam_busy - vars], 0
of_out:
    pop edi
    pop ebx
    ret

# edx = 0 or 1. ebx = vars. Write cfg/insfix_spam.cfg as the ASCII byte
# '0' or '1'. Preserves ebx, esi, edi, ebp. edx is not preserved.
marker_save:
    push esi
    push edi
    mov edi, edx
    lea esi, [ebx + s_mark - vars]
    call build_path
    test eax, eax
    jz mk_out
    call write_open
    test eax, eax
    jz mk_out
    mov esi, eax
    sub esp, 8
    mov eax, edi
    add al, 0x30
    mov byte ptr [esp], al
    mov dword ptr [esp + 4], 0
    push 0
    lea eax, [esp + 8]
    push eax
    push 1
    lea eax, [esp + 12]
    push eax
    push esi
    call_iat IAT_WRITE
    add esp, 8
    push esi
    call_iat IAT_CLOSE
mk_out:
    pop edi
    pop esi
    ret

.include "caption.s"

.section .data
.globl vars
vars:
state: .byte 0
loaded: .byte 0
spawned: .byte 0
dropped: .byte 0
logged: .byte 0
in_pump: .byte 0
in_spawn: .byte 0
cb_depth: .byte 0
did_hide: .byte 0
saw_row: .byte 0
saw_rules: .byte 0
# 1 while a master reply is still delivering rows. Sort must not touch
# panel text from inside that reply. prepare and RefreshComplete clear it.
in_list: .byte 0
inflight: .long 0
responded: .long 0
count: .long 0
qhead: .long 0
qtail: .long 0
mm: .long 0
list: .long 0
held1: .long 0
held2: .long 0
refreshing: .long 0
need_paint: .byte 0
want_auto: .byte 0
in_req: .byte 0
# 0 idle. 1 while this page's refresh is waiting on pings.
ping_gate: .byte 0
need_sort: .byte 0
# Arrival ordering is the only caller that sorts while state is 1.
sort_force: .byte 0
# rebuild_visible sets this when it leaves Steam's vector untouched.
arrival_kept: .byte 0
# 1 after this refresh has written the cache. Cleared when a rules reply
# learns a playlist, so the idle pump writes that result once.
did_save: .byte 0
# rebuild_visible skips layout_now while settle_fill is the caller.
no_lay: .byte 0
# hook_think has seen one curtime. The first tick of a frame pumps.
saw_tick: .byte 0
.balign 4
seen_time: .long 0
lay_time: .long 0
# 0.2 seconds. Arrival layout waits out this long between passes.
lay_gap: .long 0x3e4ccccd
# Last REQUEST curtime. full_ok stays 0 until that stamp exists.
full_time: .long 0
# 30 seconds between full master updates.
full_gap: .long 0x41f00000
# 3 seconds. A ping that does not return, and a rules query still in
# flight when a pass starts, wait this long.
ping_lim: .long 0x40400000
full_ok: .byte 0
# 1 when req_pl is the playlist name FILTERBUILD just sent.
req_scoped: .byte 0
.balign 4
req_pl: .space 64
ping_at: .long 0
ping_ent: .long 0
# List this pass is refreshing. 0 when idle.
pass_list: .long 0
# curtime when the current ping was sent.
ping_t0: .long 0
# curtime when the page was blanked.
pass_t0: .long 0
settled: .long 0
settle_try: .long 0
# hook_alloc borrows mm and list for the page that owns the reply.
reply_swap: .byte 0
# A rules reply learned a playlist. The next tick rebuilds the open tab.
need_list: .byte 0
# rebuild_visible does not sort while a rules reply is catching the tab up.
no_sort: .byte 0
.balign 4
saved_mm: .long 0
saved_list: .long 0
queue: .space 512 * 4
tab: .space 512 * ESIZE
s_sv: .asciz "sv_playlist"
s_log: .asciz "Server list is the saved copy (master server did not answer)\n"
s_tr_req: .asciz "request"
s_tr_row: .asciz "row"
s_tr_done: .asciz "complete"
s_tr_hide: .asciz "hide"
s_tr_rules: .asciz "rules"
s_game: .asciz "insurgency"
s_all: .asciz "nwi/all_default_coop"
s_conq: .asciz "nwi/conquer"
s_coop: .asciz "nwi/coop"
s_hard: .asciz "nwi/coop_hardcore"
s_elite: .asciz "nwi/coop_elite"
s_pvp: .asciz "nwi/all_pvp"
s_sus: .asciz "nwi/pvp_sustained"
s_tac: .asciz "nwi/pvp_tactical"
s_comp: .asciz "nwi/comp"
s_custom: .asciz "custom"
s_checkpoint: .asciz "checkpoint"
s_hunt: .asciz "hunt"
s_survival: .asciz "survival"
s_outpost: .asciz "outpost"
s_gconq: .asciz "conquer"
s_minp: .asciz "minplayers"
s_maxp: .asciz "maxplayers"
s_reqmax: .asciz "require_maxplayers_max"
s_modes: .asciz "modes"
s_excl: .asciz "modes_filter_exclusive"
s_pw: .asciz "show_passworded_servers"
s_official: .asciz "official"
s_mod: .asciz "mod_support"
s_pure0: .asciz "pure:0"
s_ping: .asciz "ping"
s_nm: .asciz "name"
s_pcount: .asciz "players_count"
s_gmode: .asciz "gamemode"
s_mapk: .asciz "map"
s_empty: .asciz ""
s_patchver:
.include "upd_label.inc"
s_txt:
    .short 0x69,0x6e,0x73,0x75,0x72,0x67,0x65,0x6e,0x63,0x79
    .short 0x5c,0x63,0x66,0x67,0x5c
    .short 0x73,0x65,0x72,0x76,0x65,0x72,0x62,0x72,0x6f,0x77,0x73,0x65,0x72
    .short 0x5f,0x63,0x61,0x63,0x68,0x65,0x2e,0x74,0x78,0x74,0
s_tmp:
    .short 0x69,0x6e,0x73,0x75,0x72,0x67,0x65,0x6e,0x63,0x79
    .short 0x5c,0x63,0x66,0x67,0x5c
    .short 0x73,0x65,0x72,0x76,0x65,0x72,0x62,0x72,0x6f,0x77,0x73,0x65,0x72
    .short 0x5f,0x63,0x61,0x63,0x68,0x65,0x2e,0x74,0x6d,0x70,0
s_trace:
    .short 0x69,0x6e,0x73,0x75,0x72,0x67,0x65,0x6e,0x63,0x79
    .short 0x5c,0x63,0x66,0x67,0x5c
    .short 0x73,0x65,0x72,0x76,0x65,0x72,0x62,0x72,0x6f,0x77,0x73,0x65,0x72
    .short 0x5f,0x74,0x72,0x61,0x63,0x65,0x2e,0x74,0x78,0x74,0
pathbuf: .space 1024
scratch: .space 256
nread: .long 0
.balign 4
# One menu record. Layout matches the summary the paint function reads.
menu_rec: .space 0x60
# One sort record per visible row: child index, name, ping, players, mode, map.
.balign 4
sortbuf: .space 512 * 24
# Status line scratch. post_line is the wchar buffer SetText copies.
.balign 4
post_busy: .byte 0
post_req: .byte 0
.balign 4
post_left: .long 0
post_right: .long 0
post_fmt: .long 0
post_a: .space 16
post_b: .space 16
post_line: .space 512
# Main-menu list export. js_once is set on the first menu paint.
.balign 4
js_in: .long 0
js_out: .long 0
js_n: .long 0
js_i: .long 0
js_once: .byte 0
# 1 when menu_servers.js was last written from the menu table.
js_menu: .byte 1
.balign 4
linebuf: .space 640
rowtmp: .space 252
s_js_head: .asciz "window.MENU_SERVERS=[\n"
s_js_tail: .asciz "];\n"
s_js:
    .short 0x69,0x6e,0x73,0x75,0x72,0x67,0x65,0x6e,0x63,0x79
    .short 0x5c,0x68,0x74,0x6d,0x6c,0x5c
    .short 0x6d,0x65,0x6e,0x75,0x5f,0x73,0x65,0x72,0x76,0x65,0x72,0x73
    .short 0x2e,0x6a,0x73,0
s_filtjs:
    .short 0x69,0x6e,0x73,0x75,0x72,0x67,0x65,0x6e,0x63,0x79
    .short 0x5c,0x68,0x74,0x6d,0x6c,0x5c
    .short 0x6d,0x65,0x6e,0x75,0x5f,0x66,0x69,0x6c,0x74,0x65,0x72
    .short 0x2e,0x6a,0x73,0
s_js_live: .asciz "window.MENU_LIVE=1;\nwindow.MENU_DONE="
s_js_zero: .asciz "0;\n"
s_js_one: .asciz "1;\n"
s_f_ded: .asciz "dedicated"
s_f_sec: .asciz "secure"
s_f_one: .asciz "1"
s_f_nor: .asciz "gametagsnor"
s_f_ign: .asciz "mm:ignore"
s_f_and: .asciz "gametagsand"
s_fav: .asciz "fav://"
s_unfav: .asciz "unfav://"
s_favs: .asciz "favs://"
s_filt: .asciz "filt://"
s_reload: .asciz "reload://"
s_fcoop: .asciz "coop"
s_fpvp: .asciz "pvp"
s_fboth: .asciz "both"
s_filt_js_coop: .asciz "window.MENU_FILTER=\"coop\";\n"
s_filt_js_pvp: .asciz "window.MENU_FILTER=\"pvp\";\n"
s_filt_js_both: .asciz "window.MENU_FILTER=\"both\";\n"
# Main-menu internet list. Separate from the browser table.
.balign 4
mfilt_base: .long 0
mq_handle: .long 0
mq_query: .long -1
mq_i: .long 0
mq_row: .long 0
mcount: .long 0
menu_vtbl: .long 0, 0, 0
menu_cb: .long 0
rules_vtbl: .long 0, 0, 0
rules_cb: .long 0
mq_done: .byte 0
mq_stop: .byte 0
mq_listed: .byte 0
mq_starting: .byte 0
mq_rel: .byte 0
mq_depth: .byte 0
# 1 while a menu refresh is waiting for a row it will keep.
mq_pend: .byte 0
.balign 4
mtab: .space MMAX * ESIZE
# Published menu table at the start of a refresh. Cancel copies it back.
mstage_n: .long 0
mstage: .space MMAX * ESIZE
mfilt: .space 0x800
.balign 4
fcount: .long 0
fav_app: .long 0
fav_ip: .long 0
fav_cport: .word 0
fav_qport: .word 0
.balign 4
fav_flags: .long 0
fav_time: .long 0
fav_hold_ip: .long 0
fav_hold_port: .long 0
fav_cmd: .byte 0
.balign 4
ftab: .space FMAX * FSIZE
.balign 4
fav_menu_time: .long 0
# One second. A shorter stall on the open menu does not re-read favorites.
fav_gap: .long 0x3f800000
# One status write per launch, then update:// may check again.
upd_boot: .byte 0
upd_busy: .byte 0
spam_busy: .byte 0
# 1 when the paint tail may write the rank image. A stand-in row leaves 0.
menu_real: .byte 0
# 1 after Steam totals were drawn with no NWI row. The next ready paint
# tries the cached row once the panel byte +0x1b1 is set.
menu_pending: .byte 0
# 0 retry, 1 engine sound start is hooked, 2 prologue mismatch or mprotect failed.
snd_ok: .byte 0
.balign 4
# Continuation when snd_ok is 1. Negative errno when mprotect failed.
snd_cont: .long 0
s_update: .asciz "update://"
s_flush: .asciz "FlushInstructionCache"
s_engw:
    .word 0x65, 0x6e, 0x67, 0x69, 0x6e, 0x65, 0x2e, 0x64, 0x6c, 0x6c, 0
s_restart: .asciz "restart://"
s_k32: .asciz "kernel32.dll"
s_thread: .asciz "CreateThread"
s_btn_ins: .asciz "BtnInsFix"
s_spam_cmd: .asciz "SpamToggle"
s_cmd_off: .asciz "SpamOff"
s_cmd_on: .asciz "SpamOn"
s_lab_off: .asciz "Off"
s_lab_on: .asciz "On"
s_if_cover: .asciz "InsFixCover"
s_if_title: .asciz "InsFixTitle"
s_if_btn: .asciz "InsFixSpam"
s_if_on: .asciz "InsFixOn"
s_if_off: .asciz "InsFixOff"
s_spam_row: .asciz "btnHideSpam"
# insurgency\cfg\insfix_spam.cfg
s_mark:
    .short 0x69,0x6e,0x73,0x75,0x72,0x67,0x65,0x6e,0x63,0x79
    .short 0x5c,0x63,0x66,0x67,0x5c
    .short 0x69,0x6e,0x73,0x66,0x69,0x78,0x5f,0x73,0x70,0x61,0x6d,0x2e,0x63,0x66,0x67,0
# struct spam_state. cur, n[2], ip[2][256], on. On until the boot read.
.balign 4
spam_state:
    .long 0
    .long 0
    .long 0
    .space 2048
spam_on:
    .long 1
spam_state_end:
