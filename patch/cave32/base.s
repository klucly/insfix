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
