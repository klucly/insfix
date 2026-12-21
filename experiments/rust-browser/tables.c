/* Compare the production Rust ABI with the pre-migration C implementations. */
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "browser_row.h"

typedef struct row Row;
typedef struct favorite Favorite;
typedef unsigned Queue[512];
typedef struct { unsigned head, tail; } Cursors;
#define PAIR(type, name, ...) extern type name(__VA_ARGS__), c_##name(__VA_ARGS__)
PAIR(void, browser_decode, Row *, const unsigned char *, unsigned);
PAIR(void, browser_encode, unsigned char *, const Row *);
PAIR(void, rules_rebuild, Cursors *, Queue, Row *, unsigned);
PAIR(void, rules_push, Cursors *, Queue, Row *, unsigned);
typedef Row *pop(Cursors *, Queue, Row *);
extern pop rules_pop, c_rules_pop;
typedef Row *claim(Row *, unsigned *, unsigned, unsigned short);
extern claim pool_claim, c_pool_claim;
typedef Row *find(Row *, unsigned, unsigned, unsigned short);
extern find pool_find, c_pool_find;
PAIR(int, pool_has_tags, Row *, unsigned);
PAIR(int, home_index, Row *, unsigned, unsigned, unsigned short);
typedef Favorite *favorite(Favorite *, unsigned, unsigned, unsigned short);
extern favorite home_favorite, c_home_favorite;
PAIR(void, home_seed, Row *, unsigned *, Favorite *, unsigned, unsigned *);
PAIR(void, home_prune, Row *, unsigned *, Favorite *, unsigned);
PAIR(int, home_kept, Row *, unsigned, Row *, unsigned);
PAIR(unsigned, home_compact, Row *, unsigned);
typedef Row *arrival(Row *, unsigned *, Favorite *, unsigned, unsigned, unsigned short, int, int, int);
extern arrival home_arrival, c_home_arrival;
PAIR(void, home_edit, Row *, unsigned *, Favorite *, unsigned, unsigned, unsigned short, int);

__attribute__((force_align_arg_pointer))
int c_spam_hit(unsigned ip, unsigned *blocked) { return ip == blocked[3]; }

static unsigned next(void) {
    static unsigned state = 123;
    state = state * 1664525u + 1013904223u;
    return state >> 8;
}

#define SAME(a, b) assert(memcmp(&(a), &(b), sizeof(a)) == 0)
static int offset(Row *base, Row *p) { return p ? p - base : -1; }

void table_check(void) {
    static Row a[512], b[512], saved[128];
    static Favorite fav[64];
    for (unsigned i = 0; i < 64; i++)
        fav[i] = (Favorite){i / 4, 27015 + i % 4, 27115 + i % 4, 222880};
    for (unsigned t = 0; t < 2048; t++) {
        unsigned char raw[224], ca[224], cb[224];
        for (unsigned i = 0; i < 224; i++) raw[i] = next();
        c_browser_decode(a, raw, t % 2 ? 192 : 224);
        browser_decode(b, raw, t % 2 ? 192 : 224);
        SAME(*a, *b);
        c_browser_encode(ca, a);
        browser_encode(cb, b);
        SAME(ca, cb);

        unsigned n = t % 513, m = n;
        unsigned ip = next() % 20, port = 27015 + next() % 5;
        for (unsigned i = 0; i < 512; i++)
            a[i] = (Row){.ip = next() % 20, .query = 27015 + next() % 5,
                         .port = 27015 + next() % 5, .players = (int)(next() % 4) - 1,
                         .entry = (next() & 1) ? a : NULL, .flags = next() % 32};
        memcpy(b, a, sizeof a);
        assert(offset(a, c_pool_find(a, n, ip, port)) == offset(b, pool_find(b, m, ip, port)));
        assert(offset(a, c_pool_claim(a, &n, ip, port)) == offset(b, pool_claim(b, &m, ip, port)));
        assert(n == m && c_pool_has_tags(a, n) == pool_has_tags(b, m));
        assert(c_home_index(a, n, ip, port) == home_index(b, m, ip, port));
        Queue qa = {0}, qb = {0};
        Cursors u, v;
        c_rules_rebuild(&u, qa, a, n);
        rules_rebuild(&v, qb, b, m);
        for (unsigned i = 0; i < 32; i++) {
            assert(offset(a, c_rules_pop(&u, qa, a)) == offset(b, rules_pop(&v, qb, b)));
            c_rules_push(&u, qa, a + i, i);
            rules_push(&v, qb, b + i, i);
        }
        SAME(qa, qb); SAME(u, v); SAME(a, b);

        n = m = t % 129;
        unsigned f = t % 65, blocked[516] = {[1] = 1, [3] = 3, [515] = 1};
        assert(c_home_favorite(fav, f, ip, port) == home_favorite(fav, f, ip, port));
        c_home_seed(a, &n, fav, f, blocked);
        home_seed(b, &m, fav, f, blocked);
        assert(n == m); SAME(a, b);
        c_home_edit(a, &n, fav, f, ip, port, t & 1);
        home_edit(b, &m, fav, f, ip, port, t & 1);
        int players = t & 2, reject = t & 4, refreshing = t & 8;
        assert(offset(a, c_home_arrival(a, &n, fav, f, ip, port, players, reject, refreshing)) ==
               offset(b, home_arrival(b, &m, fav, f, ip, port, players, reject, refreshing)));
        assert(n == m); SAME(a, b);
        c_home_prune(a, &n, fav, f);
        home_prune(b, &m, fav, f);
        assert(n == m); SAME(a, b);
        assert(c_home_kept(a, n, saved, 128) == home_kept(b, m, saved, 128));
        assert(c_home_compact(a, n) == home_compact(b, m));
        SAME(a, b);
        memcpy(saved, a, sizeof saved);
    }
    puts("2048 cache, pool, queue and Home sequences matched");
}
