/* Win32 side of the update check. The cave passes kernel32 import
   addresses already fixed up by the loader. MoveFileExW and WinHTTP are
   resolved here, so the DLL does not grow new imports.
   TEMPORARY: the public and dev servers are plain HTTP. GitHub is HTTPS
   (WINHTTP_FLAG_SECURE 0x00800000) and may redirect. HTTP redirects stay
   off. Do not point the test key at a host you do not control. */

#include "upd.h"

typedef void *(__attribute__((stdcall)) *pfn_LoadLibraryExA)(const char *, void *, unsigned);
typedef void *(__attribute__((stdcall)) *pfn_GetProcAddress)(void *, const char *);
typedef void *(__attribute__((stdcall)) *pfn_VirtualAlloc)(void *, unsigned, unsigned, unsigned);
typedef int (__attribute__((stdcall)) *pfn_VirtualFree)(void *, unsigned, unsigned);
typedef int (__attribute__((stdcall)) *pfn_GetModuleHandleExW)(unsigned, const void *, void **);
typedef unsigned (__attribute__((stdcall)) *pfn_GetModuleFileNameW)(void *, unsigned short *, unsigned);
typedef void *(__attribute__((stdcall)) *pfn_CreateFileW)(const unsigned short *, unsigned, unsigned,
                                                         void *, unsigned, unsigned, void *);
typedef int (__attribute__((stdcall)) *pfn_WriteFile)(void *, const void *, unsigned, unsigned *, void *);
typedef int (__attribute__((stdcall)) *pfn_CloseHandle)(void *);
typedef int (__attribute__((stdcall)) *pfn_ReadFile)(void *, void *, unsigned, unsigned *, void *);
typedef int (__attribute__((stdcall)) *pfn_CreateDirectoryW)(const unsigned short *, void *);
typedef int (__attribute__((stdcall)) *pfn_MoveFileExW)(const unsigned short *, const unsigned short *, unsigned);
typedef int (__attribute__((stdcall)) *pfn_DeleteFileW)(const unsigned short *);
typedef void *(__attribute__((stdcall)) *pfn_HttpOpen)(const unsigned short *, unsigned,
                                                      const unsigned short *, const unsigned short *, unsigned);
typedef void *(__attribute__((stdcall)) *pfn_HttpConnect)(void *, const unsigned short *, unsigned short, unsigned);
typedef void *(__attribute__((stdcall)) *pfn_HttpOpenReq)(void *, const unsigned short *, const unsigned short *,
                                                         const unsigned short *, const unsigned short *,
                                                         const unsigned short *, unsigned);
typedef int (__attribute__((stdcall)) *pfn_HttpSend)(void *, const unsigned short *, unsigned, void *,
                                                    unsigned, unsigned, unsigned);
typedef int (__attribute__((stdcall)) *pfn_HttpRecv)(void *, void *);
typedef int (__attribute__((stdcall)) *pfn_HttpAvail)(void *, unsigned *);
typedef int (__attribute__((stdcall)) *pfn_HttpRead)(void *, void *, unsigned, unsigned *);
typedef int (__attribute__((stdcall)) *pfn_HttpClose)(void *);
typedef int (__attribute__((stdcall)) *pfn_HttpTimeouts)(void *, int, int, int, int);
typedef int (__attribute__((stdcall)) *pfn_HttpOption)(void *, unsigned, void *, unsigned);
typedef int (__attribute__((stdcall)) *pfn_HttpHeaders)(void *, unsigned, const unsigned short *, void *,
                                                       unsigned *, unsigned *);

/* upd_call supplies these ten Win32 function pointers at esp + 16. */
struct upd_imp {
#define UPD_IMPORT(name, slot, offset) pfn_##name name;
#include "upd_imports.inc"
#undef UPD_IMPORT
    const unsigned *track_revision;
};

