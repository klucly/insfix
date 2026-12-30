/* Host checks for the updater. Not linked into client.dll. */
#include "upd.h"
#include "upd_embed.h"
#include "tweetnacl.h"

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

void sha256(unsigned char out[32], const unsigned char *in, unsigned long long n);
void blake2b_512(unsigned char out[64], const unsigned char *in, unsigned long long n);

void randombytes(unsigned char *p, unsigned long long n) {
    (void)p;
    (void)n;
    fprintf(stderr, "randombytes was called\n");
    exit(1);
}

static int g_fail, live_buffers;

static void expect(int cond, const char *what) {
    if (!cond) {
        fprintf(stderr, "fail: %s\n", what);
        g_fail = 1;
    }
}

static int hex_eq(const unsigned char *raw, unsigned n, const char *hex) {
    static const char *digits = "0123456789abcdef";
    unsigned i;
    for (i = 0; i < n; i++) {
        if (hex[i * 2] != digits[raw[i] >> 4]) return 0;
        if (hex[i * 2 + 1] != digits[raw[i] & 15]) return 0;
    }
    return hex[n * 2] == 0;
}

static int rfc_verify(const unsigned char *pk, const unsigned char *sig,
                      const unsigned char *msg, unsigned n) {
    unsigned char sm[128];
    unsigned char out[128];
    unsigned long long mlen = 0;
    if (n + 64 > sizeof sm) return -1;
    memcpy(sm, sig, 64);
    if (n) memcpy(sm + 64, msg, n);
    if (crypto_sign_open(out, &mlen, sm, n + 64, pk) != 0) return -1;
    if (mlen != n) return -1;
    if (n && memcmp(out, msg, n) != 0) return -1;
    return 0;
}

