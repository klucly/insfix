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

static int g_fail;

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
    int fetches;
    int zip_fetches;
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
    return calloc(1, n ? n : 1);
}

static void f_release(void *ctx, void *p) {
    (void)ctx;
    free(p);
}

static int ends_with(const char *url, const char *tail) {
    size_t n = strlen(url);
    size_t t = strlen(tail);
    return n >= t && strcmp(url + n - t, tail) == 0;
}

static int url_is_meta(const char *url) {
    if (ends_with(url, "manifest.json.minisig")) return 1;
    if (ends_with(url, "manifest.json")) return 1;
    if (ends_with(url, "news.json.minisig")) return 1;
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
    if (!url_is_meta(url)) f->zip_fetches++;
    if (url_path(f, url, path, sizeof path) != 0) return -1;
    fp = fopen(path, "rb");
    if (!fp) return -1;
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

static int f_exists(void *ctx, const unsigned short *path) {
    char a[700];
    struct stat st;
    (void)ctx;
    wide_path(a, sizeof a, path);
    return stat(a, &st) == 0;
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
    host.exists = f_exists;
    host.discover = f_discover;
    host.ctx = &fake;
    host.game = game_w;
    rc = upd_run(&host, full);
    if (read_status(game, state, sizeof state, want_label) != 0) {
        fprintf(stderr, "status mismatch (rc %d)\n", rc);
        return 1;
    }
    if (rc != want_rc || strcmp(state, want_state) != 0 || fake.zip_fetches != want_zip) {
        fprintf(stderr, "got rc %d state %s zip %d, wanted rc %d state %s zip %d\n",
                rc, state, fake.zip_fetches, want_rc, want_state, want_zip);
        return 1;
    }
    if (full && !fake.saw_busy) {
        fprintf(stderr, "click did not write busy\n");
        return 1;
    }
    if (!full && fake.saw_busy) {
        fprintf(stderr, "boot wrote busy\n");
        return 1;
    }
    if (full && want_zip > 0) {
        const char *expect = want_label ? want_label : UPD_LABEL;
        if (strcmp(fake.busy_label, expect) != 0) {
            fprintf(stderr, "busy label \"%s\", wanted \"%s\"\n", fake.busy_label, expect);
            return 1;
        }
    }
    printf("ok rc %d state %s zip %d\n", rc, state, fake.zip_fetches);
    return 0;
}

int main(int argc, char **argv) {
    if (argc == 2 && strcmp(argv[1], "units") == 0) {
        test_crypto();
        test_game_dir();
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
