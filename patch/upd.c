/* Signed update check.
   Two FIDO Ed25519 credentials are generated into upd_embed.h.
   The page never chooses the download. This code asks only for
   the baked sources, checks the assertion, then uses the URL inside it.
   The page shows the update state beside Refresh. Every boot asks the
   LAN dev server, then the GitHub release. A newer build stays on the
   Update button until the click installs it. A source that does not
   verify is skipped.
   HTTPS is accepted only for the GitHub host. */

#include "upd.h"
#include "upd_embed.h"
#include "res_embed.h"

extern int crypto_sign_ed25519_tweet_open(unsigned char *m, unsigned long long *mlen,
                                          const unsigned char *sm, unsigned long long n,
                                          const unsigned char *pk);
void sha256(unsigned char out[32], const unsigned char *in, unsigned long long n);

enum {
    MAN_CAP = 4096,
    NEWS_CAP = 32768,
    SIG_CAP = 2048,
    ZIP_CAP = 12u * 1024u * 1024u,
    HTML_CAP = 256u * 1024u,
    RES_CAP = 16u * 1024u,
    PATH_CAP = 520,
    LABEL_CAP = 48,
    /* IFA1: magic, credential id, 37-byte authenticatorData, 64-byte signature. */
    CRED_LEN = 48,
    AUTH_LEN = 37,
    ASSERT_LEN = 4 + CRED_LEN + AUTH_LEN + 64,
    /* authenticatorData || SHA-256(clientDataJSON). Not the manifest itself. */
    SIGNED_MAX = AUTH_LEN + 32,
    CD_LEN = 118
};

/* crypto_sign_open copies the whole signed package into the output
   before it writes the message back, so opened is as large as sm. */
struct scratch {
    unsigned char man[MAN_CAP];
    unsigned char news[NEWS_CAP];
    unsigned char sig[SIG_CAP];
    unsigned char sm[64 + SIGNED_MAX];
    unsigned char opened[64 + SIGNED_MAX];
    unsigned char cd[CD_LEN];
    unsigned char hash[32];
    unsigned char cdhash[32];
};

struct man_info {
    unsigned version;
    unsigned size;
    char sha[65];
    char url[180];
    char label[LABEL_CAP + 1];
};

struct zip_got {
    const unsigned char *dll;
    unsigned dll_n;
    const unsigned char *html;
    unsigned html_n;
    const unsigned char *menu_res;
    unsigned menu_res_n;
    const unsigned char *opt_res;
    unsigned opt_res_n;
    const unsigned char *game_res;
    unsigned game_res_n;
};

static unsigned ru16(const unsigned char *p) {
    return (unsigned)p[0] | ((unsigned)p[1] << 8);
}

static unsigned ru32(const unsigned char *p) {
    return (unsigned)p[0] | ((unsigned)p[1] << 8) |
           ((unsigned)p[2] << 16) | ((unsigned)p[3] << 24);
}

static unsigned lit_len(const char *s) {
    unsigned n = 0;
    while (s[n]) n++;
    return n;
}

static unsigned copy_lit(char *dst, unsigned cap, unsigned n, const char *s) {
    while (*s) {
        if (n + 1 >= cap) return cap;
        dst[n++] = *s++;
    }
    return n;
}

static unsigned copy_u(char *dst, unsigned cap, unsigned n, unsigned v) {
    char tmp[16];
    unsigned i = 0;
    if (v == 0) tmp[i++] = '0';
    while (v) {
        tmp[i++] = (char)('0' + (v % 10u));
        v /= 10u;
    }
    while (i > 0) {
        if (n + 1 >= cap) return cap;
        dst[n++] = tmp[--i];
    }
    return n;
}

static int path_join(unsigned short *dst, const unsigned short *dir, const char *rel) {
    unsigned n = 0;
    unsigned i;
    if (!dir || !dir[0]) return -1;
    while (dir[n]) {
        if (n + 1 >= PATH_CAP) return -1;
        dst[n] = dir[n];
        n++;
    }
    for (i = 0; rel[i]; i++) {
        if (n + 1 >= PATH_CAP) return -1;
        dst[n++] = (unsigned char)rel[i];
    }
    dst[n] = 0;
    return 0;
}

/* `label` is what the menu shows beside the button. A newer manifest
   passes its own title. NULL keeps the running build's title. */
static int write_status(const struct upd_host *host, const char *state, const char *label) {
    unsigned short path[PATH_CAP];
    char buf[256];
    unsigned n = 0;
    if (!label || !label[0]) label = UPD_LABEL;
    if (path_join(path, host->game, "\\html\\update_status.js") != 0) return -1;
    n = copy_lit(buf, sizeof buf, n, "window.PATCH_VER=");
    n = copy_u(buf, sizeof buf, n, UPD_VERSION);
    n = copy_lit(buf, sizeof buf, n, ";\nwindow.PATCH_LABEL=\"");
    n = copy_lit(buf, sizeof buf, n, label);
    n = copy_lit(buf, sizeof buf, n, "\";\nwindow.UPDATE_STATE=\"");
    n = copy_lit(buf, sizeof buf, n, state);
    n = copy_lit(buf, sizeof buf, n, "\";\n");
    if (n >= sizeof buf) return -1;
    return host->write_file(host->ctx, path, buf, n);
}

/* TweetNaCl accepts S, S+L, and S+2L. Only S below the group order is a
   signature this client will keep. */
static int scalar_ge_order(const unsigned char s[32]) {
    static const unsigned char order[32] = {
        0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58,
        0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10
    };
    unsigned i = 32;
    while (i > 0) {
        i--;
        if (s[i] > order[i]) return 1;
        if (s[i] < order[i]) return 0;
    }
    return 1;
}

