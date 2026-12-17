/* Unkeyed BLAKE2b-512, one shot. The host test still checks this hash.
   The cave does not link this file. Minisign "ED" is not an accepted update.
   (libsodium crypto_generichash, 64 bytes), not RFC Ed25519ph. */

static unsigned long long b2_rotr(unsigned long long x, unsigned n) {
    return (x >> n) | (x << (64u - n));
}

static unsigned long long b2_le64(const unsigned char *p) {
    unsigned long long v = 0;
    int i;
    for (i = 7; i >= 0; i--) v = (v << 8) | p[i];
    return v;
}

static const unsigned long long B2_IV[8] = {
    0x6a09e667f3bcc908ULL, 0xbb67ae8584caa73bULL,
    0x3c6ef372fe94f82bULL, 0xa54ff53a5f1d36f1ULL,
    0x510e527fade682d1ULL, 0x9b05688c2b3e6c1fULL,
    0x1f83d9abfb41bd6bULL, 0x5be0cd19137e2179ULL
};

static const unsigned char B2_SIG[12][16] = {
    {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15},
    {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3},
    {11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4},
    {7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8},
    {9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13},
    {2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9},
    {12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11},
    {13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10},
    {6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5},
    {10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0},
    {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15},
    {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3}
};

#define B2G(v, a, b, c, d, x, y)                                    \
    do {                                                            \
        (v)[a] = (v)[a] + (v)[b] + (x);                             \
        (v)[d] = b2_rotr((v)[d] ^ (v)[a], 32);                      \
        (v)[c] = (v)[c] + (v)[d];                                   \
        (v)[b] = b2_rotr((v)[b] ^ (v)[c], 24);                      \
        (v)[a] = (v)[a] + (v)[b] + (y);                             \
        (v)[d] = b2_rotr((v)[d] ^ (v)[a], 16);                      \
        (v)[c] = (v)[c] + (v)[d];                                   \
        (v)[b] = b2_rotr((v)[b] ^ (v)[c], 63);                      \
    } while (0)

static void b2_compress(unsigned long long h[8], const unsigned char blk[128],
                        unsigned long long t0, unsigned long long t1,
                        unsigned long long f0, unsigned long long f1) {
    unsigned long long v[16];
    unsigned long long m[16];
    int i, r;
    for (i = 0; i < 16; i++) m[i] = b2_le64(blk + i * 8);
    for (i = 0; i < 8; i++) v[i] = h[i];
    for (i = 0; i < 8; i++) v[i + 8] = B2_IV[i];
    v[12] ^= t0;
    v[13] ^= t1;
    v[14] ^= f0;
    v[15] ^= f1;
    for (r = 0; r < 12; r++) {
        const unsigned char *s = B2_SIG[r];
        B2G(v, 0, 4, 8, 12, m[s[0]], m[s[1]]);
        B2G(v, 1, 5, 9, 13, m[s[2]], m[s[3]]);
        B2G(v, 2, 6, 10, 14, m[s[4]], m[s[5]]);
        B2G(v, 3, 7, 11, 15, m[s[6]], m[s[7]]);
        B2G(v, 0, 5, 10, 15, m[s[8]], m[s[9]]);
        B2G(v, 1, 6, 11, 12, m[s[10]], m[s[11]]);
        B2G(v, 2, 7, 8, 13, m[s[12]], m[s[13]]);
        B2G(v, 3, 4, 9, 14, m[s[14]], m[s[15]]);
    }
    for (i = 0; i < 8; i++) h[i] ^= v[i] ^ v[i + 8];
}

void blake2b_512(unsigned char out[64], const unsigned char *in, unsigned long long n) {
    unsigned long long h[8];
    unsigned char buf[128];
    unsigned long long off = 0;
    unsigned filled = 0;
    int i;
    for (i = 0; i < 8; i++) h[i] = B2_IV[i];
    /* 64-byte digest, no key, fanout 1, depth 1. */
    h[0] ^= 0x01010040ULL;
    while (off + 128 < n) {
        b2_compress(h, in + off, off + 128, 0, 0, 0);
        off += 128;
    }
    for (i = 0; i < 128; i++) buf[i] = 0;
    filled = (unsigned)(n - off);
    for (i = 0; i < (int)filled; i++) buf[i] = in[off + i];
    b2_compress(h, buf, off + filled, 0, ~0ULL, 0);
    for (i = 0; i < 8; i++) {
        unsigned long long v = h[i];
        int b;
        for (b = 0; b < 8; b++) {
            out[i * 8 + b] = (unsigned char)v;
            v >>= 8;
        }
    }
}
