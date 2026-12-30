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
.space 54  # Former playlist literals, now in browser.c. Keep later offsets stable.
s_pvp: .asciz "nwi/all_pvp"
.space 92  # Former playlist literals, now in browser.c. Keep later offsets stable.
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
track_revision: .long 0
clicked_revision: .long 0
upd_boot: .byte 0
upd_busy: .byte 0
spam_busy: .byte 0
# 1 when the paint tail may write the rank image. A stand-in row leaves 0.
menu_real: .byte 0
# 1 after Steam totals were drawn with no NWI row. The next ready paint
# tries the cached row once the panel byte +0x1b1 is set.
menu_pending: .byte 0
# 0 retry, 1 hooked, 2 skipped, 3 hooked but cache flush or protection restore failed.
snd_ok: .byte 0
.balign 4
# Continuation whenever the hook has been written (1 or 3).
snd_cont: .long 0
s_update: .asciz "update://"
s_flush: .asciz "FlushInstructionCache"
s_protect: .asciz "VirtualProtect"
.balign 2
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
s_track_row: .asciz "btnInsFixTrack"
s_release: .asciz "InsFixRelease"
s_preview: .asciz "InsFixPrerelease"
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

# Service launch flags are owned by the menu thread. Workers release busy
# bytes after all writes. Keep existing offsets above intact.
spam_started: .byte 0
repair_started: .byte 0
news_busy: .byte 0
.balign 4
.equ NEWS_SIZE, 440
news_pending: .space NEWS_SIZE
news_active: .space NEWS_SIZE
worker_kernel: .long 0
update_retry: .byte 0
spam_retry: .byte 0
repair_retry: .byte 0
news_retry: .byte 0
