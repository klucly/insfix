/* Exercise the production entry points before and after moving loops to C. */
#include "browser.h"

extern struct row *replay_note(void *);
extern void replay_enqueue(void), replay_requeue(void);
extern unsigned qhead, qtail, queue[], inflight;
extern unsigned mcount, mstage_n;
extern struct row mtab[], mstage[];
extern void replay_compact(void), replay_prune(void);
extern int replay_kept(void);

static void pool(void) {
    unsigned item[96] = {0x69886987, 0xc0000201, 20};
    memset(tab, 0xa5, sizeof tab);
    assert(replay_note(item) == tab && count == 1);
    assert(!tab[0].entry && !tab[0].panel2);
    tab[0].entry2 = item;
    item[0]++; /* Only the connection port changed. */
    assert(replay_note(item) == tab && tab[0].entry2 == item);
    item[0] += 1u << 16;
    assert(replay_note(item) == tab + 1 && count == 2);
    count = 512;
    assert(replay_note(item) == tab + 1);
    item[1]++;
    assert(!replay_note(item) && count == 512);
}

static void rules(void) {
    memset(tab, 0, sizeof tab);
    qhead = qtail = 511;
    tab[0].entry2 = tab;
    replay_enqueue();
    replay_enqueue();
    assert(qhead == 511 && qtail == 0 && queue[511] == 0 && tab[0].flags == 2);

    count = 5;
    inflight = 1;
    tab[1].entry = tab;
    tab[1].flags = 3; /* Known playlist with a stale queue bit. */
    tab[2].entry = tab;
    tab[2].flags = 6; /* In flight. */
    tab[3].flags = 2; /* Lost both bindings. */
    tab[4].entry = tab;
    replay_requeue();
    assert(inflight == 1 && !qhead && qtail == 2 && !queue[0] && queue[1] == 4);
    assert(tab[1].flags == 1 && tab[2].flags == 4 && !tab[3].flags);

    count = 512;
    for (unsigned i = 0; i < count; ++i) tab[i] = (struct row){.entry = tab};
    replay_requeue();
    assert(qhead == 0 && qtail == 511 && !tab[511].flags);
    for (unsigned i = 0; i < 511; ++i) assert(queue[i] == i && tab[i].flags == 2);
}

static void home(void) {
    mcount = 4;
    for (unsigned i = 0; i < mcount; ++i)
        mtab[i] = (struct row){.ip = 1, .port = 100 + i, .query = 200, .players = i};
    mstage_n = 1;
    mstage[0] = mtab[1];
    replay_compact();
    assert(mcount == 4 && !replay_kept());
    mtab[3].flags = 16;
    assert(!replay_kept()); /* IP and query match, connection port differs. */
    mtab[1].flags = 17;
    mtab[1].query++;
    assert(replay_kept());
    replay_compact();
    assert(mcount == 2 && mtab[0].players == 1 && mtab[1].players == 3);
    assert(mtab[0].flags == 1 && !mtab[1].flags);
    mtab[0].players = 0;
    replay_prune();
    assert(mcount == 1 && mtab[0].players == 3);
}

void table_tests(void) {
    pool();
    rules();
    home();
}
