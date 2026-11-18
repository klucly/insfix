/* Signed update check.
   TEMPORARY TEST KEY. The public key and the manifest URL are generated
   into upd_embed.h from update/keys. Replace that key before any real
   release. The page never chooses the download. This code asks only for
   the baked sources, checks the signature, then uses the URL inside it.
   A dev flag file is tried first, then the GitHub release, then the
   public server. A source that does not verify is skipped. HTTPS is
   accepted only for the GitHub host. The page never chooses a URL. */

#include "upd.h"
#include "upd_embed.h"

extern int crypto_sign_ed25519_tweet_open(unsigned char *m, unsigned long long *mlen,
                                          const unsigned char *sm, unsigned long long n,
                                          const unsigned char *pk);
void sha256(unsigned char out[32], const unsigned char *in, unsigned long long n);
void blake2b_512(unsigned char out[64], const unsigned char *in, unsigned long long n);

enum {
    MAN_CAP = 4096,
    NEWS_CAP = 32768,
    SIG_CAP = 2048,
    ZIP_CAP = 12u * 1024u * 1024u,
    HTML_CAP = 256u * 1024u,
    PATH_CAP = 520,
    LABEL_CAP = 48,
    COMMENT_CAP = 256
};

struct scratch {
    unsigned char man[MAN_CAP];
    unsigned char news[NEWS_CAP];
    unsigned char sig[SIG_CAP];
    unsigned char sm[NEWS_CAP + 64];
    unsigned char opened[NEWS_CAP + 64];
    unsigned char gmsg[64 + COMMENT_CAP];
    unsigned char pre[64];
    unsigned char hash[32];
    unsigned char sigbin[74];
    unsigned char gsig[64];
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

static int b64val(int c) {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '+') return 62;
    if (c == '/') return 63;
    return -1;
}

static int b64dec(const unsigned char *s, unsigned len, unsigned char *out, unsigned cap,
                  unsigned *outn) {
    unsigned n = 0;
    unsigned i;
    if (len == 0 || (len & 3u) != 0) return -1;
    for (i = 0; i < len; i += 4) {
        int a, b, c, d, pad = 0;
        a = b64val(s[i]);
        b = b64val(s[i + 1]);
        if (a < 0 || b < 0) return -1;
        if (s[i + 2] == '=') {
            c = 0;
            pad = 2;
            if (s[i + 3] != '=') return -1;
        } else {
            c = b64val(s[i + 2]);
            if (c < 0) return -1;
            if (s[i + 3] == '=') pad = 1;
        }
        if (pad == 2) d = 0;
        else if (pad == 1) d = 0;
        else {
            d = b64val(s[i + 3]);
            if (d < 0) return -1;
        }
        if (pad && i + 4 != len) return -1;
        if (n >= cap) return -1;
        out[n++] = (unsigned char)((a << 2) | (b >> 4));
        if (pad == 2) break;
        if (n >= cap) return -1;
        out[n++] = (unsigned char)(((b & 15) << 4) | (c >> 2));
        if (pad == 1) break;
        if (n >= cap) return -1;
        out[n++] = (unsigned char)(((c & 3) << 6) | d);
    }
    *outn = n;
    return 0;
}

static int ed_ok(struct scratch *sc, const unsigned char sig[64], const unsigned char *msg,
                 unsigned n, const unsigned char pk[32]) {
    unsigned long long mlen = 0;
    unsigned i;
    if (n > NEWS_CAP) return -1;
    for (i = 0; i < 64; i++) sc->sm[i] = sig[i];
    for (i = 0; i < n; i++) sc->sm[64 + i] = msg[i];
    if (crypto_sign_ed25519_tweet_open(sc->opened, &mlen, sc->sm,
                                       (unsigned long long)n + 64, pk) != 0)
        return -1;
    if (mlen != n) return -1;
    return 0;
}