static void test_crypto(void) {
    unsigned char dig[64];
    unsigned char pk1[32] = {
        0xd7, 0x5a, 0x98, 0x01, 0x82, 0xb1, 0x0a, 0xb7, 0xd5, 0x4b, 0xfe, 0xd3, 0xc9, 0x64, 0x07, 0x3a,
        0x0e, 0xe1, 0x72, 0xf3, 0xda, 0xa6, 0x23, 0x25, 0xaf, 0x02, 0x1a, 0x68, 0xf7, 0x07, 0x51, 0x1a
    };
    unsigned char sig1[64] = {
        0xe5, 0x56, 0x43, 0x00, 0xc3, 0x60, 0xac, 0x72, 0x90, 0x86, 0xe2, 0xcc, 0x80, 0x6e, 0x82, 0x8a,
        0x84, 0x87, 0x7f, 0x1e, 0xb8, 0xe5, 0xd9, 0x74, 0xd8, 0x73, 0xe0, 0x65, 0x22, 0x49, 0x01, 0x55,
        0x5f, 0xb8, 0x82, 0x15, 0x90, 0xa3, 0x3b, 0xac, 0xc6, 0x1e, 0x39, 0x70, 0x1c, 0xf9, 0xb4, 0x6b,
        0xd2, 0x5b, 0xf5, 0xf0, 0x59, 0x5b, 0xbe, 0x24, 0x65, 0x51, 0x41, 0x43, 0x8e, 0x7a, 0x10, 0x0b
    };
    unsigned char pk2[32] = {
        0x3d, 0x40, 0x17, 0xc3, 0xe8, 0x43, 0x89, 0x5a, 0x92, 0xb7, 0x0a, 0xa7, 0x4d, 0x1b, 0x7e, 0xbc,
        0x9c, 0x98, 0x2c, 0xcf, 0x2e, 0xc4, 0x96, 0x8c, 0xc0, 0xcd, 0x55, 0xf1, 0x2a, 0xf4, 0x66, 0x0c
    };
    unsigned char sig2[64] = {
        0x92, 0xa0, 0x09, 0xa9, 0xf0, 0xd4, 0xca, 0xb8, 0x72, 0x0e, 0x82, 0x0b, 0x5f, 0x64, 0x25, 0x40,
        0xa2, 0xb2, 0x7b, 0x54, 0x16, 0x50, 0x3f, 0x8f, 0xb3, 0x76, 0x22, 0x23, 0xeb, 0xdb, 0x69, 0xda,
        0x08, 0x5a, 0xc1, 0xe4, 0x3e, 0x15, 0x99, 0x6e, 0x45, 0x8f, 0x36, 0x13, 0xd0, 0xf1, 0x1d, 0x8c,
        0x38, 0x7b, 0x2e, 0xae, 0xb4, 0x30, 0x2a, 0xee, 0xb0, 0x0d, 0x29, 0x16, 0x12, 0xbb, 0x0c, 0x00
    };
    unsigned char many[200];
    unsigned i;
    sha256(dig, (const unsigned char *)"", 0);
    expect(hex_eq(dig, 32, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"), "sha256 empty");
    sha256(dig, (const unsigned char *)"abc", 3);
    expect(hex_eq(dig, 32, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"), "sha256 abc");
    for (i = 0; i < 200; i++) many[i] = 'a';
    sha256(dig, many, 200);
    expect(hex_eq(dig, 32, "c2a908d98f5df987ade41b5fce213067efbcc21ef2240212a41e54b5e7c28ae5"), "sha256 200");
    blake2b_512(dig, (const unsigned char *)"", 0);
    expect(hex_eq(dig, 64, "786a02f742015903c6c6fd852552d272912f4740e15847618a86e217f71f5419d25e1031afee585313896444934eb04b903a685b1448b755d56f701afe9be2ce"), "blake empty");
    blake2b_512(dig, (const unsigned char *)"abc", 3);
    expect(hex_eq(dig, 64, "ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923"), "blake abc");
    blake2b_512(dig, many, 200);
    expect(hex_eq(dig, 64, "932355851d75f09c18646a9da87c25e055bc57f113121ad1ec63d45e7a1d62ab9133f8b7d1d7de9e0afa784eb6a8a11d78683013d0a672611f17668d9577d209"), "blake 200");
    expect(rfc_verify(pk1, sig1, (const unsigned char *)"", 0) == 0, "rfc 8032 empty");
    expect(rfc_verify(pk2, sig2, (const unsigned char *)"r", 1) == 0, "rfc 8032 r");
    sig1[0] ^= 1;
    expect(rfc_verify(pk1, sig1, (const unsigned char *)"", 0) != 0, "rfc 8032 rejects a flipped signature");
}

static void put_wide(unsigned short *dst, const char *s) {
    unsigned i;
    for (i = 0; s[i]; i++) dst[i] = (unsigned char)s[i];
    dst[i] = 0;
}

static int wide_eq(const unsigned short *w, const char *s) {
    unsigned i = 0;
    while (s[i]) {
        if (w[i] != (unsigned char)s[i]) return 0;
        i++;
    }
    return w[i] == 0;
}

static unsigned cstr_len(const char *s) {
    unsigned n = 0;
    while (s[n]) n++;
    return n;
}

static void test_transport(void) {
    unsigned short host[128], path[200];
    unsigned port = 0;
    int secure = 0;
    const char reply[] = "INSFIX http://dev.local:8765\r\n";
    char address[180];
    expect(!upd_split_url("https://github.com/a?b", host, path, &port, &secure)
           && secure == 1 && port == 443 && !memcmp(host, u"github.com", sizeof u"github.com")
           && !memcmp(path, u"/a?b", sizeof u"/a?b"), "HTTPS defaults and UTF-16 strings");
    expect(!upd_split_url("http://dev/", host, path, &port, &secure)
           && !secure && port == 80 && path[0] == '/' && !path[1], "HTTP root");
    expect(!upd_split_url("http://dev:0008765/feed", host, path, &port, &secure)
           && !secure && port == 8765, "dev port");
    expect(!upd_split_url("https://dev:65535/", host, path, &port, &secure)
           && secure && port == 65535, "maximum port");
    const char *invalid[] = {"http://dev:0/", "http://dev:/", "http://dev:65536/",
                             "http://dev", "https://a@b/", "http:///a", "http://dev/a b"};
    for (unsigned i = 0; i < sizeof invalid / sizeof *invalid; ++i)
        expect(upd_split_url(invalid[i], host, path, &port, &secure) == -1, invalid[i]);
    expect(!upd_beacon(reply, sizeof reply - 1, address, sizeof address)
           && !strcmp(address, "http://dev.local:8765"), "discovery line");
    expect(!upd_beacon(reply, sizeof reply - 3, address, sizeof address)
           && !strcmp(address, "http://dev.local:8765"), "discovery byte count");
    expect(upd_beacon(reply, sizeof reply - 1, address, strlen("http://dev.local:8765")),
           "discovery output needs space for NUL");
    expect(upd_beacon(reply, 14, address, sizeof address), "incomplete discovery reply");
}

static void test_game_dir(void) {
    unsigned short mod[80];
    unsigned short out[80];
    const char *win = "C:\\Games\\insurgency\\bin\\client.dll";
    const char *nix = "/tmp/insurgency/bin/CLIENT.DLL";
    const char *bad = "C:\\Games\\insurgency\\bin\\other.dll";
    put_wide(mod, win);
    expect(upd_parent_game(out, 80, mod, cstr_len(win)) == 0, "windows game dir");
    expect(wide_eq(out, "C:\\Games\\insurgency"), "windows game dir text");
    put_wide(mod, nix);
    expect(upd_parent_game(out, 80, mod, cstr_len(nix)) == 0, "slash game dir");
    expect(wide_eq(out, "/tmp/insurgency"), "slash game dir text");
    put_wide(mod, bad);
    expect(upd_parent_game(out, 80, mod, cstr_len(bad)) != 0, "rejects a different dll name");
}

struct fake {
    char game[512];
    char www[512];
    int writes;
    int fetches;
    int zip_fetches;
    unsigned revision[2];
    int saw_busy;
    char busy_label[96];
};

static void wide_path(char *dst, size_t cap, const unsigned short *w) {
    size_t n = 0;
    while (w[n] && n + 1 < cap) {
        unsigned short c = w[n];
        if (c == '\\') c = '/';
        dst[n++] = (char)(c > 127 ? '?' : c);
    }
    dst[n] = 0;
}

static void mkdir_parent(const char *path) {
    char tmp[700];
    size_t len = strlen(path);
    size_t i;
    if (len >= sizeof tmp) return;
    memcpy(tmp, path, len + 1);
    for (i = 1; i < len; i++) {
        if (tmp[i] != '/') continue;
        tmp[i] = 0;
        mkdir(tmp, 0755);
        tmp[i] = '/';
    }
}

static int url_path(struct fake *f, const char *url, char *dst, size_t cap) {
    const char *p = strstr(url, "://");
    const char *slash;
    if (!p) return -1;
    slash = strchr(p + 3, '/');
    if (!slash || strstr(slash, "..")) return -1;
    if (snprintf(dst, cap, "%s%s", f->www, slash) >= (int)cap) return -1;
    return 0;
}

static void *f_alloc(void *ctx, unsigned n) {
    (void)ctx;
    void *p = calloc(1, n ? n : 1);
    if (p) ++live_buffers;
    return p;
}

static void f_release(void *ctx, void *p) {
    (void)ctx;
    if (p) --live_buffers;
    free(p);
}

static int ends_with(const char *url, const char *tail) {
    size_t n = strlen(url);
    size_t t = strlen(tail);
    return n >= t && strcmp(url + n - t, tail) == 0;
}

static int url_is_meta(const char *url) {
    if (ends_with(url, "manifest.json.insig")) return 1;
    if (ends_with(url, "manifest.json")) return 1;
    if (ends_with(url, "news.json.insig")) return 1;
    if (ends_with(url, "news.json")) return 1;
    return 0;
}

static int f_discover(void *ctx, char *url, unsigned cap) {
    struct fake *f = (struct fake *)ctx;
    char path[700];
    FILE *fp;
    size_t n;
    if (snprintf(path, sizeof path, "%s/insfix.dev", f->game) >= (int)sizeof path) return 1;
    fp = fopen(path, "rb");
    if (!fp) return 1;
    if (!fgets(url, (int)cap, fp)) {
        fclose(fp);
        return 1;
    }
    fclose(fp);
    n = strlen(url);
    while (n && (url[n - 1] == '\n' || url[n - 1] == '\r')) url[--n] = 0;
    return n ? 0 : 1;
}

static int f_fetch(void *ctx, const char *url, unsigned char *dst, unsigned cap, unsigned *out) {
    struct fake *f = (struct fake *)ctx;
    char path[700];
    FILE *fp;
    long sz;
    f->fetches++;
    if (!url_is_meta(url)) {
        f->zip_fetches++;
        if (getenv("INSFIX_TEST_SWITCH_TWICE")) f->revision[0] += 2;
    }
    if (url_path(f, url, path, sizeof path) != 0) return -1;
    if (getenv("INSFIX_TEST_PREVIEW_OFFLINE") && strstr(url, "/insfix-prerelease/")) return -1;
    fp = fopen(path, "rb");
    if (!fp) return errno == ENOENT ? 404 : -1;
    if (fseek(fp, 0, SEEK_END) != 0) {
        fclose(fp);
        return -1;
    }
    sz = ftell(fp);
    if (sz < 0 || (unsigned)sz > cap) {
        fclose(fp);
        return -1;
    }
    rewind(fp);
    if (sz && fread(dst, 1, (size_t)sz, fp) != (size_t)sz) {
        fclose(fp);
        return -1;
    }
    fclose(fp);
    *out = (unsigned)sz;
    return 0;
}

static void note_status(struct fake *f, const void *data, unsigned n) {
    char buf[512];
    char *p;
    unsigned i;
    if (!data || !n) return;
    if (n >= sizeof buf) n = (unsigned)sizeof buf - 1;
    memcpy(buf, data, n);
    buf[n] = 0;
    p = strstr(buf, "window.UPDATE_STATE=\"");
    if (!p) return;
    p += strlen("window.UPDATE_STATE=\"");
    if (strncmp(p, "busy\"", 5) != 0) return;
    f->saw_busy = 1;
    p = strstr(buf, "window.PATCH_LABEL=\"");
    if (!p) return;
    p += strlen("window.PATCH_LABEL=\"");
    i = 0;
    while (p[i] && p[i] != '"' && i + 1 < sizeof f->busy_label) {
        f->busy_label[i] = p[i];
        i++;
    }
    f->busy_label[i] = 0;
}

static int f_write(void *ctx, const unsigned short *wpath, const void *data, unsigned n) {
    struct fake *f = (struct fake *)ctx;
    char rel[700];
    char path[1024];
    FILE *fp;
    wide_path(rel, sizeof rel, wpath);
    if (snprintf(path, sizeof path, "%s", rel) >= (int)sizeof path) return -1;
    mkdir_parent(path);
    fp = fopen(path, "wb");
    if (!fp) return -1;
    if (n && fwrite(data, 1, n, fp) != n) {
        fclose(fp);
        return -1;
    }
    fclose(fp);
    ++f->writes;
    note_status(f, data, n);
    return 0;
}

static int f_move(void *ctx, const unsigned short *from, const unsigned short *to) {
    struct fake *f = (struct fake *)ctx;
    char a[700], b[700], mark[700];
    struct stat st;
    snprintf(mark, sizeof mark, "%s/.failmove", f->game);
    if (stat(mark, &st) == 0) return -1;
    wide_path(a, sizeof a, from);
    wide_path(b, sizeof b, to);
    if (stat(b, &st) == 0 && unlink(b) != 0) return -1;
    if (rename(a, b) != 0) return -1;
    return 0;
}

static int f_delete(void *ctx, const unsigned short *path) {
    char a[700];
    (void)ctx;
    wide_path(a, sizeof a, path);
    unlink(a);
    return 0;
}

static int f_launch(void *ctx, const unsigned char *image, unsigned n) {
    struct fake *f = ctx;
    if (getenv("INSFIX_TEST_RECOVER")) {
        if (!n) return 1;
        char path[700];
        snprintf(path, sizeof path, "%s/restored.exe", f->game);
        FILE *out = fopen(path, "wb");
        if (!out) return -1;
        int ok = fwrite(image, 1, n, out) == n;
        fclose(out);
        return ok ? 0 : -1;
    }
    return getenv("INSFIX_TEST_NO_HELPER") ? -1 : 0;
}

/* Same rule as the game reader: a file that does not fit is a failure. */
static int f_read(void *ctx, const unsigned short *wpath, unsigned char *dst,
                  unsigned cap, unsigned *out) {
    char path[1024];
    FILE *fp;
    size_t n;
    int extra;
    (void)ctx;
    if (!dst || !out) return -1;
    wide_path(path, sizeof path, wpath);
    fp = fopen(path, "rb");
    if (!fp) return -1;
    n = fread(dst, 1, cap, fp);
    extra = fgetc(fp);
    fclose(fp);
    if (extra != EOF) return -1;
    *out = (unsigned)n;
    return 0;
}

static int f_state(void *ctx, int receipt, unsigned char *dst, unsigned cap, unsigned *out) {
    struct fake *f = ctx;
    char path[700];
    unsigned short wide[700];
    snprintf(path, sizeof path, "%s/../.insfix/%s", f->game, receipt ? "installed" : "track");
    put_wide(wide, path);
    return f_read(ctx, wide, dst, cap, out);
}

static int read_status(const char *game, char *state, size_t cap, const char *want_label) {
    char path[700];
    char buf[512];
    FILE *fp;
    size_t n;
    char *p;
    char ver[64];
    char lab[96];
    if (!want_label) want_label = UPD_LABEL;
    snprintf(path, sizeof path, "%s/html/update_status.js", game);
    fp = fopen(path, "rb");
    if (!fp) return -1;
    n = fread(buf, 1, sizeof buf - 1, fp);
    fclose(fp);
    buf[n] = 0;
    snprintf(ver, sizeof ver, "window.PATCH_VER=%d;", UPD_VERSION);
    if (!strstr(buf, ver)) return -1;
    snprintf(lab, sizeof lab, "window.PATCH_LABEL=\"%s\";", want_label);
    if (!strstr(buf, lab)) return -1;
    p = strstr(buf, "window.UPDATE_STATE=\"");
    if (!p) return -1;
    p += strlen("window.UPDATE_STATE=\"");
    n = 0;
    while (p[n] && p[n] != '"' && n + 1 < cap) {
        state[n] = p[n];
        n++;
    }
    state[n] = 0;
    return p[n] == '"' ? 0 : -1;
}

static int run_mode(int full, const char *game, const char *www, const char *want_state,
                    int want_rc, int want_zip, const char *want_label) {
    struct fake fake;
    struct upd_host host;
    unsigned short game_w[512];
    char state[32];
    int rc;
    unsigned i;
    memset(&fake, 0, sizeof fake);
    memset(&host, 0, sizeof host);
    snprintf(fake.game, sizeof fake.game, "%s", game);
    if (www) snprintf(fake.www, sizeof fake.www, "%s", www);
    if (strlen(game) >= 512) return 1;
    for (i = 0; game[i]; i++) game_w[i] = (unsigned char)game[i];
    game_w[i] = 0;
    host.alloc = f_alloc;
    host.release = f_release;
    host.fetch = f_fetch;
    host.write_file = f_write;
    host.move_file = f_move;
    host.delete_file = f_delete;
    host.launch = f_launch;
    host.read_state = f_state;
    host.track_revision = fake.revision;
    if (getenv("INSFIX_TEST_DELAYED")) fake.revision[0]++;
    host.discover = f_discover;
    host.ctx = &fake;
    host.game = game_w;
    struct news_source pending = {0};
    rc = upd_run(&host, full, &pending);
    if (live_buffers) return 1;
    news_run(&host, &pending);
    if (live_buffers) return 1;
    if (read_status(game, state, sizeof state, want_label) != 0) {
        fprintf(stderr, "status mismatch (rc %d)\n", rc);
        return 1;
    }
    if (rc != want_rc || strcmp(state, want_state) != 0 || fake.zip_fetches != want_zip) {
        fprintf(stderr, "got rc %d state %s zip %d, wanted rc %d state %s zip %d\n",
                rc, state, fake.zip_fetches, want_rc, want_state, want_zip);
        return 1;
    }
    if (full && fake.fetches > 0 && !fake.saw_busy) {
        fprintf(stderr, "click did not write busy\n");
        return 1;
    }
    if (!full && want_zip == 0 && fake.saw_busy) {
        fprintf(stderr, "boot wrote busy\n");
        return 1;
    }
    if (full && want_zip > 0 && !getenv("INSFIX_TEST_SWITCH_TWICE")) {
        const char *expect = want_label ? want_label : UPD_LABEL;
        if (strcmp(fake.busy_label, expect) != 0) {
            fprintf(stderr, "busy label \"%s\", wanted \"%s\"\n", fake.busy_label, expect);
            return 1;
        }
    }
    printf("ok rc %d state %s zip %d\n", rc, state, fake.zip_fetches);
    return 0;
}

static void test_spam(void) {
    unsigned got[8];
    struct spam_state st;
    const char *one = "1.2.3.4\n";
    const char *dup = "10.0.0.1\r\n# comment\n\n10.0.0.1\n";
    const char *order = "9.9.9.9\n1.2.3.4\n";
    const char *notes = "# only\n\n";
    const char *junk = "not an ip\n";
    const char *mix = "1.2.3.4\nbogus\n";
    const char *zero = "0.0.0.0\n1.2.3.4\n";
    memset(&st, 0, sizeof st);
    expect(spam_parse(got, 8, (const unsigned char *)one, strlen(one)) == 1, "one address");
    expect(got[0] == 0x01020304u, "dotted order");
    expect(spam_parse(got, 8, (const unsigned char *)dup, strlen(dup)) == 1, "comment and duplicate");
    expect(got[0] == 0x0a000001u, "ten");
    expect(spam_parse(got, 8, (const unsigned char *)order, strlen(order)) == 2, "two addresses");
    expect(got[0] == 0x01020304u && got[1] == 0x09090909u, "sorted");
    expect(spam_parse(got, 8, (const unsigned char *)notes, strlen(notes)) == 0, "comments only");
    expect(spam_parse(got, 8, (const unsigned char *)junk, strlen(junk)) == -1, "rejects a non-list");
    expect(spam_parse(got, 8, (const unsigned char *)"999.1.1.1\n", 10) == -1, "rejects an octet");
    expect(spam_parse(got, 8, (const unsigned char *)"1.2.3\n", 6) == -1, "rejects a short address");
    expect(spam_parse(got, 8, (const unsigned char *)"01.2.3.4\n", 9) == -1, "rejects a leading zero");
    expect(spam_parse(got, 8, (const unsigned char *)mix, strlen(mix)) == 1, "keeps a real address");
    expect(spam_parse(got, 8, (const unsigned char *)zero, strlen(zero)) == 1, "skips 0.0.0.0");
    expect(got[0] == 0x01020304u, "kept the real address");
    const char *bounded = "9.1.1.1\n4.1.1.1\n4.1.1.1\n7.1.1.1\n1.1.1.1\n";
    got[3] = 42;
    expect(spam_parse(got, 3, (const unsigned char *)bounded, strlen(bounded)) == 3, "list cap");
    expect(got[0] == 0x04010101 && got[1] == 0x07010101 && got[2] == 0x09010101
           && got[3] == 42, "sort first distinct addresses within capacity");
    expect(spam_publish(&st, (const unsigned char *)order, strlen(order)) == 2, "publish");
    st.on = 1;
    expect(spam_hit(0x01020304u, &st) == 1, "hit");
    expect(spam_hit(0x08080808u, &st) == 0, "miss");
    expect(spam_hit(0, &st) == 0, "zero address is not spam");
    st.on = 0;
    expect(spam_hit(0x01020304u, &st) == 0, "off hides nothing");
    st.on = 1;
    expect(spam_publish(&st, (const unsigned char *)notes, strlen(notes)) == 0, "publish empty");
    expect(spam_hit(0x01020304u, &st) == 0, "empty list hides nothing");
}

static void write_bytes(const char *path, const void *data, unsigned n) {
    FILE *fp;
    mkdir_parent(path);
    fp = fopen(path, "wb");
    expect(fp != 0, "open spam cfg");
    if (!fp) return;
    if (n && fwrite(data, 1, n, fp) != n) expect(0, "write spam cfg");
    fclose(fp);
}

static void test_resources(void) {
    char dir[] = "/tmp/insfix-repair-XXXXXX";
    char path[700], state[32];
    const char *files[] = {"basemodpanel.res", "options.res", "gamesettings.res"};
    const char *folders[] = {"custom/insfix/resource/ui/gameui", "custom/insfix/resource/ui",
                             "custom/insfix/resource", "custom/insfix", "custom", "html"};
    struct fake fake = {0};
    unsigned short game[512];
    struct upd_host host = {.alloc = f_alloc, .release = f_release, .read_file = f_read,
        .write_file = f_write, .move_file = f_move, .delete_file = f_delete,
        .game = game, .ctx = &fake};
    if (!mkdtemp(dir)) {
        expect(0, "resource temp dir");
        return;
    }
    snprintf(fake.game, sizeof fake.game, "%s", dir);
    put_wide(game, dir);
    snprintf(path, sizeof path, "%s/html/update_status.js", dir);
    mkdir_parent(path);
    const char same[] = "window.UPDATE_STATE=\"same\";";
    write_bytes(path, same, sizeof same - 1);
    res_boot(&host);
    expect(fake.writes == 4, "repair three resources and request restart");
    expect(!read_status(dir, state, sizeof state, NULL) && !strcmp(state, "ready"), "repair status");
    res_boot(&host);
    expect(fake.writes == 4, "second repair leaves matching files alone");
    const char idle[] = "window.UPDATE_STATE=\"idle\";";
    write_bytes(path, idle, sizeof idle - 1);
    snprintf(path, sizeof path, "%s/%s/%s", dir, folders[0], files[1]);
    unlink(path);
    res_boot(&host);
    expect(fake.writes == 5, "one repair preserves update offer");
    snprintf(path, sizeof path, "%s/html/update_status.js", dir);
    unlink(path);
    for (unsigned i = 0; i < sizeof files / sizeof *files; ++i) {
        snprintf(path, sizeof path, "%s/%s/%s", dir, folders[0], files[i]);
        unlink(path);
    }
    for (unsigned i = 0; i < sizeof folders / sizeof *folders; ++i) {
        snprintf(path, sizeof path, "%s/%s", dir, folders[i]);
        rmdir(path);
    }
    rmdir(dir);
}

static void test_spam_boot(void) {
    char dir[] = "/tmp/insfix-spam-boot-XXXXXX";
    char path[700];
    char mark[700];
    struct fake fake;
    struct upd_host host;
    struct spam_state st;
    unsigned short game_w[512];
    unsigned i;
    if (!mkdtemp(dir)) {
        expect(0, "spam boot temp dir");
        return;
    }
    memset(&fake, 0, sizeof fake);
    memset(&host, 0, sizeof host);
    snprintf(fake.game, sizeof fake.game, "%s", dir);
    snprintf(fake.www, sizeof fake.www, "%s/www", dir);
    for (i = 0; dir[i]; i++) game_w[i] = (unsigned char)dir[i];
    game_w[i] = 0;
    host.alloc = f_alloc;
    host.release = f_release;
    host.fetch = f_fetch;
    host.read_file = f_read;
    host.write_file = f_write;
    host.ctx = &fake;
    host.game = game_w;

    memset(&st, 0, sizeof st);
    spam_boot(&host, &st, 1);
    expect(st.on == 1, "missing cfg is on");
    expect(fake.fetches == 1, "missing cfg fetches");

    snprintf(path, sizeof path, "%s/cfg/insfix_spam.cfg", dir);
    write_bytes(path, "0", 1);
    memset(&st, 0, sizeof st);
    st.on = 1;
    fake.fetches = 0;
    spam_boot(&host, &st, 1);
    expect(st.on == 0, "byte 0 is off");
    expect(fake.fetches == 0, "off does not fetch");

    write_bytes(path, "0\n", 2);
    memset(&st, 0, sizeof st);
    st.on = 1;
    fake.fetches = 0;
    spam_boot(&host, &st, 1);
    expect(st.on == 0, "byte 0 with a newline is off");
    expect(fake.fetches == 0, "newline off does not fetch");

    write_bytes(path, "1", 1);
    memset(&st, 0, sizeof st);
    fake.fetches = 0;
    spam_boot(&host, &st, 1);
    expect(st.on == 1, "byte 1 is on");
    expect(fake.fetches == 1, "byte 1 fetches");

    write_bytes(path, "", 0);
    memset(&st, 0, sizeof st);
    fake.fetches = 0;
    spam_boot(&host, &st, 1);
    expect(st.on == 1, "empty cfg is on");
    expect(fake.fetches == 1, "empty cfg fetches");

    write_bytes(path, "0", 1);
    snprintf(mark, sizeof mark, "%s/cfg/insfix_spam.on", dir);
    write_bytes(mark, "", 0);
    memset(&st, 0, sizeof st);
    st.on = 1;
    fake.fetches = 0;
    spam_boot(&host, &st, 1);
    expect(st.on == 0, "old marker does not turn a saved off back on");
    expect(fake.fetches == 0, "saved off still skips the fetch");

    memset(&st, 0, sizeof st);
    st.on = 0;
    fake.fetches = 0;
    spam_boot(&host, &st, 0);
    expect(st.on == 0, "refresh leaves off alone");
    expect(fake.fetches == 1, "refresh still fetches");

    unlink(path);
    unlink(mark);
    snprintf(path, sizeof path, "%s/cfg", dir);
    rmdir(path);
    rmdir(dir);
}

int main(int argc, char **argv) {
    if (argc == 2 && strcmp(argv[1], "units") == 0) {
        test_crypto();
        test_game_dir();
        test_transport();
        test_spam();
        test_spam_boot();
        test_resources();
        expect(!live_buffers, "worker buffers released");
        if (g_fail) return 1;
        printf("units ok\n");
        return 0;
    }
    if ((argc == 7 || argc == 8) && strcmp(argv[1], "check") == 0) {
        return run_mode(1, argv[2], argv[3], argv[4], atoi(argv[5]), atoi(argv[6]),
                        argc == 8 ? argv[7] : 0);
    }
    if ((argc == 7 || argc == 8) && strcmp(argv[1], "boot") == 0) {
        return run_mode(0, argv[2], argv[3], argv[4], atoi(argv[5]), atoi(argv[6]),
                        argc == 8 ? argv[7] : 0);
    }
    fprintf(stderr, "usage: upd_test units | check game www state rc zips [label] | boot game www state rc zips [label]\n");
    return 2;
}
