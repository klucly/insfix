/* Signed update check.
   Two FIDO Ed25519 credentials are generated into upd_embed.h.
   The page never chooses the download. This code asks only for
   the baked sources, checks the assertion, then uses the URL inside it.
   The page shows the update state beside Refresh. Every boot asks the
   LAN dev server, then the GitHub release. A newer build stays on the
   Update button until the click installs it. A source that does not
   verify is skipped.
   GitHub news is signed separately and can arrive without a release. */

#include <stddef.h>
#include "upd.h"
#include "upd_embed.h"
#include "res_embed.h"

extern int crypto_sign_ed25519_tweet_open(unsigned char *m, unsigned long long *mlen,
                                          const unsigned char *sm, unsigned long long n,
                                          const unsigned char *pk);
void sha256(unsigned char out[32], const unsigned char *in, unsigned long long n);

enum {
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
    unsigned char sm[64 + SIGNED_MAX];
    unsigned char opened[64 + SIGNED_MAX];
    unsigned char cd[CD_LEN];
    unsigned char hash[32];
    unsigned char cdhash[32];
};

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

static int hex_eq(const unsigned char raw[32], const char *hex) {
    static const char *digits = "0123456789abcdef";
    unsigned i;
    for (i = 0; i < 32; i++) {
        if (hex[i * 2] != digits[raw[i] >> 4]) return -1;
        if (hex[i * 2 + 1] != digits[raw[i] & 15]) return -1;
    }
    return 0;
}

/* The Rust workers own orchestration and parsing. Expose the original
   verification routines and generated data without storing absolute pointers. */
_Static_assert(UPD_KEY_COUNT == 2 && sizeof UPD_PKS == 64 && sizeof UPD_IDS == 96, "keys");
_Static_assert(sizeof(struct spam_state) == 2064, "spam_state");
_Static_assert(sizeof(struct upd_host) == 52 && offsetof(struct upd_host, ctx) == 32 &&
               offsetof(struct upd_host, read_file) == 40 && offsetof(struct upd_host, read_state) == 44 &&
               offsetof(struct upd_host, track_revision) == 48, "upd_host");
_Static_assert(sizeof(struct news_source) == 440, "news_source");

int upd_verify(const unsigned char *msg, unsigned n, const unsigned char *sig, unsigned sig_n) {
    struct scratch sc;
    return verify_sig(&sc, msg, n, sig, sig_n);
}

int upd_digest(const unsigned char *data, unsigned n, const char *hex) {
    unsigned char hash[32];
    sha256(hash, data, n);
    return hex_eq(hash, hex);
}

unsigned upd_version(void) { return UPD_VERSION; }

#define STRING_VALUE(x) #x
#define STRINGIFY(x) STRING_VALUE(x)
const char *upd_string(unsigned which) {
    switch (which) {
        case 0: return UPD_LABEL;
        case 1: return UPD_GITHUB_MANIFEST;
        case 2: return UPD_GITHUB_SIG;
        case 3: return UPD_GITHUB_NEWS;
        case 5: return UPD_OFFER;
        case 6: return UPD_OFFER ".insig";
        case 7: return UPD_PREVIEW UPD_OFFER;
        case 8: return UPD_PREVIEW UPD_OFFER ".insig";
        case 9: return STRINGIFY(UPD_CHANNEL);
        case 10: return UPD_DOWNLOAD;
        default: return UPD_GITHUB_NEWS_SIG;
    }
}

const unsigned char *upd_resource(unsigned which, unsigned *len) {
    switch (which) {
        case 0: *len = sizeof RES_MENU; return RES_MENU;
        case 1: *len = sizeof RES_OPT; return RES_OPT;
        default: *len = sizeof RES_GAME; return RES_GAME;
    }
}