static const unsigned char *line_end(const unsigned char *p, const unsigned char *end) {
    while (p < end && *p != '\n' && *p != '\r') p++;
    return p;
}

static const unsigned char *skip_eol(const unsigned char *p, const unsigned char *end) {
    if (p < end && *p == '\r') p++;
    if (p < end && *p == '\n') p++;
    return p;
}

static int has_prefix(const unsigned char *p, unsigned n, const char *lit) {
    unsigned i;
    for (i = 0; lit[i]; i++) {
        if (i >= n || p[i] != (unsigned char)lit[i]) return 0;
    }
    return 1;
}

/* Minisign. "ED" is an ordinary Ed25519 signature over the BLAKE2b-512
   of the file. "Ed" is the legacy signature over the raw file. The global
   signature covers the 64-byte file signature plus the trusted comment
   with the prefix and the newline removed. */
static int verify_sig(struct scratch *sc, const unsigned char *msg, unsigned msg_n,
                      const unsigned char *file, unsigned file_n) {
    const char *untrusted = "untrusted comment: ";
    const char *trusted = "trusted comment: ";
    const unsigned char *end = file + file_n;
    const unsigned char *p = file;
    const unsigned char *ls;
    const unsigned char *le;
    const unsigned char *comment;
    unsigned comment_n;
    unsigned sig_n = 0;
    unsigned gsig_n = 0;
    unsigned i;
    unsigned tr_len;

    ls = p;
    le = line_end(ls, end);
    if (!has_prefix(ls, (unsigned)(le - ls), untrusted)) return -1;
    p = skip_eol(le, end);

    ls = p;
    le = line_end(ls, end);
    if (b64dec(ls, (unsigned)(le - ls), sc->sigbin, sizeof sc->sigbin, &sig_n) != 0) return -1;
    if (sig_n != 74) return -1;
    p = skip_eol(le, end);

    ls = p;
    le = line_end(ls, end);
    tr_len = lit_len(trusted);
    if (!has_prefix(ls, (unsigned)(le - ls), trusted)) return -1;
    comment = ls + tr_len;
    comment_n = (unsigned)(le - comment);
    if (comment_n > COMMENT_CAP) return -1;
    p = skip_eol(le, end);

    ls = p;
    le = line_end(ls, end);
    if (b64dec(ls, (unsigned)(le - ls), sc->gsig, sizeof sc->gsig, &gsig_n) != 0) return -1;
    if (gsig_n != 64) return -1;
    p = skip_eol(le, end);
    if (p != end) return -1;

    for (i = 0; i < 8; i++) {
        if (sc->sigbin[2 + i] != UPD_KEYNUM[i]) return -1;
    }
    if (sc->sigbin[0] == 'E' && sc->sigbin[1] == 'D') {
        blake2b_512(sc->pre, msg, msg_n);
        if (ed_ok(sc, sc->sigbin + 10, sc->pre, 64, UPD_PK) != 0) return -1;
    } else if (sc->sigbin[0] == 'E' && sc->sigbin[1] == 'd') {
        if (ed_ok(sc, sc->sigbin + 10, msg, msg_n, UPD_PK) != 0) return -1;
    } else {
        return -1;
    }
    for (i = 0; i < 64; i++) sc->gmsg[i] = sc->sigbin[10 + i];
    for (i = 0; i < comment_n; i++) sc->gmsg[64 + i] = comment[i];
    return ed_ok(sc, sc->gsig, sc->gmsg, 64 + comment_n, UPD_PK);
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

static int install_html(const struct upd_host *host, const void *data, unsigned n) {
    unsigned short fin[PATH_CAP];
    unsigned short tmp[PATH_CAP];
    if (path_join(fin, host->game, "\\html\\news_home.html") != 0) return -1;
    if (path_join(tmp, host->game, "\\html\\news_home.html.new") != 0) return -1;
    if (host->write_file(host->ctx, tmp, data, n) != 0) return -1;
    if (host->move_file(host->ctx, tmp, fin) != 0) {
        host->delete_file(host->ctx, tmp);
        if (host->write_file(host->ctx, fin, data, n) != 0) return -1;
    }
    return 0;
}

static void fail(const struct upd_host *host, int wrote_dll) {
    unsigned short neu[PATH_CAP];
    unsigned short html[PATH_CAP];
    write_status(host, "fail", 0);
    /* A client.dll.new left by an earlier successful check stays put.
       Only the file this attempt wrote is removed. */
    if (wrote_dll && path_join(neu, host->game, "\\bin\\client.dll.new") == 0)
        host->delete_file(host->ctx, neu);
    if (path_join(html, host->game, "\\html\\news_home.html.new") == 0)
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

/* http is the public server and the dev server. https is the GitHub
   release only. Any other https host is rejected. */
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

static int dev_base(const struct upd_host *host, char *dst, unsigned cap) {
    unsigned short path[PATH_CAP];
    if (!host->discover) return -1;
    if (path_join(path, host->game, "\\insfix.dev") != 0) return -1;
    if (host->exists(host->ctx, path) != 1) return -1;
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

/* 0 is a verified manifest. 1 is no answer. -1 is a bad signature or body
   from every source that answered. Dev, then GitHub, then the public server.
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
        join_url(sig_url, sizeof sig_url, base, "/manifest.json.minisig") == 0) {
        r = try_source(host, sc, man, man_url, sig_url);
        if (r == 0) {
            if (join_url(news_url, news_cap, base, "/news.json") != 0) news_url[0] = 0;
            if (join_url(news_sig, news_sig_cap, base, "/news.json.minisig") != 0)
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
    r = try_source(host, sc, man, UPD_MANIFEST_URL, UPD_SIG_URL);
    if (r == 0) {
        copy_str(news_url, news_cap, UPD_NEWS_URL);
        copy_str(news_sig, news_sig_cap, UPD_NEWS_SIG);
        return 0;
    }
    if (r < 0) saw_bad = 1;
    return saw_bad ? -1 : 1;
}

int upd_run(const struct upd_host *host, int full) {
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
    char news_url[220];
    char news_sig[220];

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
        looked = load_manifest(host, sc, &man, news_url, sizeof news_url, news_sig, sizeof news_sig);
        if (looked == 0) pull_news(host, sc, news_url, news_sig);
        host->release(host->ctx, sc);
        if (looked > 0) {
            write_status(host, "idle", 0);
            return 0;
        }
        if (looked < 0) {
            write_status(host, "fail", 0);
            return -1;
        }
        /* A newer manifest stays on Update and shows that build's title.
           The click downloads it. */
        if (man.version <= UPD_VERSION) {
            write_status(host, "same", 0);
            return 0;
        }
        write_status(host, "idle", man.label);
        return 0;
    }

    /* The page polls this file. Write busy before any network so the
       button can change while the download is still running. */
    write_status(host, "busy", 0);
    sc = (struct scratch *)host->alloc(host->ctx, sizeof *sc);
    if (!sc) {
        write_status(host, "fail", 0);
        return -1;
    }
    if (load_manifest(host, sc, &man, news_url, sizeof news_url, news_sig, sizeof news_sig) != 0)
        goto bad;
    pull_news(host, sc, news_url, news_sig);
    if (man.version <= UPD_VERSION) {
        write_status(host, "same", 0);
        rc = 0;
        goto out;
    }
    write_status(host, "busy", man.label);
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
    swapped = swap_dll(host);
    if (swapped == 1 || swapped == 2) {
        write_status(host, "ready", man.label);
        rc = swapped;
        goto out;
    }
bad:
    fail(host, wrote_dll);
    rc = -1;
out:
    if (zip) host->release(host->ctx, zip);
    host->release(host->ctx, sc);
    return rc;
}