#define UPD_IMPORT(name, slot, offset) \
    _Static_assert(__builtin_offsetof(struct upd_imp, name) == offset, #name " offset");
#include "upd_imports.inc"
#undef UPD_IMPORT
_Static_assert(sizeof(void *) == 4 && sizeof(struct upd_imp) == 44 &&
               __builtin_offsetof(struct upd_imp, track_revision) == 40, "x86 import table");
_Static_assert(sizeof(struct spam_state) == 2064, "spam_state size");
_Static_assert(__builtin_offsetof(struct spam_state, cur) == 0, "cur offset");
_Static_assert(__builtin_offsetof(struct spam_state, n) == 4, "n offset");
_Static_assert(__builtin_offsetof(struct spam_state, ip) == 12, "ip offset");
_Static_assert(__builtin_offsetof(struct spam_state, on) == 2060, "on offset");

struct win_ctx {
    pfn_VirtualAlloc valloc;
    pfn_VirtualFree vfree;
    pfn_CreateFileW create;
    pfn_WriteFile write;
    pfn_CloseHandle close;
    pfn_ReadFile read;
    pfn_CreateDirectoryW mkdir;
    pfn_MoveFileExW move;
    pfn_DeleteFileW del;
    pfn_HttpOpen http_open;
    pfn_HttpConnect http_connect;
    pfn_HttpOpenReq http_req;
    pfn_HttpSend http_send;
    pfn_HttpRecv http_recv;
    pfn_HttpAvail http_avail;
    pfn_HttpRead http_read;
    pfn_HttpClose http_close;
    pfn_HttpTimeouts http_time;
    pfn_HttpOption http_opt;
    pfn_HttpHeaders http_hdr;
    pfn_LoadLibraryExA load;
    pfn_GetProcAddress proc;
    void *kernel;
};

enum {
    GENERIC_READ = 0x80000000u,
    GENERIC_WRITE = 0x40000000u,
    SHARE_ALL = 7u,
    CREATE_ALWAYS = 2u,
    OPEN_EXISTING = 3u,
    FILE_NORMAL = 0x80u,
    MOVE_REPLACE = 1u,
    MEM_COMMIT_RESERVE = 0x3000u,
    PAGE_READWRITE = 4u,
    MEM_RELEASE = 0x8000u,
    FROM_ADDRESS = 6u
};

_Static_assert(sizeof(struct news_source) == 440, "news slot size");
int __attribute__((cdecl)) upd_go(struct upd_imp *imp, int mode, struct spam_state *spam, struct news_source *news);

/* The DLL is DYNAMIC_BASE. An absolute address of this cave is not in
   the PE relocation table, so it is wrong whenever the image moves.
   This returns an address inside the loaded image. */
static const void *image_anchor(void) {
    const void *p;
    __asm__ __volatile__("call 1f\n\t1:\n\tpopl %0" : "=a"(p));
    return p;
}

static int w_nofetch(void *ctx, const char *url, unsigned char *dst, unsigned cap, unsigned *out) {
    (void)ctx;
    (void)url;
    (void)dst;
    (void)cap;
    (void)out;
    return -1;
}

static int bad_handle(void *h) {
    return !h || h == (void *)(int)-1;
}

static void *w_alloc(void *ctx, unsigned n) {
    struct win_ctx *w = (struct win_ctx *)ctx;
    if (!n) return 0;
    return w->valloc(0, n, MEM_COMMIT_RESERVE, PAGE_READWRITE);
}

static void w_release(void *ctx, void *p) {
    struct win_ctx *w = (struct win_ctx *)ctx;
    if (p) w->vfree(p, 0, MEM_RELEASE);
}

/* Create each parent of a file path. An existing directory is not an error. */
static void ensure_parents(struct win_ctx *w, const unsigned short *path) {
    unsigned short buf[520];
    unsigned n = 0;
    unsigned i;
    if (!w->mkdir || !path) return;
    while (path[n] && n + 1 < 520) {
        buf[n] = path[n];
        n++;
    }
    buf[n] = 0;
    for (i = 1; i < n; i++) {
        unsigned short c = buf[i];
        if (c != '\\' && c != '/') continue;
        buf[i] = 0;
        w->mkdir(buf, 0);
        buf[i] = c;
    }
}

static int w_write(void *ctx, const unsigned short *path, const void *data, unsigned n) {
    struct win_ctx *w = (struct win_ctx *)ctx;
    void *h;
    unsigned off = 0;
    int tried = 0;
again:
    h = w->create(path, GENERIC_WRITE, 1, 0, CREATE_ALWAYS, FILE_NORMAL, 0);
    if (bad_handle(h)) {
        if (tried) return -1;
        tried = 1;
        ensure_parents(w, path);
        goto again;
    }
    while (off < n) {
        unsigned chunk = 0;
        if (!w->write(h, (const unsigned char *)data + off, n - off, &chunk, 0) || chunk == 0) {
            w->close(h);
            w->del(path);
            return -1;
        }
        off += chunk;
    }
    w->close(h);
    return 0;
}

static int w_move(void *ctx, const unsigned short *from, const unsigned short *to) {
    struct win_ctx *w = (struct win_ctx *)ctx;
    if (!w->move(from, to, MOVE_REPLACE)) return -1;
    return 0;
}

static int w_delete(void *ctx, const unsigned short *path) {
    struct win_ctx *w = (struct win_ctx *)ctx;
    w->del(path);
    return 0;
}

static int w_read(void *ctx, const unsigned short *path, unsigned char *dst, unsigned cap, unsigned *out) {
    struct win_ctx *w = (struct win_ctx *)ctx;
    void *h;
    unsigned got = 0;
    unsigned extra = 0;
    unsigned char one = 0;
    if (!w->read || !dst || !out) return -1;
    h = w->create(path, GENERIC_READ, SHARE_ALL, 0, OPEN_EXISTING, FILE_NORMAL, 0);
    if (bad_handle(h)) return -1;
    while (got < cap) {
        unsigned chunk = 0;
        if (!w->read(h, dst + got, cap - got, &chunk, 0)) {
            w->close(h);
            return -1;
        }
        if (chunk == 0) break;
        got += chunk;
    }
    /* A file that does not fit is not a partial list. */
    if (!w->read(h, &one, 1, &extra, 0) || extra) {
        w->close(h);
        return -1;
    }
    w->close(h);
    *out = got;
    return 0;
}

/* State lives beside the game executable. Never accept a path from the UI
   or follow a junction into a different installation's preferences. */
typedef unsigned (__attribute__((stdcall)) *attrs_fn)(const unsigned short *);
typedef unsigned (__attribute__((stdcall)) *error_fn)(void);
typedef int (__attribute__((stdcall)) *flush_fn)(void *);
struct game_state {
    unsigned short path[520];
    unsigned n;
    attrs_fn attrs;
    error_fn error;
    flush_fn flush;
};

static unsigned short *at_root(struct game_state *s, const char *name) {
    unsigned i = s->n;
    while (*name) s->path[i++] = *name++;
    s->path[i] = 0;
    return s->path;
}

static int state_root(struct win_ctx *w, struct game_state *s) {
    void *k = w->kernel;
    if (!k) return -1;
    pfn_GetModuleFileNameW module = (pfn_GetModuleFileNameW)w->proc(k, "GetModuleFileNameW");
    s->attrs = (attrs_fn)w->proc(k, "GetFileAttributesW");
    s->error = (error_fn)w->proc(k, "GetLastError");
    s->flush = (flush_fn)w->proc(k, "FlushFileBuffers");
    if (!module || !s->attrs || !s->error || !s->flush) return -1;
    s->n = module(0, s->path, 520);
    if (!s->n || s->n >= 520) return -1;
    while (s->n && s->path[s->n-1] != '\\' && s->path[s->n-1] != '/') s->n--;
    /* All suffixes passed to at_root are fixed and shorter than 64. */
    if (!s->n || s->n > 520 - 64) return -1;
    unsigned attr = s->attrs(at_root(s, ".insfix"));
    return (attr & 0x410) == 0x10 ? 0 : -1;
}

static int plain_file(struct game_state *s, const char *name, int missing_ok) {
    unsigned attr = s->attrs(at_root(s, name));
    if (attr == ~0u) return missing_ok && s->error() == 2;
    return !(attr & 0x410);
}

static int w_state(void *ctx, int receipt, unsigned char *dst, unsigned cap, unsigned *out) {
    struct game_state s;
    if (state_root(ctx, &s) ||
        !plain_file(&s, receipt ? ".insfix\\installed" : ".insfix\\track", 0)) return -1;
    return w_read(ctx, s.path, dst, cap, out);
}

/* Exclusive sharing conflicts with the helper's open read/write lock handle.
   Do not wait for an updater on the menu thread. */
static void *state_lock(struct win_ctx *w, struct game_state *s) {
    if (!plain_file(s, ".insfix\\lock", 1)) return (void *)-1;
    return w->create(s->path, GENERIC_READ | GENERIC_WRITE, 0, 0, 4 /* OPEN_ALWAYS */,
                     FILE_NORMAL, 0);
}

/* Use a new file so an interrupted write or an existing linked temp file
   cannot corrupt the destination. Read back before the atomic move. */
static __attribute__((noinline)) int replace_checked(struct win_ctx *w, struct game_state *s,
        const char *tmp, const char *dst, const unsigned char *data, unsigned n, int replace) {
    unsigned short source[520];
    unsigned char buf[512];
    unsigned i, count, off = 0;
    if (!w->read || !plain_file(s, dst, 1)) return -1;
    /* The installation lock excludes other writers of our private temp. */
    if (!plain_file(s, tmp, 1)) return -1;
    w->del(s->path);
    for (i = 0; s->path[i]; i++) source[i] = s->path[i];
    source[i] = 0;
    void *file = w->create(source, GENERIC_WRITE, 0, 0, 1 /* CREATE_NEW */, FILE_NORMAL, 0);
    if (bad_handle(file)) return -1;
    int ok = w->write(file, data, n, &count, 0) && count == n && s->flush(file);
    w->close(file);
    if (!ok) goto fail;
    file = w->create(source, GENERIC_READ, 0, 0, OPEN_EXISTING, FILE_NORMAL, 0);
    if (bad_handle(file)) goto fail;
    while (off < n) {
        if (!w->read(file, buf, sizeof buf, &count, 0) || !count || count > n - off) goto bad;
        for (i = 0; i < count; i++) if (buf[i] != data[off++]) goto bad;
    }
    if (!w->read(file, buf, 1, &count, 0) || count) goto bad;
    w->close(file);
    if (w->move(source, at_root(s, dst), replace ? MOVE_REPLACE : 0)) return 0;
    goto fail;
bad:
    w->close(file);
fail:
    w->del(source);
    return -1;
}

/* Mode 6 reads the selection. Modes 7 and 8 explicitly set it. */
static __attribute__((noinline)) int w_track(struct win_ctx *w, int mode) {
    static const unsigned char preview[] = "prerelease\n", stable[] = "release\n";
    struct game_state s;
    unsigned char buf[16];
    unsigned n, i;
    if (mode == 6) {
        if (w_state(w, 0, buf, sizeof buf, &n) || n != sizeof preview - 1) return 0;
        for (i = 0; i < n; i++) if (buf[i] != preview[i]) return 0;
        return 1;
    }
    if (state_root(w, &s)) return -1;
    void *lock = state_lock(w, &s);
    if (bad_handle(lock)) return -1;
    /* The JSON is the commit marker. Never acknowledge a switch while
       an older request could still be consumed by the waiting process. */
    int cancelled = w->del(at_root(&s, "insurgency\\insfix-request.json"));
    if (!cancelled && s.error() != 2) {
        w->close(lock);
        return -1;
    }
    w->del(at_root(&s, "insurgency\\insfix-request.json.insig"));
    w->del(at_root(&s, "insurgency\\insfix-request.zip"));
    int rc = replace_checked(w, &s, ".insfix\\track.tmp", ".insfix\\track",
                            mode == 8 ? preview : stable,
                            mode == 8 ? sizeof preview - 1 : sizeof stable - 1, 1);
    /* Refresh Home if the request was cancelled but selection failed. */
    if (rc && cancelled) rc = -2;
    w->close(lock);
    return rc;
}

static void u_to_a(char *dst, unsigned v);

static __attribute__((noinline)) int w_start(void *ctx) {
    typedef unsigned (__attribute__((stdcall)) *get_pid_fn)(void);
    typedef int (__attribute__((stdcall)) *create_fn)(
        const unsigned short *, unsigned short *, void *, void *, int, unsigned,
        void *, const unsigned short *, void *, void *);
    struct win_ctx *w = ctx;
    void *kernel = w->kernel;
    static const char exe[] = "InsFix.exe";
    static const char args[] = "InsFix.exe update --request --wait ";
    unsigned short path[520], cmd[64];
    unsigned si[17] = {68};
    void *pi[4];
    unsigned n, i;
    char pid[16];
    if (!kernel) return -1;
    pfn_GetModuleFileNameW module = (pfn_GetModuleFileNameW)w->proc(kernel, "GetModuleFileNameW");
    get_pid_fn get_pid = (get_pid_fn)w->proc(kernel, "GetCurrentProcessId");
    create_fn create = (create_fn)w->proc(kernel, "CreateProcessW");
    error_fn error = (error_fn)w->proc(kernel, "GetLastError");
    if (!create || !get_pid || !module || !error) return -1;
    n = module(0, path, 520);
    if (!n || n >= 520) return -1;
    while (n && path[n-1] != '\\' && path[n-1] != '/') n--;
    if (!n || n + sizeof exe > 520) return -1;
    for (i = 0; i < sizeof exe; i++) path[n+i] = exe[i];
    u_to_a(pid, get_pid());
    for (n = 0; args[n]; n++) cmd[n] = args[n];
    for (i = 0; pid[i]; i++) cmd[n++] = pid[i];
    cmd[n] = 0;
    /* Explicit application path and a fixed argument list. CREATE_NO_WINDOW
       hides the console. Only errors need a dialog after the game exits. */
    if (!create(path, cmd, 0, 0, 0, 0x08000000u, 0, 0, si, pi)) {
        unsigned code = error();
        /* Only FILE_NOT_FOUND or BAD_EXE_FORMAT. Never replace a helper
           because of a sharing violation, permission error or policy. */
        return code == 2 ? 1 : code == 193 ? 2 : -1;
    }
    w->close(pi[0]);
    w->close(pi[1]);
    return 0;
}

static int w_launch(void *ctx, const unsigned char *image, unsigned n) {
    struct win_ctx *w = ctx;
    struct game_state s;
    if (!n) {
        int rc = w_start(w);
        return rc > 0 ? 1 : rc;
    }
    if (state_root(w, &s)) return -1;
    void *lock = state_lock(w, &s);
    if (bad_handle(lock)) return -1;
    if (s.attrs(at_root(&s, ".insfix\\pending")) != ~0u || s.error() != 2) {
        w->close(lock);
        return -1;
    }
    /* A manual repair may have succeeded while we verified the receipt. */
    int rc = w_start(w);
    if (rc > 0) {
        if (replace_checked(w, &s, ".insfix\\helper.tmp", "InsFix.exe", image, n, rc == 2))
            rc = -1;
        else rc = w_start(w);
    }
    w->close(lock);
    return rc;
}

static int w_fetch(void *ctx, const char *url, unsigned char *dst, unsigned cap, unsigned *out) {
    struct win_ctx *w = (struct win_ctx *)ctx;
    unsigned short host[128];
    unsigned short path[200];
    unsigned short agent[10];
    unsigned short verb[4];
    unsigned port = 0;
    unsigned got = 0;
    unsigned disable = 2; /* WINHTTP_DISABLE_REDIRECTS */
    unsigned flags = 0;
    int secure = 0;
    unsigned status = 0;
    unsigned slen = sizeof status;
    unsigned idx = 0;
    void *ses = 0;
    void *con = 0;
    void *req = 0;
    int i;
    static const char agent_a[] = "insfix";
    static const char verb_a[] = "GET";
    if (upd_split_url(url, host, path, &port, &secure) != 0) return -1;
    if (secure) flags = 0x00800000u; /* WINHTTP_FLAG_SECURE */
    for (i = 0; agent_a[i]; i++) agent[i] = (unsigned char)agent_a[i];
    agent[i] = 0;
    for (i = 0; verb_a[i]; i++) verb[i] = (unsigned char)verb_a[i];
    verb[i] = 0;
    /* Access type 1 is NO_PROXY. Flags 0: not WINHTTP_FLAG_SECURE. */
    ses = w->http_open(agent, 1, 0, 0, 0);
    if (!ses) return -1;
    w->http_time(ses, 5000, 5000, 15000, 15000);
    con = w->http_connect(ses, host, (unsigned short)port, 0);
    if (!con) goto fail;
    req = w->http_req(con, verb, path, 0, 0, 0, flags);
    if (!req) goto fail;
    w->http_time(req, 5000, 5000, 15000, 15000);
    /* Option 63 is WINHTTP_OPTION_DISABLE_FEATURE. HTTP stays put.
       GitHub release downloads redirect, so HTTPS is allowed to follow. */
    if (!secure) w->http_opt(req, 63, &disable, sizeof disable);
    if (!w->http_send(req, 0, 0, 0, 0, 0, 0)) goto fail;
    if (!w->http_recv(req, 0)) goto fail;
    /* 19 is WINHTTP_QUERY_STATUS_CODE. 0x20000000 asks for a number. */
    if (!w->http_hdr(req, 19u | 0x20000000u, 0, &status, &slen, &idx)) goto fail;
    if (status != 200) goto fail;
    for (;;) {
        unsigned avail = 0;
        unsigned nread = 0;
        if (!w->http_avail(req, &avail)) goto fail;
        if (avail == 0) break;
        if (got >= cap || avail > cap - got) goto fail;
        if (!w->http_read(req, dst + got, avail, &nread) || nread == 0) goto fail;
        got += nread;
    }
    *out = got;
    w->http_close(req);
    w->http_close(con);
    w->http_close(ses);
    return 0;
fail:
    if (req) w->http_close(req);
    if (con) w->http_close(con);
    if (ses) w->http_close(ses);
    return status == 404 ? 404 : -1;
}

static int load_http(struct win_ctx *ctx, pfn_LoadLibraryExA load, pfn_GetProcAddress proc) {
    void *wh = load("winhttp.dll", 0, 0);
    if (!wh) return -1;
    ctx->http_open = (pfn_HttpOpen)proc(wh, "WinHttpOpen");
    ctx->http_connect = (pfn_HttpConnect)proc(wh, "WinHttpConnect");
    ctx->http_req = (pfn_HttpOpenReq)proc(wh, "WinHttpOpenRequest");
    ctx->http_send = (pfn_HttpSend)proc(wh, "WinHttpSendRequest");
    ctx->http_recv = (pfn_HttpRecv)proc(wh, "WinHttpReceiveResponse");
    ctx->http_avail = (pfn_HttpAvail)proc(wh, "WinHttpQueryDataAvailable");
    ctx->http_read = (pfn_HttpRead)proc(wh, "WinHttpReadData");
    ctx->http_close = (pfn_HttpClose)proc(wh, "WinHttpCloseHandle");
    ctx->http_time = (pfn_HttpTimeouts)proc(wh, "WinHttpSetTimeouts");
    ctx->http_opt = (pfn_HttpOption)proc(wh, "WinHttpSetOption");
    ctx->http_hdr = (pfn_HttpHeaders)proc(wh, "WinHttpQueryHeaders");
    if (!ctx->http_open || !ctx->http_connect || !ctx->http_req || !ctx->http_send ||
        !ctx->http_recv || !ctx->http_avail || !ctx->http_read || !ctx->http_close ||
        !ctx->http_time || !ctx->http_opt || !ctx->http_hdr)
        return -1;
    return 0;
}

typedef int (__attribute__((stdcall)) *pfn_wsa_start)(unsigned short, void *);
typedef int (__attribute__((stdcall)) *pfn_wsa_cleanup)(void);
typedef unsigned (__attribute__((stdcall)) *pfn_ws_socket)(int, int, int);
typedef int (__attribute__((stdcall)) *pfn_ws_close)(unsigned);
typedef int (__attribute__((stdcall)) *pfn_ws_setopt)(unsigned, int, int, const void *, int);
typedef int (__attribute__((stdcall)) *pfn_ws_bind)(unsigned, const void *, int);
typedef int (__attribute__((stdcall)) *pfn_ws_sendto)(unsigned, const char *, int, int, const void *, int);
typedef int (__attribute__((stdcall)) *pfn_ws_recvfrom)(unsigned, char *, int, int, void *, int *);

/* Ask the LAN for one dev server. 0 writes http://host:port into url. */
static int w_discover(void *ctx, char *url, unsigned cap) {
    struct win_ctx *w = (struct win_ctx *)ctx;
    unsigned char wsa[512];
    unsigned char local[16];
    unsigned char dest[16];
    char buf[180];
    void *ws;
    pfn_wsa_start start;
    pfn_wsa_cleanup cleanup;
    pfn_ws_socket open_sock;
    pfn_ws_close close_sock;
    pfn_ws_setopt set_opt;
    pfn_ws_bind bind_sock;
    pfn_ws_sendto send_to;
    pfn_ws_recvfrom recv_from;
    unsigned sock = 0xffffffffu;
    unsigned timeout = 400;
    unsigned on = 1;
    int fromlen = 16;
    int n;
    int started = 0;
    unsigned i;
    if (!w || !w->load || !w->proc || !url || cap < 16) return 1;
    ws = w->load("ws2_32.dll", 0, 0);
    if (!ws) return 1;
    start = (pfn_wsa_start)w->proc(ws, "WSAStartup");
    cleanup = (pfn_wsa_cleanup)w->proc(ws, "WSACleanup");
    open_sock = (pfn_ws_socket)w->proc(ws, "socket");
    close_sock = (pfn_ws_close)w->proc(ws, "closesocket");
    set_opt = (pfn_ws_setopt)w->proc(ws, "setsockopt");
    bind_sock = (pfn_ws_bind)w->proc(ws, "bind");
    send_to = (pfn_ws_sendto)w->proc(ws, "sendto");
    recv_from = (pfn_ws_recvfrom)w->proc(ws, "recvfrom");
    if (!start || !cleanup || !open_sock || !close_sock || !set_opt || !bind_sock ||
        !send_to || !recv_from)
        return 1;
    for (i = 0; i < sizeof wsa; i++) wsa[i] = 0;
    if (start(0x0202, wsa) != 0) return 1;
    started = 1;
    sock = open_sock(2, 2, 17);
    if (sock == 0xffffffffu) goto done;
    if (set_opt(sock, 0xffff, 0x0020, &on, 4) != 0) goto done;
    if (set_opt(sock, 0xffff, 0x1006, &timeout, 4) != 0) goto done;
    for (i = 0; i < 16; i++) local[i] = 0;
    local[0] = 2;
    if (bind_sock(sock, local, 16) != 0) goto done;
    for (i = 0; i < 16; i++) dest[i] = 0;
    dest[0] = 2;
    dest[2] = 0x22;
    dest[3] = 0x3e; /* port 8766 */
    dest[4] = 255;
    dest[5] = 255;
    dest[6] = 255;
    dest[7] = 255;
    if (send_to(sock, "INSFIX?", 7, 0, dest, 16) != 7) goto done;
    n = recv_from(sock, buf, (int)sizeof buf - 1, 0, dest, &fromlen);
    if (n < 0 || upd_beacon(buf, (unsigned)n, url, cap) != 0) goto done;
    close_sock(sock);
    cleanup();
    return 0;
done:
    if (sock != 0xffffffffu) close_sock(sock);
    if (started) cleanup();
    return 1;
}

int upd_go(struct upd_imp *imp, int mode, struct spam_state *spam, struct news_source *news) {
    struct win_ctx ctx;
    struct upd_host host;
    unsigned short modpath[520];
    unsigned short game[520];
    pfn_LoadLibraryExA load;
    pfn_GetProcAddress proc;
    pfn_GetModuleHandleExW getmod;
    pfn_GetModuleFileNameW modname;
    void *k32;
    void *mod = 0;
    unsigned n;
    unsigned i;

    if (!imp || !imp->LoadLibraryExA || !imp->GetProcAddress) return -1;
    for (i = 0; i < sizeof ctx; i++) ((unsigned char *)&ctx)[i] = 0;
    load = imp->LoadLibraryExA;
    proc = imp->GetProcAddress;
    ctx.valloc = imp->VirtualAlloc;
    ctx.vfree = imp->VirtualFree;
    ctx.create = imp->CreateFileW;
    ctx.write = imp->WriteFile;
    ctx.close = imp->CloseHandle;
    ctx.read = imp->ReadFile;
    if (!ctx.valloc || !ctx.vfree || !ctx.create || !ctx.write || !ctx.close) return -1;
    k32 = load("kernel32.dll", 0, 0);
    if (!k32) return -1;
    ctx.move = (pfn_MoveFileExW)proc(k32, "MoveFileExW");
    ctx.del = (pfn_DeleteFileW)proc(k32, "DeleteFileW");
    ctx.mkdir = (pfn_CreateDirectoryW)proc(k32, "CreateDirectoryW");
    if (!ctx.move || !ctx.del) return -1;

    ctx.kernel = k32;
    ctx.proc = proc;
    if (mode >= 6 && mode <= 8) return w_track(&ctx, mode);
    getmod = imp->GetModuleHandleExW;
    modname = imp->GetModuleFileNameW;
    if (!getmod || !modname) return -1;
    /* 6 = FROM_ADDRESS | UNCHANGED_REFCOUNT. The address is inside client.dll. */
    if (!getmod(FROM_ADDRESS, image_anchor(), &mod) || !mod) return -1;
    n = modname(mod, modpath, 520);
    if (n == 0 || n >= 520) return -1;
    if (upd_parent_game(game, 520, modpath, n) != 0) return -1;

    host.alloc = w_alloc;
    host.release = w_release;
    ctx.load = load;
    ctx.proc = proc;
    host.fetch = w_fetch;
    host.discover = w_discover;
    host.write_file = w_write;
    host.move_file = w_move;
    host.delete_file = w_delete;
    host.launch = w_launch;
    host.read_state = w_state;
    host.track_revision = imp->track_revision;
    host.read_file = ctx.read ? w_read : 0;
    host.ctx = &ctx;
    host.game = game;
    /* Each worker owns its host, handles and scratch. Local repair needs
       no HTTP library. Mode values match the workers in cave32/updater.s. */
    if (mode == 4) {
        res_boot(&host);
        return 0;
    }
    if (load_http(&ctx, load, proc) != 0) host.fetch = w_nofetch;
    switch (mode) {
    case 0:
    case 1:
        return upd_run(&host, mode, news);
    case 2:
    case 3:
        spam_boot(&host, spam, mode == 3);
        return 0;
    case 5:
        news_run(&host, news);
        return 0;
    default:
        return -1;
    }
}

/* The click asks Steam to launch app 222880 again. A child of this
   process cannot do it: Steam's reaper waits until every descendant
   exits, so the game still looks running and the URL only focuses it.
   steam-runtime-launch-client --alongside-steam starts the waiter next
   to the Steam client. The waiter climbs to the reaper (comm "reaper"),
   waits until that process is gone, then runs steam.sh. The game's
   LD_PRELOAD is not passed through. A line is appended to
   update_restart.log in the install directory. Returns 1 if this process
   should exit. The in-game restart was not watched from here. */

extern int linux_open(const char *path);
extern int linux_open_mode(const char *path, int flags, int mode);
extern int linux_read(int fd, void *buf, int n);
extern int linux_write(int fd, const void *buf, int n);
extern int linux_close(int fd);
extern int linux_access(const char *path);
extern int linux_getpid(void);
extern int linux_exec_wait(const char *path, char **argv, char **envp);

enum { ENV_CAP = 131072, ENV_MAX = 2048 };

static int c_len(const char *s) {
    int n = 0;
    if (!s) return 0;
    while (s[n]) n++;
    return n;
}

static const char *env_get(char **env, const char *key) {
    int k = c_len(key);
    int i;
    if (!env) return 0;
    for (i = 0; env[i]; i++) {
        int j = 0;
        while (j < k && env[i][j] == key[j]) j++;
        if (j == k && env[i][j] == '=') return env[i] + j + 1;
    }
    return 0;
}

static int copy_cap(char *dst, int cap, const char *src) {
    int i = 0;
    if (!src || cap < 1) return -1;
    while (src[i]) {
        if (i + 1 >= cap) return -1;
        dst[i] = src[i];
        i++;
    }
    dst[i] = 0;
    return i;
}

static int append_cap(char *dst, int cap, int n, const char *src) {
    int i = 0;
    if (n < 0) return -1;
    while (src[i]) {
        if (n + 1 >= cap) return -1;
        dst[n++] = src[i++];
    }
    dst[n] = 0;
    return n;
}

static void u_to_a(char *dst, unsigned v) {
    char tmp[16];
    int n = 0;
    int i;
    if (!v) {
        dst[0] = '0';
        dst[1] = 0;
        return;
    }
    while (v && n < 16) {
        tmp[n++] = (char)('0' + (v % 10u));
        v /= 10u;
    }
    for (i = 0; i < n; i++) dst[i] = tmp[n - 1 - i];
    dst[n] = 0;
}

static int try_join(char *dst, int cap, const char *dir, const char *tail) {
    int n;
    if (!dir || !dir[0] || !tail) return 0;
    n = copy_cap(dst, cap, dir);
    if (n < 0) return 0;
    if (n > 1 && dst[n - 1] == '/') {
        n--;
        dst[n] = 0;
    }
    if (append_cap(dst, cap, n, tail) < 0) return 0;
    return linux_access(dst) == 0;
}

static int walk_list(const char *list, char *dst, int cap, const char *tail) {
    char comp[768];
    int i = 0;
    if (!list || !list[0]) return 0;
    while (list[i]) {
        int n = 0;
        int skip = 0;
        while (list[i] && list[i] != ':') {
            if (n + 1 >= (int)sizeof comp) skip = 1;
            else comp[n++] = list[i];
            i++;
        }
        comp[n] = 0;
        if (!skip && n > 0 && try_join(dst, cap, comp, tail)) return 1;
        if (list[i] == ':') i++;
    }
    return 0;
}

static int find_client(char *dst, int cap, char **env) {
    const char *steam = env_get(env, "STEAM_COMPAT_CLIENT_INSTALL_PATH");
    const char *tools = env_get(env, "STEAM_COMPAT_TOOL_PATHS");
    const char *path = env_get(env, "PATH");
    /* Keep the paths inline. A static table of pointers would contain
       preferred image addresses that the PE loader cannot relocate. */
    static const char roots[][96] = {
        "/steamapps/common/SteamLinuxRuntime_sniper/pressure-vessel/bin/steam-runtime-launch-client",
        "/steamapps/common/SteamLinuxRuntime_soldier/pressure-vessel/bin/steam-runtime-launch-client"
    };
    static const char fixed[][72] = {
        "/usr/lib/pressure-vessel/bin/steam-runtime-launch-client",
        "/usr/lib/pressure-vessel/from-host/bin/steam-runtime-launch-client"
    };
    unsigned i;
    if (steam) {
        for (i = 0; i < sizeof roots / sizeof *roots; i++) {
            if (try_join(dst, cap, steam, roots[i])) return 1;
        }
    }
    for (i = 0; i < sizeof fixed / sizeof *fixed; i++) {
        if (copy_cap(dst, cap, fixed[i]) >= 0 && linux_access(dst) == 0) return 1;
    }
    if (walk_list(tools, dst, cap, "/pressure-vessel/bin/steam-runtime-launch-client")) return 1;
    if (walk_list(path, dst, cap, "/steam-runtime-launch-client")) return 1;
    return 0;
}

static int find_steam(char *dst, int cap, char **env) {
    const char *root = env_get(env, "STEAM_COMPAT_CLIENT_INSTALL_PATH");
    const char *home = env_get(env, "HOME");
    if (root && try_join(dst, cap, root, "/steam.sh")) return 1;
    if (home && try_join(dst, cap, home, "/.local/share/Steam/steam.sh")) return 1;
    if (home && try_join(dst, cap, home, "/.steam/root/steam.sh")) return 1;
    if (home && try_join(dst, cap, home, "/.steam/steam/steam.sh")) return 1;
    return 0;
}

static int path_ok(const char *p) {
    int i;
    if (!p || p[0] != '/') return 0;
    for (i = 0; p[i]; i++) {
        if (p[i] == '\n' || p[i] == '\r') return 0;
    }
    return 1;
}

/* O_WRONLY|O_CREAT|O_APPEND, mode 0644. Append one line. Empty path is a no-op. */
static void log_line(const char *path, const char *msg) {
    char buf[128];
    int n;
    int fd;
    int w = 0;
    if (!path || !path[0] || !msg) return;
    n = copy_cap(buf, 120, msg);
    if (n < 0) return;
    buf[n++] = '\n';
    fd = linux_open_mode(path, 1 | 64 | 1024, 0644);
    if (fd < 0) return;
    while (w < n) {
        int r = linux_write(fd, buf + w, n - w);
        if (r == -4) continue;
        if (r <= 0) break;
        w += r;
    }
    linux_close(fd);
}

static int find_log(char *dst, int cap, char **env) {
    const char *root = env_get(env, "STEAM_COMPAT_INSTALL_PATH");
    int n;
    if (!root || root[0] != '/' || linux_access(root) != 0) return 0;
    n = copy_cap(dst, cap, root);
    if (n < 0) return 0;
    if (n > 1 && dst[n - 1] == '/') {
        n--;
        dst[n] = 0;
    }
    if (append_cap(dst, cap, n, "/update_restart.log") < 0) return 0;
    return path_ok(dst);
}

/* Copy allow-listed entries by pointer. Does not rewrite the source strings. */
static int take_key(char **env, char **out, int *n, int cap, const char *key) {
    int k = c_len(key);
    int i;
    if (!env || *n + 1 >= cap) return 0;
    for (i = 0; env[i]; i++) {
        int j = 0;
        while (j < k && env[i][j] == key[j]) j++;
        if (j == k && env[i][j] == '=') {
            out[*n] = env[i];
            *n += 1;
            out[*n] = 0;
            return 1;
        }
    }
    return 0;
}

/* 1 = waiter started, 0 = Linux but the waiter did not start, -1 = not Linux. */
static int linux_relaunch(void *load, void *getproc) {
    static const char script[] =
        "pid=$1; steam=$2; log=$3; "
        "note() { [ -n \"$log\" ] && printf '%s\\n' \"$1\" >>\"$log\" 2>/dev/null; }; "
        "target=$pid; i=0; "
        "while [ \"$i\" -lt 16 ]; do "
        "{ IFS= read -r comm <\"/proc/$target/comm\"; } 2>/dev/null || break; "
        "case \"$comm\" in reaper) break;; esac; "
        "ppid=; "
        "{ while IFS= read -r line; do "
        "case \"$line\" in "
        "PPid:*) ppid=${line#PPid:}; "
        "while case \"$ppid\" in [[:space:]]*) ;; *) break;; esac; do ppid=${ppid#?}; done; "
        "break;; "
        "esac; "
        "done <\"/proc/$target/status\"; } 2>/dev/null; "
        "case \"$ppid\" in ''|0|1) break;; esac; "
        "target=$ppid; i=$((i+1)); "
        "done; "
        "note \"wait $target\"; i=0; "
        "while kill -0 \"$target\" 2>/dev/null && [ \"$i\" -lt 150 ]; do "
        "i=$((i+1)); sleep 0.2; done; "
        "sleep 2; "
        "if kill -0 \"$target\" 2>/dev/null; then note \"alive $target\"; exit 1; fi; "
        "note launch; "
        "exec \"$steam\" steam://rungameid/222880";
    static const char path_fallback[] = "PATH=/usr/local/bin:/usr/bin:/bin";
    pfn_LoadLibraryExA loadf = (pfn_LoadLibraryExA)load;
    pfn_GetProcAddress procf = (pfn_GetProcAddress)getproc;
    pfn_VirtualAlloc valloc;
    pfn_VirtualFree vfree;
    void *k32;
    void *block = 0;
    char *bytes;
    char **slots;
    char client[768];
    char steam[512];
    char logpath[512];
    char pidbuf[16];
    char *argv[18];
    char *clean[16];
    int fd;
    int got = 0;
    int count = 0;
    int nclean = 0;
    int i;
    int pid;
    int rc;
    int result = 0;
    unsigned bytes_n = ENV_CAP;
    unsigned slots_n = (ENV_MAX + 1) * (unsigned)sizeof(char *);

    fd = linux_open("/proc/self/environ");
    if (fd < 0) return -1;
    k32 = loadf("kernel32.dll", 0, 0);
    if (!k32) {
        linux_close(fd);
        return 0;
    }
    valloc = (pfn_VirtualAlloc)procf(k32, "VirtualAlloc");
    vfree = (pfn_VirtualFree)procf(k32, "VirtualFree");
    if (!valloc || !vfree) {
        linux_close(fd);
        return 0;
    }
    block = valloc(0, bytes_n + slots_n, MEM_COMMIT_RESERVE, PAGE_READWRITE);
    if (!block) {
        linux_close(fd);
        return 0;
    }
    bytes = (char *)block;
    slots = (char **)((char *)block + bytes_n);
    while (got + 1 < (int)bytes_n) {
        int n = linux_read(fd, bytes + got, (int)bytes_n - 1 - got);
        if (n == -4) continue;
        if (n < 0) {
            got = -1;
            break;
        }
        if (n == 0) break;
        got += n;
    }
    linux_close(fd);
    if (got <= 0) goto out;
    bytes[got] = 0;
    i = 0;
    while (i < got && count < ENV_MAX) {
        if (bytes[i] == 0) break;
        slots[count++] = bytes + i;
        while (i < got && bytes[i]) i++;
        if (i < got && bytes[i] == 0) i++;
    }
    slots[count] = 0;
    logpath[0] = 0;
    if (!find_log(logpath, (int)sizeof logpath, slots)) logpath[0] = 0;
    if (!find_client(client, (int)sizeof client, slots)) {
        log_line(logpath, "no-client");
        goto out;
    }
    if (!find_steam(steam, (int)sizeof steam, slots) || !path_ok(steam)) {
        log_line(logpath, "no-steam");
        goto out;
    }
    clean[0] = 0;
    take_key(slots, clean, &nclean, 16, "HOME");
    take_key(slots, clean, &nclean, 16, "USER");
    take_key(slots, clean, &nclean, 16, "LOGNAME");
    take_key(slots, clean, &nclean, 16, "PATH");
    take_key(slots, clean, &nclean, 16, "SHELL");
    take_key(slots, clean, &nclean, 16, "DBUS_SESSION_BUS_ADDRESS");
    take_key(slots, clean, &nclean, 16, "XDG_RUNTIME_DIR");
    take_key(slots, clean, &nclean, 16, "DISPLAY");
    take_key(slots, clean, &nclean, 16, "WAYLAND_DISPLAY");
    take_key(slots, clean, &nclean, 16, "LANG");
    take_key(slots, clean, &nclean, 16, "LC_ALL");
    take_key(slots, clean, &nclean, 16, "XAUTHORITY");
    if (!env_get(clean, "PATH") && nclean + 1 < 16) {
        clean[nclean++] = (char *)path_fallback;
        clean[nclean] = 0;
    }
    if (!env_get(clean, "DBUS_SESSION_BUS_ADDRESS")) log_line(logpath, "no-dbus");
    if (!env_get(clean, "XDG_RUNTIME_DIR")) log_line(logpath, "no-xdg");
    pid = linux_getpid();
    if (pid <= 1) {
        log_line(logpath, "bad-pid");
        goto out;
    }
    u_to_a(pidbuf, (unsigned)pid);
    argv[0] = client;
    argv[1] = "--alongside-steam";
    argv[2] = "--";
    argv[3] = "/usr/bin/systemd-run";
    argv[4] = "--user";
    argv[5] = "--collect";
    argv[6] = "--no-block";
    argv[7] = "--";
    argv[8] = "/bin/sh";
    argv[9] = "-c";
    argv[10] = (char *)script;
    argv[11] = "sh";
    argv[12] = pidbuf;
    argv[13] = steam;
    argv[14] = logpath;
    argv[15] = 0;
    log_line(logpath, "exec");
    rc = linux_exec_wait(client, argv, clean);
    log_line(logpath, rc == 0 ? "waiter-ok" : "waiter-fail");
    result = rc == 0 ? 1 : 0;
out:
    if (block) vfree(block, 0, MEM_RELEASE);
    return result;
}

static void win_exit(void *load, void *getproc) {
    typedef void (__attribute__((stdcall)) *pfn_ExitProcess)(unsigned);
    pfn_LoadLibraryExA loadf = (pfn_LoadLibraryExA)load;
    pfn_GetProcAddress procf = (pfn_GetProcAddress)getproc;
    void *k32 = loadf("kernel32.dll", 0, 0);
    pfn_ExitProcess quit;
    if (!k32) return;
    quit = (pfn_ExitProcess)procf(k32, "ExitProcess");
    if (quit) quit(0);
}

static int win_relaunch(void *load, void *getproc) {
    typedef int (__attribute__((stdcall)) *pfn_CreateProcessW)(
        const unsigned short *, unsigned short *, void *, void *, int, unsigned,
        void *, const unsigned short *, void *, void *);
    static const char text[] =
        "cmd.exe /c timeout /t 4 /nobreak >nul & start \"\" steam://rungameid/222880";
    pfn_LoadLibraryExA loadf = (pfn_LoadLibraryExA)load;
    pfn_GetProcAddress procf = (pfn_GetProcAddress)getproc;
    unsigned char si[80];
    unsigned char pi[16];
    unsigned short cmd[160];
    void *k32;
    pfn_CreateProcessW create;
    unsigned i;
    unsigned flags;
    k32 = loadf("kernel32.dll", 0, 0);
    if (!k32) return 0;
    create = (pfn_CreateProcessW)procf(k32, "CreateProcessW");
    if (!create) return 0;
    for (i = 0; i < sizeof si; i++) si[i] = 0;
    for (i = 0; i < sizeof pi; i++) pi[i] = 0;
    si[0] = 68;
    for (i = 0; text[i] && i + 1 < 160; i++) cmd[i] = (unsigned char)text[i];
    cmd[i] = 0;
    flags = 0x01000000u | 0x00000008u | 0x00000200u;
    if (!create(0, cmd, 0, 0, 0, flags, 0, 0, si, pi)) {
        flags = 0x00000008u | 0x00000200u;
        if (!create(0, cmd, 0, 0, 0, flags, 0, 0, si, pi)) return 0;
    }
    return 1;
}

int upd_restart(void *load, void *getproc) {
    int rc;
    if (!load || !getproc) return 0;
    rc = linux_relaunch(load, getproc);
    if (rc < 0) {
        if (!win_relaunch(load, getproc)) return 0;
        win_exit(load, getproc);
        return 1;
    }
    if (!rc) return 0;
    win_exit(load, getproc);
    return 1;
}
