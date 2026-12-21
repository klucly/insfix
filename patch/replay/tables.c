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

/* Fake only Steam's four favorites methods. Run fav_apply and its reread. */
extern void *fake_STEAM;
extern void replay_edit(unsigned ip, unsigned port, int add);
extern void replay_menu(void *);
extern unsigned char mq_pend;
static struct favorite saved;
static unsigned present;

static int METHOD total(void *self) {
    assert(self);
    return present;
}

static int METHOD read_favorite(void *self, int index, unsigned *app, unsigned *ip,
                                unsigned short *port, unsigned short *query,
                                unsigned *flags, unsigned *time) {
    assert(self && index == 0 && present);
    *app = saved.app;
    *ip = saved.ip;
    *port = saved.port;
    *query = saved.query;
    *flags = 1;
    *time = 0;
    return 1;
}

static int METHOD add_favorite(void *self, unsigned app, unsigned ip, unsigned port,
                               unsigned query, unsigned flags, unsigned time) {
    assert(self && !present && flags == 1 && !time && app == 222880);
    saved = (struct favorite){ip, port, query, app};
    present = 1;
    return 0;
}

static int METHOD remove_favorite(void *self, unsigned app, unsigned ip, unsigned port,
                                  unsigned query, unsigned flags) {
    assert(self && present && flags == 1 && app == saved.app && ip == saved.ip);
    assert(port == saved.port && query == saved.query);
    present = 0;
    return 1;
}

static void edits(void) {
    void *methods[] = {total, read_favorite, add_favorite, remove_favorite};
    void **interface = methods;
    void *context[8] = {[4] = &interface};
    void *original = fake_STEAM;
    fake_STEAM = context;
    unsigned ip = 0xc0000201;
    mcount = 0;
    replay_edit(ip, 27015, 1);
    assert(present && mcount == 1 && mtab[0].query == 27015);
    replay_edit(ip, 27015, 0);
    assert(!present && !mcount);

    unsigned item[96] = {0x69886987, ip, 20, [0x94 / 4] = 2};
    replay_menu(item);
    assert(mcount == 1 && mtab[0].players == 2);
    replay_edit(ip, 27015, 1);
    assert(present && saved.query == 27016 && mcount == 1);
    replay_edit(ip, 27015, 0);
    assert(!present && mcount == 1 && mtab[0].players == 2);
    item[0x94 / 4] = 0;
    mq_pend = 1;
    replay_menu(item);
    assert(mcount == 1 && mtab[0].players == 2);
    mq_pend = 0;
    replay_menu(item);
    assert(!mcount);
    /* A full menu can update a known server but cannot seed another. */
    mcount = HOME_CAPACITY;
    for (unsigned i = 0; i < mcount; ++i)
        mtab[i] = (struct row){.ip = ip, .port = 27015 + i};
    item[0x94 / 4] = 5;
    replay_menu(item);
    assert(mcount == HOME_CAPACITY && mtab[0].players == 5);
    item[1]++;
    replay_menu(item);
    assert(mcount == HOME_CAPACITY && mtab[0].ip == ip);
    replay_edit(ip + 1, 27015, 1);
    assert(present && mcount == HOME_CAPACITY);
    fake_STEAM = original;
}

void table_tests(void) {
    pool();
    rules();
    home();
    edits();
}