static int ed_ok(struct scratch *sc, const unsigned char sig[64], const unsigned char *msg,
                 unsigned n, const unsigned char pk[32]) {
    unsigned long long mlen = 0;
    unsigned i;
    if (n > SIGNED_MAX) return -1;
    if (scalar_ge_order(sig + 32)) return -1;
    for (i = 0; i < 64; i++) sc->sm[i] = sig[i];
    for (i = 0; i < n; i++) sc->sm[64 + i] = msg[i];
    if (crypto_sign_ed25519_tweet_open(sc->opened, &mlen, sc->sm,
                                       (unsigned long long)n + 64, pk) != 0)
        return -1;
    if (mlen != n) return -1;
    return 0;
}

/* 32 bytes become 43 unpadded base64url characters. */
static void b64url_32(const unsigned char in[32], unsigned char out[43]) {
    static const char tab[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    unsigned i;
    unsigned o = 0;
    for (i = 0; i < 30; i += 3) {
        unsigned v = ((unsigned)in[i] << 16) | ((unsigned)in[i + 1] << 8) | (unsigned)in[i + 2];
        out[o++] = (unsigned char)tab[(v >> 18) & 63u];
        out[o++] = (unsigned char)tab[(v >> 12) & 63u];
        out[o++] = (unsigned char)tab[(v >> 6) & 63u];
        out[o++] = (unsigned char)tab[v & 63u];
    }
    {
        unsigned v = ((unsigned)in[30] << 16) | ((unsigned)in[31] << 8);
        out[o++] = (unsigned char)tab[(v >> 18) & 63u];
        out[o++] = (unsigned char)tab[(v >> 12) & 63u];
        out[o++] = (unsigned char)tab[(v >> 6) & 63u];
    }
}

static int has_prefix(const unsigned char *p, unsigned n, const char *lit) {
    unsigned i;
    for (i = 0; lit[i]; i++) {
        if (i >= n || p[i] != (unsigned char)lit[i]) return 0;
    }
    return 1;
}

/* FIDO assertion, fixed 153-byte layout:
   "IFA1" || credential id (48) || authenticatorData (37) || signature (64).
   The key signed authenticatorData || SHA-256(clientDataJSON).
   clientDataJSON is not in the file. It is rebuilt from SHA-256 of msg,
   so a different JSON cannot be substituted.
   The sign counter is not required to increase. One assertion is published
   and every client checks that same file.
   UP and UV must be set. Attested-credential and extension bits must be
   clear, because either one would make authenticatorData longer than 37. */
static int verify_sig(struct scratch *sc, const unsigned char *msg, unsigned msg_n,
                      const unsigned char *file, unsigned file_n) {
    static const char rp[] = "update.insfix.dev";
    static const char cd_pre[] = "{\"type\":\"webauthn.get\",\"challenge\":\"";
    static const char cd_suf[] = "\",\"origin\":\"https://update.insfix.dev\"}";
    const unsigned char *id;
    const unsigned char *auth;
    const unsigned char *esig;
    unsigned char chal[43];
    unsigned char signed_msg[SIGNED_MAX];
    unsigned i;
    unsigned n;
    unsigned diff;
    int found = -1;
    unsigned char flags;

    if (file_n != ASSERT_LEN) return -1;
    if (file[0] != 'I' || file[1] != 'F' || file[2] != 'A' || file[3] != '1') return -1;
    id = file + 4;
    auth = id + CRED_LEN;
    esig = auth + AUTH_LEN;
    for (i = 0; i < UPD_KEY_COUNT; i++) {
        diff = 0;
        for (n = 0; n < CRED_LEN; n++)
            diff |= (unsigned)id[n] ^ (unsigned)UPD_IDS[i * CRED_LEN + n];
        if (diff == 0) found = (int)i;
    }
    if (found < 0) return -1;

    flags = auth[32];
    /* UP 0x01 and UV 0x04 are required. BE 0x08 and BS 0x10 may be set.
       0xe2 is RFU, the attested-credential bit, and the extension bit. */
    if ((flags & 0x05u) != 0x05u) return -1;
    if ((flags & 0xe2u) != 0) return -1;

    sha256(sc->hash, (const unsigned char *)rp, sizeof rp - 1);
    diff = 0;
    for (i = 0; i < 32; i++) diff |= (unsigned)sc->hash[i] ^ (unsigned)auth[i];
    if (diff != 0) return -1;

    sha256(sc->hash, msg, msg_n);
    b64url_32(sc->hash, chal);
    n = 0;
    for (i = 0; cd_pre[i]; i++) {
        if (n >= CD_LEN) return -1;
        sc->cd[n++] = (unsigned char)cd_pre[i];
    }
    for (i = 0; i < 43; i++) {
        if (n >= CD_LEN) return -1;
        sc->cd[n++] = chal[i];
    }
    for (i = 0; cd_suf[i]; i++) {
        if (n >= CD_LEN) return -1;
        sc->cd[n++] = (unsigned char)cd_suf[i];
    }
    if (n != CD_LEN) return -1;
    sha256(sc->cdhash, sc->cd, CD_LEN);

    for (i = 0; i < AUTH_LEN; i++) signed_msg[i] = auth[i];
    for (i = 0; i < 32; i++) signed_msg[AUTH_LEN + i] = sc->cdhash[i];
    return ed_ok(sc, esig, signed_msg, SIGNED_MAX, UPD_PKS + found * 32);
}

static int parse_u32(const char **pp, const char *end, unsigned *out) {
    const char *p = *pp;
    unsigned v = 0;
    int digits = 0;
    if (p >= end || *p < '0' || *p > '9') return -1;
    if (p + 1 < end && *p == '0' && p[1] >= '0' && p[1] <= '9') return -1;
    while (p < end && *p >= '0' && *p <= '9') {
        unsigned d = (unsigned)(*p - '0');
        if (v > 429496729u || (v == 429496729u && d > 5u)) return -1;
        v = v * 10u + d;
        p++;
        digits++;
        if (digits > 10) return -1;
    }
    *pp = p;
    *out = v;
    return 0;
}

static int url_ok(const char *url);

static int parse_manifest(const unsigned char *m, unsigned n, struct man_info *out) {
    const char *p;
    const char *end;
    unsigned i;
    if (n == 0 || n > MAN_CAP) return -1;
    if (m[n - 1] == '\n') n--;
    if (n == 0 || m[n - 1] == '\r') return -1;
    p = (const char *)m;
    end = p + n;
    if (!has_prefix((const unsigned char *)p, (unsigned)(end - p), "{\"version\":")) return -1;
    p += lit_len("{\"version\":");
    if (parse_u32(&p, end, &out->version) != 0) return -1;
    if (!has_prefix((const unsigned char *)p, (unsigned)(end - p), ",\"label\":\"")) return -1;
    p += lit_len(",\"label\":\"");
    i = 0;
    while (p < end && *p != '"') {
        if ((unsigned char)*p < 0x20 || *p == '\\') return -1;
        if (i >= LABEL_CAP) return -1;
        out->label[i++] = *p++;
    }
    out->label[i] = 0;
    if (i == 0 || p >= end || *p != '"') return -1;
    p++;
    if (!has_prefix((const unsigned char *)p, (unsigned)(end - p), ",\"size\":")) return -1;
    p += lit_len(",\"size\":");
    if (parse_u32(&p, end, &out->size) != 0) return -1;
    if (out->size == 0 || out->size > ZIP_CAP) return -1;
    if (!has_prefix((const unsigned char *)p, (unsigned)(end - p), ",\"sha256\":\"")) return -1;
    p += lit_len(",\"sha256\":\"");
    if (p + 64 > end) return -1;
    for (i = 0; i < 64; i++) {
        char c = p[i];
        int hex = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f');
        if (!hex) return -1;
        out->sha[i] = c;
    }
    out->sha[64] = 0;
    p += 64;
    if (!has_prefix((const unsigned char *)p, (unsigned)(end - p), "\",\"url\":\"")) return -1;
    p += lit_len("\",\"url\":\"");
    i = 0;
    while (p < end && *p != '"') {
        unsigned char c = (unsigned char)*p;
        if (c < 0x21 || c == '\\' || c == '"') return -1;
        if (i + 1 >= sizeof out->url) return -1;
        out->url[i++] = (char)c;
        p++;
    }
    out->url[i] = 0;
    if (!url_ok(out->url) || p >= end || *p != '"') return -1;
    p++;
    if (p >= end || *p != '}') return -1;
    p++;
    if (p != end) return -1;
    return 0;
}

static int hex_eq(const unsigned char raw[32], const char *hex) {
    static const char *digits = "0123456789abcdef";
    unsigned i;
    for (i = 0; i < 32; i++) {
        if (hex[i * 2] != digits[raw[i] >> 4]) return -1;
        if (hex[i * 2 + 1] != digits[raw[i] & 15]) return -1;
    }
    return 0;
}

static int name_is(const unsigned char *name, unsigned n, const char *lit) {
    unsigned i;
    for (i = 0; lit[i]; i++) {
        if (i >= n || name[i] != (unsigned char)lit[i]) return 0;
    }
    return i == n;
}

static int name_bad(const unsigned char *name, unsigned n) {
    unsigned i;
    if (n == 0 || name[0] == '/' || name[0] == '\\') return 1;
    for (i = 0; i < n; i++) {
        if (name[i] == '\\' || name[i] < 0x20) return 1;
        if (name[i] == '.' && i + 1 < n && name[i + 1] == '.') return 1;
    }
    return 0;
}

static int zip_take(const unsigned char *z, unsigned n, struct zip_got *g) {
    unsigned off = 0;
    g->dll = 0;
    g->html = 0;
    g->dll_n = 0;
    g->html_n = 0;
    g->menu_res = 0;
    g->menu_res_n = 0;
    g->opt_res = 0;
    g->opt_res_n = 0;
    g->game_res = 0;
    g->game_res_n = 0;
    while (off + 4 <= n) {
        unsigned sig = ru32(z + off);
        unsigned flags, method, comp, un, nl, el;
        const unsigned char *name;
        const unsigned char *data;
        if (sig == 0x02014b50u || sig == 0x06054b50u) break;
        if (sig != 0x04034b50u) return -1;
        if (off + 30 > n) return -1;
        flags = ru16(z + off + 6);
        method = ru16(z + off + 8);
        comp = ru32(z + off + 18);
        un = ru32(z + off + 22);
        nl = ru16(z + off + 26);
        el = ru16(z + off + 28);
        /* Bit 11 is the UTF-8 name flag. Encryption, data descriptors,
           and every other flag are rejected. */
        if ((flags & ~0x800u) != 0) return -1;
        if (method != 0 || comp != un) return -1;
        if (nl == 0 || nl > 128) return -1;
        if (off + 30 + nl + el < off || off + 30 + nl + el + comp > n) return -1;
        name = z + off + 30;
        data = name + nl + el;
        if (name_bad(name, nl)) return -1;
        if (name_is(name, nl, "bin/client.dll")) {
            if (g->dll || un > ZIP_CAP) return -1;
            g->dll = data;
            g->dll_n = un;
        } else if (name_is(name, nl, "html/news_home.html")) {
            if (g->html || un > HTML_CAP) return -1;
            g->html = data;
            g->html_n = un;
        } else if (name_is(name, nl, "custom/insfix/resource/ui/gameui/basemodpanel.res")) {
            if (g->menu_res || un > RES_CAP) return -1;
            g->menu_res = data;
            g->menu_res_n = un;
        } else if (name_is(name, nl, "custom/insfix/resource/ui/gameui/options.res")) {
            if (g->opt_res || un > RES_CAP) return -1;
            g->opt_res = data;
            g->opt_res_n = un;
        } else if (name_is(name, nl, "custom/insfix/resource/ui/gameui/gamesettings.res")) {
            if (g->game_res || un > RES_CAP) return -1;
            g->game_res = data;
            g->game_res_n = un;
        } else {
            return -1;
        }
        off += 30 + nl + el + comp;
    }
    if (!g->dll || !g->html) return -1;
    return 0;
}

static int swap_dll(const struct upd_host *host) {
    unsigned short cur[PATH_CAP];
    unsigned short oldp[PATH_CAP];
    unsigned short neu[PATH_CAP];
    if (path_join(neu, host->game, "\\bin\\client.dll.new") != 0) return -1;
    if (path_join(cur, host->game, "\\bin\\client.dll") != 0) return -1;
    if (path_join(oldp, host->game, "\\bin\\client.dll.old") != 0) return -1;
    if (!host->exists(host->ctx, neu)) return 0;
    if (!host->exists(host->ctx, cur)) {
        if (host->move_file(host->ctx, neu, cur) != 0) return 2;
        return 1;
    }
    /* A loaded client.dll can be renamed. It cannot be overwritten. */
    if (host->move_file(host->ctx, cur, oldp) != 0) return 2;
    if (host->move_file(host->ctx, neu, cur) != 0) {
        host->move_file(host->ctx, oldp, cur);
        return 2;
    }
    return 1;
}

static int install_file(const struct upd_host *host, const char *final_rel,
                       const char *tmp_rel, const void *data, unsigned n) {
    unsigned short fin[PATH_CAP];
    unsigned short tmp[PATH_CAP];
    if (!data) return 0;
    if (path_join(fin, host->game, final_rel) != 0) return -1;
    if (path_join(tmp, host->game, tmp_rel) != 0) return -1;
    if (host->write_file(host->ctx, tmp, data, n) != 0) return -1;
    if (host->move_file(host->ctx, tmp, fin) != 0) {
        host->delete_file(host->ctx, tmp);
        if (host->write_file(host->ctx, fin, data, n) != 0) return -1;
    }
    return 0;
}

static int install_html(const struct upd_host *host, const void *data, unsigned n) {
    return install_file(host, "\\html\\news_home.html", "\\html\\news_home.html.new", data, n);
}

static void fail(const struct upd_host *host, int wrote_dll, const char *label) {
    unsigned short neu[PATH_CAP];
    unsigned short html[PATH_CAP];
    /* NULL keeps the running build's title. The offered title stays when
       the manifest was already accepted, so a rejected zip does not look
       like the version changed back. */
    write_status(host, "fail", label);
    /* A client.dll.new left by an earlier successful check stays put.
       Only the file this attempt wrote is removed. */
    if (wrote_dll && path_join(neu, host->game, "\\bin\\client.dll.new") == 0)
        host->delete_file(host->ctx, neu);
    if (path_join(html, host->game, "\\html\\news_home.html.new") == 0)
        host->delete_file(host->ctx, html);
    if (path_join(html, host->game, "\\custom\\insfix\\resource\\ui\\gameui\\basemodpanel.res.new") == 0)
        host->delete_file(host->ctx, html);
    if (path_join(html, host->game, "\\custom\\insfix\\resource\\ui\\gameui\\options.res.new") == 0)
        host->delete_file(host->ctx, html);
    if (path_join(html, host->game, "\\custom\\insfix\\resource\\ui\\gameui\\gamesettings.res.new") == 0)
        host->delete_file(host->ctx, html);
}

int upd_parent_game(unsigned short *dst, unsigned cap, const unsigned short *mod, unsigned n) {
    static const char tail[] = "\\bin\\client.dll";
    unsigned tlen = lit_len(tail);
    unsigned i;
    if (!dst || !mod || n < tlen || cap < 2) return -1;
    for (i = 0; i < tlen; i++) {
        unsigned short want = (unsigned char)tail[i];
        unsigned short got = mod[n - tlen + i];
        if (want == '\\') {
            if (got != '\\' && got != '/') return -1;
        } else {
            if (got >= 'A' && got <= 'Z') got = (unsigned short)(got - 'A' + 'a');
            if (got != want) return -1;
        }
    }
    n -= tlen;
    if (n == 0 || n + 1 > cap) return -1;
    for (i = 0; i < n; i++) dst[i] = mod[i];
    dst[n] = 0;
    return 0;
}

static int host_eq(const char *b, const char *e, const char *lit) {
    unsigned i = 0;
    while (lit[i]) {
        char c;
        if (b + i >= e) return 0;
        c = b[i];
        if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a');
        if (c != lit[i]) return 0;
        i++;
    }
    return b + i == e;
}

static int host_ends(const char *b, const char *e, const char *suf) {
    unsigned n = 0;
    unsigned m;
    const char *p;
    while (suf[n]) n++;
    if ((unsigned)(e - b) <= n) return 0;
    p = e - n;
    for (m = 0; m < n; m++) {
        char c = p[m];
        if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a');
        if (c != suf[m]) return 0;
    }
    return 1;
}

/* http is the dev server. https is the GitHub
   release only. Any other https host is rejected. The spam list is not
   checked here: spam_boot fetches one fixed URL itself. */
static int url_ok(const char *url) {
    const char *h;
    const char *slash;
    const char *colon;
    unsigned i;
    if (url[0] == 'h' && url[1] == 't' && url[2] == 't' && url[3] == 'p' &&
        url[4] == ':' && url[5] == '/' && url[6] == '/' && url[7] != 0 && url[7] != '/')
        return 1;
    if (!(url[0] == 'h' && url[1] == 't' && url[2] == 't' && url[3] == 'p' &&
          url[4] == 's' && url[5] == ':' && url[6] == '/' && url[7] == '/'))
        return 0;
    h = url + 8;
    slash = h;
    while (*slash && *slash != '/') slash++;
    if (*slash != '/') return 0;
    colon = h;
    while (colon < slash && *colon != ':') colon++;
    if (colon == h) return 0;
    for (i = 0; h + i < colon; i++) {
        if (h[i] == '@') return 0;
    }
    if (host_eq(h, colon, "github.com")) return 1;
    if (host_ends(h, colon, ".githubusercontent.com")) return 1;
    return 0;
}

static int join_url(char *dst, unsigned cap, const char *base, const char *tail) {
    unsigned i = 0;
    unsigned j;
    if (!base || !base[0] || !tail) return -1;
    for (j = 0; base[j]; j++) {
        if (i + 1 >= cap) return -1;
        dst[i++] = base[j];
    }
    while (i && dst[i - 1] == '/') i--;
    for (j = 0; tail[j]; j++) {
        if (i + 1 >= cap) return -1;
        dst[i++] = tail[j];
    }
    dst[i] = 0;
    return 0;
}

static int http_base_ok(const char *s) {
    unsigned i;
    if (!(s[0] == 'h' && s[1] == 't' && s[2] == 't' && s[3] == 'p' &&
          s[4] == ':' && s[5] == '/' && s[6] == '/'))
        return 0;
    for (i = 7; s[i]; i++) {
        unsigned char c = (unsigned char)s[i];
        if (c <= 0x20 || c >= 0x7f || c == '"' || c == '\\') return 0;
    }
    return i > 8;
}

/* 0 verified. 1 this source did not answer. -1 it answered badly. */
static int try_source(const struct upd_host *host, struct scratch *sc, struct man_info *man,
                      const char *man_url, const char *sig_url) {
    unsigned man_n = 0;
    unsigned sig_n = 0;
    if (host->fetch(host->ctx, man_url, sc->man, MAN_CAP, &man_n) != 0 || man_n == 0) return 1;
    if (host->fetch(host->ctx, sig_url, sc->sig, SIG_CAP, &sig_n) != 0 || sig_n == 0) return 1;
    if (verify_sig(sc, sc->man, man_n, sc->sig, sig_n) != 0) return -1;
    if (parse_manifest(sc->man, man_n, man) != 0) return -1;
    return 0;
}

/* A missing beacon, or a reply that is not http://host:port, falls
   through to the GitHub release. */
static int dev_base(const struct upd_host *host, char *dst, unsigned cap) {
    if (!host->discover) return -1;
    if (host->discover(host->ctx, dst, cap) != 0) return -1;
    if (!http_base_ok(dst)) return -1;
    return 0;
}

static int copy_str(char *dst, unsigned cap, const char *src) {
    unsigned i = 0;
    while (src[i]) {
        if (i + 1 >= cap) return -1;
        dst[i] = src[i];
        i++;
    }
    dst[i] = 0;
    return 0;
}

static int has_news_prefix(const unsigned char *p, unsigned n) {
    const char *lit = "{\"posts\":";
    unsigned i;
    for (i = 0; lit[i]; i++) {
        if (i >= n || p[i] != (unsigned char)lit[i]) return 0;
    }
    return 1;
}

/* News is optional. A missing or bad file leaves the previous posts. */
static void pull_news(const struct upd_host *host, struct scratch *sc,
                      const char *news_url, const char *news_sig) {
    unsigned news_n = 0;
    unsigned sig_n = 0;
    unsigned qcap;
    unsigned o = 0;
    unsigned i;
    char *js;
    unsigned short path[PATH_CAP];
    const char *prefix = "window.ANNOUNCEMENTS_RAW=";
    if (!news_url || !news_url[0] || !news_sig || !news_sig[0]) return;
    if (host->fetch(host->ctx, news_url, sc->news, NEWS_CAP, &news_n) != 0 || news_n < 10)
        return;
    if (!has_news_prefix(sc->news, news_n)) return;
    if (host->fetch(host->ctx, news_sig, sc->sig, SIG_CAP, &sig_n) != 0 || sig_n == 0) return;
    if (verify_sig(sc, sc->news, news_n, sc->sig, sig_n) != 0) return;
    qcap = news_n * 2 + 80;
    js = (char *)host->alloc(host->ctx, qcap);
    if (!js) return;
    while (prefix[o]) {
        js[o] = prefix[o];
        o++;
    }
    if (o + 1 >= qcap) {
        host->release(host->ctx, js);
        return;
    }
    js[o++] = '"';
    for (i = 0; i < news_n; i++) {
        unsigned char c = sc->news[i];
        if (c == '"' || c == '\\' || c == '\n' || c == '\r') {
            if (o + 2 >= qcap) {
                host->release(host->ctx, js);
                return;
            }
            js[o++] = '\\';
            if (c == '\n') js[o++] = 'n';
            else if (c == '\r') js[o++] = 'r';
            else js[o++] = (char)c;
        } else if (c < 0x20 || c >= 0x7f) {
            host->release(host->ctx, js);
            return;
        } else {
            if (o + 1 >= qcap) {
                host->release(host->ctx, js);
                return;
            }
            js[o++] = (char)c;
        }
    }
    if (o + 3 >= qcap) {
        host->release(host->ctx, js);
        return;
    }
    js[o++] = '"';
    js[o++] = ';';
    js[o++] = '\n';
    if (path_join(path, host->game, "\\html\\announcements.js") != 0) {
        host->release(host->ctx, js);
        return;
    }
    host->write_file(host->ctx, path, js, o);
    host->release(host->ctx, js);
}

void news_run(const struct upd_host *host, const struct news_source *source) {
    struct scratch *sc;
    if (!source || !source->url[0] || !source->sig[0]) return;
    sc = host->alloc(host->ctx, sizeof *sc);
    if (!sc) return;
    pull_news(host, sc, source->url, source->sig);
    host->release(host->ctx, sc);
}

/* 0 is a verified manifest. 1 is no answer. -1 is a bad signature or body
   from every source that answered. Dev, then GitHub.
   On success, news_url and news_sig name the posts from that same source. */
static int load_manifest(const struct upd_host *host, struct scratch *sc, struct man_info *man,
                         char *news_url, unsigned news_cap, char *news_sig, unsigned news_sig_cap) {
    char base[180];
    char man_url[220];
    char sig_url[220];
    int saw_bad = 0;
    int r;
    if (news_cap) news_url[0] = 0;
    if (news_sig_cap) news_sig[0] = 0;
    if (dev_base(host, base, sizeof base) == 0 &&
        join_url(man_url, sizeof man_url, base, "/manifest.json") == 0 &&
        join_url(sig_url, sizeof sig_url, base, "/manifest.json.insig") == 0) {
        r = try_source(host, sc, man, man_url, sig_url);
        if (r == 0) {
            if (join_url(news_url, news_cap, base, "/news.json") != 0) news_url[0] = 0;
            if (join_url(news_sig, news_sig_cap, base, "/news.json.insig") != 0)
                news_sig[0] = 0;
            return 0;
        }
        if (r < 0) saw_bad = 1;
    }
    r = try_source(host, sc, man, UPD_GITHUB_MANIFEST, UPD_GITHUB_SIG);
    if (r == 0) {
        copy_str(news_url, news_cap, UPD_GITHUB_NEWS);
        copy_str(news_sig, news_sig_cap, UPD_GITHUB_NEWS_SIG);
        return 0;
    }
    if (r < 0) saw_bad = 1;
    return saw_bad ? -1 : 1;
}

typedef char spam_state_size[(sizeof(struct spam_state) == 2064) ? 1 : -1];
typedef char upd_key_size[(UPD_KEY_COUNT == 2 && sizeof UPD_PKS == 64 && sizeof UPD_IDS == 96) ? 1 : -1];

static int parse_ipv4(const unsigned char *s, unsigned n, unsigned *out) {
    unsigned i = 0;
    unsigned oct;
    unsigned val = 0;
    if (!n) return -1;
    for (oct = 0; oct < 4; oct++) {
        unsigned acc = 0;
        unsigned digits = 0;
        if (i >= n || s[i] < '0' || s[i] > '9') return -1;
        if (s[i] == '0' && i + 1 < n && s[i + 1] >= '0' && s[i + 1] <= '9') return -1;
        while (i < n && s[i] >= '0' && s[i] <= '9') {
            if (digits == 3) return -1;
            acc = acc * 10u + (unsigned)(s[i] - '0');
            if (acc > 255u) return -1;
            digits++;
            i++;
        }
        if (!digits) return -1;
        val = (val << 8) | acc;
        if (oct < 3) {
            if (i >= n || s[i] != '.') return -1;
            i++;
        }
    }
    if (i != n) return -1;
    *out = val;
    return 0;
}

/* 0 skip, 1 one address, -1 a line that is not a comment or an address. */
static int take_line(const unsigned char *s, unsigned n, unsigned *ip) {
    unsigned b = 0;
    unsigned e = n;
    while (b < e && (s[b] == ' ' || s[b] == '\t')) b++;
    while (e > b && (s[e - 1] == ' ' || s[e - 1] == '\t')) e--;
    if (b == e || s[b] == '#') return 0;
    if (parse_ipv4(s + b, e - b, ip) != 0) return -1;
    return 1;
}

int spam_parse(unsigned *dst, unsigned cap, const unsigned char *text, unsigned n) {
    unsigned i = 0;
    unsigned count = 0;
    int saw_bad = 0;
    unsigned a;
    if (!dst || !cap) return -1;
    if (!text) return n ? -1 : 0;
    while (i < n) {
        unsigned start = i;
        unsigned ip = 0;
        int kind;
        while (i < n && text[i] != '\n' && text[i] != '\r') i++;
        kind = take_line(text + start, i - start, &ip);
        if (kind < 0) saw_bad = 1;
        else if (kind > 0 && ip != 0 && count < cap) {
            unsigned k;
            int seen = 0;
            for (k = 0; k < count; k++) {
                if (dst[k] == ip) {
                    seen = 1;
                    break;
                }
            }
            if (!seen) dst[count++] = ip;
        }
        if (i < n && text[i] == '\r') i++;
        if (i < n && text[i] == '\n') i++;
    }
    if (!count && saw_bad) return -1;
    for (a = 1; a < count; a++) {
        unsigned v = dst[a];
        unsigned b = a;
        while (b && dst[b - 1] > v) {
            dst[b] = dst[b - 1];
            b--;
        }
        dst[b] = v;
    }
    return (int)count;
}

int spam_publish(struct spam_state *st, const unsigned char *text, unsigned n) {
    unsigned tmp[SPAM_MAX];
    int c;
    unsigned dst;
    unsigned i;
    if (!st) return -1;
    c = spam_parse(tmp, SPAM_MAX, text, n);
    if (c < 0) return -1;
    dst = (st->cur ^ 1u) & 1u;
    for (i = 0; i < (unsigned)c; i++) st->ip[dst][i] = tmp[i];
    *(volatile unsigned *)&st->n[dst] = (unsigned)c;
    __asm__ __volatile__("" ::: "memory");
    *(volatile unsigned *)&st->cur = dst;
    return c;
}

int spam_hit(unsigned ip, const struct spam_state *st) {
    unsigned cur;
    unsigned n;
    unsigned lo;
    unsigned hi;
    const unsigned *tab;
    if (!st || !ip) return 0;
    if (!*(volatile unsigned *)&st->on) return 0;
    cur = *(volatile unsigned *)&st->cur;
    if (cur > 1u) return 0;
    n = *(volatile unsigned *)&st->n[cur];
    if (!n || n > SPAM_MAX) return 0;
    tab = st->ip[cur];
    lo = 0;
    hi = n;
    while (lo < hi) {
        unsigned mid = lo + (hi - lo) / 2u;
        unsigned v = tab[mid];
        if (v == ip) return 1;
        if (v < ip) lo = mid + 1u;
        else hi = mid;
    }
    return 0;
}

/* One public list. Not routed through url_ok, and not a general https allowance. */
static const char SPAM_URL[] = "https://content.hl2dm.org/spamfilter/RogueIPs.txt";

enum { SPAM_BODY = 65536 };

static int spam_load_cache(const struct upd_host *host, struct spam_state *st) {
    unsigned short path[PATH_CAP];
    unsigned char *buf;
    unsigned n = 0;
    int c;
    if (!host->read_file) return -1;
    if (path_join(path, host->game, "\\cfg\\insfix_spam.list") != 0) return -1;
    buf = (unsigned char *)host->alloc(host->ctx, SPAM_BODY);
    if (!buf) return -1;
    if (host->read_file(host->ctx, path, buf, SPAM_BODY, &n) != 0 || n == 0) {
        host->release(host->ctx, buf);
        return -1;
    }
    c = spam_publish(st, buf, n);
    host->release(host->ctx, buf);
    return c < 0 ? -1 : 0;
}

/* 0 published a list, including an intentional empty one. -1 left the
   previous list in place. */
static int spam_fetch(const struct upd_host *host, struct spam_state *st) {
    unsigned short path[PATH_CAP];
    unsigned char *buf;
    unsigned n = 0;
    int c;
    buf = (unsigned char *)host->alloc(host->ctx, SPAM_BODY);
    if (!buf) return -1;
    if (host->fetch(host->ctx, SPAM_URL, buf, SPAM_BODY, &n) != 0 || n == 0) {
        host->release(host->ctx, buf);
        return -1;
    }
    c = spam_publish(st, buf, n);
    if (c >= 0 && path_join(path, host->game, "\\cfg\\insfix_spam.list") == 0)
        host->write_file(host->ctx, path, buf, n);
    host->release(host->ctx, buf);
    return c < 0 ? -1 : 0;
}

void spam_boot(const struct upd_host *host, struct spam_state *st, int boot) {
    unsigned short path[PATH_CAP];
    unsigned char byte[8];
    unsigned got = 0;
    unsigned cur;
    unsigned n;
    if (!host || !st || !host->alloc || !host->release || !host->fetch)
        return;
    if (boot) {
        /* One stored byte. '0' is the only off. Absence is on, so the
           default survives a missing file and an update does not reset it. */
        int off = 0;
        if (host->read_file &&
            path_join(path, host->game, "\\cfg\\insfix_spam.cfg") == 0 &&
            host->read_file(host->ctx, path, byte, sizeof byte, &got) == 0 &&
            got >= 1 && byte[0] == '0')
            off = 1;
        if (off) {
            *(volatile unsigned *)&st->on = 0;
            return;
        }
        *(volatile unsigned *)&st->on = 1;
        spam_load_cache(host, st);
    }
    if (spam_fetch(host, st) == 0 || boot) return;
    cur = *(volatile unsigned *)&st->cur;
    if (cur > 1u) return;
    n = *(volatile unsigned *)&st->n[cur];
    if (n == 0) spam_load_cache(host, st);
}

static int mem_has(const unsigned char *p, unsigned n, const char *lit) {
    unsigned ln = 0;
    unsigned i;
    unsigned j;
    while (lit[ln]) ln++;
    if (ln == 0 || n < ln) return 0;
    for (i = 0; i + ln <= n; i++) {
        for (j = 0; j < ln; j++) {
            if (p[i + j] != (unsigned char)lit[j]) break;
        }
        if (j == ln) return 1;
    }
    return 0;
}

static int file_matches(const struct upd_host *host, const char *rel,
                       const unsigned char *want, unsigned n) {
    unsigned char *buf;
    unsigned got = 0;
    unsigned i;
    unsigned short path[PATH_CAP];
    if (!host->read_file || !host->alloc || !host->release) return 0;
    if (path_join(path, host->game, rel) != 0) return 0;
    buf = (unsigned char *)host->alloc(host->ctx, n + 1);
    if (!buf) return 0;
    if (host->read_file(host->ctx, path, buf, n + 1, &got) != 0 || got != n) {
        host->release(host->ctx, buf);
        return 0;
    }
    for (i = 0; i < n; i++) {
        if (buf[i] != want[i]) {
            host->release(host->ctx, buf);
            return 0;
        }
    }
    host->release(host->ctx, buf);
    return 1;
}

static int status_is(const struct upd_host *host, const char *state) {
    unsigned char buf[256];
    unsigned got = 0;
    unsigned short path[PATH_CAP];
    char key[40];
    unsigned n = 0;
    if (!host->read_file) return 0;
    if (path_join(path, host->game, "\\html\\update_status.js") != 0) return 0;
    if (host->read_file(host->ctx, path, buf, sizeof buf, &got) != 0 || got == 0) return 0;
    n = copy_lit(key, sizeof key, 0, "window.UPDATE_STATE=\"");
    n = copy_lit(key, sizeof key, n, state);
    n = copy_lit(key, sizeof key, n, "\"");
    if (n >= sizeof key) return 0;
    key[n] = 0;
    return mem_has(buf, got, key);
}

void res_boot(const struct upd_host *host) {
    int wrote = 0;
    if (!host || !host->write_file) return;
    if (!file_matches(host, "\\custom\\insfix\\resource\\ui\\gameui\\basemodpanel.res",
                      RES_MENU, sizeof RES_MENU)) {
        if (install_file(host, "\\custom\\insfix\\resource\\ui\\gameui\\basemodpanel.res",
                         "\\custom\\insfix\\resource\\ui\\gameui\\basemodpanel.res.new",
                         RES_MENU, sizeof RES_MENU) != 0)
            return;
        wrote = 1;
    }
    if (!file_matches(host, "\\custom\\insfix\\resource\\ui\\gameui\\options.res",
                      RES_OPT, sizeof RES_OPT)) {
        if (install_file(host, "\\custom\\insfix\\resource\\ui\\gameui\\options.res",
                         "\\custom\\insfix\\resource\\ui\\gameui\\options.res.new",
                         RES_OPT, sizeof RES_OPT) != 0)
            return;
        wrote = 1;
    }
    if (!file_matches(host, "\\custom\\insfix\\resource\\ui\\gameui\\gamesettings.res",
                      RES_GAME, sizeof RES_GAME)) {
        if (install_file(host, "\\custom\\insfix\\resource\\ui\\gameui\\gamesettings.res",
                         "\\custom\\insfix\\resource\\ui\\gameui\\gamesettings.res.new",
                         RES_GAME, sizeof RES_GAME) != 0)
            return;
        wrote = 1;
    }
    /* The folder is mounted on the next launch. Ask for that restart only
       when this build is already the current one. A newer offer stays. */
    if (wrote && status_is(host, "same")) write_status(host, "ready", 0);
}

int upd_run(const struct upd_host *host, int full, struct news_source *pending) {
    struct scratch *sc;
    struct man_info man;
    struct zip_got got;
    unsigned zip_n = 0;
    unsigned char *zip = 0;
    unsigned short dll_new[PATH_CAP];
    int swapped;
    int looked;
    int wrote_dll = 0;
    int rc = -1;
    const char *offered = 0;
    struct news_source source = {0};

    if (!host || !host->game || !host->alloc || !host->release || !host->fetch ||
        !host->write_file || !host->move_file || !host->delete_file || !host->exists)
        return -1;

    if (!full) {
        swapped = swap_dll(host);
        if (swapped < 0) {
            write_status(host, "fail", 0);
            return -1;
        }
        if (swapped != 0) {
            write_status(host, "ready", 0);
            return swapped;
        }
        sc = (struct scratch *)host->alloc(host->ctx, sizeof *sc);
        if (!sc) {
            write_status(host, "fail", 0);
            return -1;
        }
        looked = load_manifest(host, sc, &man, source.url, sizeof source.url, source.sig, sizeof source.sig);
        if (looked == 0 && pending) *pending = source;
        host->release(host->ctx, sc);
        if (looked > 0) {
            write_status(host, "down", 0);
            return 0;
        }
        if (looked < 0) {
            write_status(host, "fail", 0);
            return -1;
        }
        if (man.version <= UPD_VERSION) {
            write_status(host, "same", 0);
            return 0;
        }
        /* Leave the newer build on the Update button. The click installs it. */
        write_status(host, "idle", man.label);
        return 0;
    }

    /* Write busy before any network so a status file can show the
       download is running. The page itself does not. */
    write_status(host, "busy", 0);
    sc = (struct scratch *)host->alloc(host->ctx, sizeof *sc);
    if (!sc) {
        write_status(host, "fail", 0);
        return -1;
    }
    looked = load_manifest(host, sc, &man, source.url, sizeof source.url, source.sig, sizeof source.sig);
    if (looked > 0) {
        host->release(host->ctx, sc);
        write_status(host, "down", 0);
        return 0;
    }
    if (looked < 0) goto bad;
    if (pending) *pending = source;
    if (man.version <= UPD_VERSION) {
        write_status(host, "same", 0);
        rc = 0;
        goto out;
    }
    write_status(host, "busy", man.label);
    offered = man.label;
    zip = (unsigned char *)host->alloc(host->ctx, man.size);
    if (!zip) goto bad;
    if (host->fetch(host->ctx, man.url, zip, man.size, &zip_n) != 0 || zip_n != man.size)
        goto bad;
    sha256(sc->hash, zip, zip_n);
    if (hex_eq(sc->hash, man.sha) != 0) goto bad;
    if (zip_take(zip, zip_n, &got) != 0) goto bad;
    if (path_join(dll_new, host->game, "\\bin\\client.dll.new") != 0) goto bad;
    if (host->write_file(host->ctx, dll_new, got.dll, got.dll_n) != 0) goto bad;
    wrote_dll = 1;
    if (install_html(host, got.html, got.html_n) != 0) goto bad;
    if (got.menu_res &&
        install_file(host, "\\custom\\insfix\\resource\\ui\\gameui\\basemodpanel.res",
                     "\\custom\\insfix\\resource\\ui\\gameui\\basemodpanel.res.new",
                     got.menu_res, got.menu_res_n) != 0)
        goto bad;
    if (got.opt_res &&
        install_file(host, "\\custom\\insfix\\resource\\ui\\gameui\\options.res",
                     "\\custom\\insfix\\resource\\ui\\gameui\\options.res.new",
                     got.opt_res, got.opt_res_n) != 0)
        goto bad;
    if (got.game_res &&
        install_file(host, "\\custom\\insfix\\resource\\ui\\gameui\\gamesettings.res",
                     "\\custom\\insfix\\resource\\ui\\gameui\\gamesettings.res.new",
                     got.game_res, got.game_res_n) != 0)
        goto bad;
    swapped = swap_dll(host);
    if (swapped == 1 || swapped == 2) {
        write_status(host, "ready", man.label);
        rc = swapped;
        goto out;
    }
bad:
    fail(host, wrote_dll, offered);
    rc = -1;
out:
    if (zip) host->release(host->ctx, zip);
    host->release(host->ctx, sc);
    return rc;
}
