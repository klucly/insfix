/* Drive menu_begin, manual refresh and cancellation through the callbacks
 * registered by the game adapter. All Steam data is local to this process. */
#include "browser.h"
#include "../upd.h"

extern void *fake_STEAM;
extern void replay_begin(void), menu_refresh(void), menu_cancel(void);
extern unsigned mcount, mq_handle;
extern unsigned char mq_pend, mq_done;
extern struct row mtab[];
extern struct spam_state spam_state;

typedef void (METHOD *callback)(void *, unsigned, unsigned);
static callback **listener;
static unsigned handle, released, favorites, refused;
static const unsigned first = 0xc0000201, second = 0xc0000202;

static unsigned METHOD request(void *self, unsigned app, void *filters, unsigned n,
                               callback **cb) {
    assert(self && app == 222880 && filters && n == 3 && cb);
    listener = cb;
    return refused ? 0 : ++handle;
}

static unsigned METHOD release(void *self, unsigned id) {
    assert(self && id == handle);
    ++released;
    return 0; /* Steam's void call need not preserve the caller's registers. */
}

static void *METHOD details(void *self, unsigned id, unsigned i) {
    static unsigned item[96];
    assert(self && id == handle && i < 2);
    item[0] = 0x69886987;
    item[1] = i ? second : first;
    item[2] = 20 + handle;
    item[0x94 / 4] = i ? 0 : 3;
    return item;
}

static int METHOD rules(void *self, unsigned ip, unsigned port, void *cb) {
    assert(self && (ip == first || ip == second) && port == 27016 && cb);
    return -1;
}

static unsigned METHOD total(void *self) {
    assert(self);
    return favorites;
}

static int METHOD read_favorite(void *self, unsigned i, unsigned *app, unsigned *ip,
                                unsigned short *port, unsigned short *query,
                                unsigned *flags, unsigned *time) {
    assert(self && favorites == 1 && i == 0);
    *app = 222880;
    *ip = second;
    *port = 27015;
    *query = 27016;
    *flags = 1;
    *time = 0;
    return 1;
}

static void answer(unsigned i) { (*listener)[0](listener, handle, i); }
static void finish(void) { (*listener)[2](listener, handle, 0); }

void home_tests(const char *scenario) {
    void *servers[] = {[0] = request, [6] = release, [7] = details, [15] = rules};
    void *saved[] = {total, read_favorite};
    void **api = servers, **mm = saved;
    void *context[] = {[4] = &mm, [7] = &api};
    fake_STEAM = context;
    favorites = !strcmp(scenario, "partial") || !strcmp(scenario, "blocked") ||
                !strcmp(scenario, "removed") || !strcmp(scenario, "unavailable");
    replay_begin();
    assert(handle == 1 && mq_handle == handle);
    answer(0);
    if (favorites) answer(1);
    finish();
    assert(mq_done && !mq_pend && mcount == 1 + favorites);
    struct row old[2];
    memcpy(old, mtab, sizeof old);
    if (!strcmp(scenario, "offline")) {
        fake_STEAM = NULL;
        menu_refresh();
        assert(!mq_pend && !mq_handle && mcount == 1 && !memcmp(old, mtab, sizeof *old));
        return;
    }
    if (!strcmp(scenario, "unavailable")) context[4] = NULL;
    if (!strcmp(scenario, "removed")) favorites = 0;
    if (!strcmp(scenario, "favorites")) favorites = 1;
    if (!strcmp(scenario, "blocked")) {
        const unsigned char list[] = "192.0.2.2\n";
        assert(spam_publish(&spam_state, list, sizeof list - 1) == 1);
    }
    refused = !strcmp(scenario, "refused");
    menu_refresh();
    assert(released == 1);
    if (refused) {
        assert(!mq_pend && !mq_handle && mcount == 1 && !memcmp(old, mtab, sizeof *old));
        return;
    }
    assert(mq_pend && mq_handle == 2);
    menu_refresh();
    assert(released == 1 && handle == 2);
    (*listener)[0](listener, 1, 0);
    (*listener)[2](listener, 1, 0); /* late completion from the previous generation */
    assert(mq_pend);
    if (!strcmp(scenario, "empty")) {
        finish();
        assert(!mq_pend && mcount == 1 && !memcmp(old, mtab, sizeof *old));
        return;
    }
    answer(0);
    if (!strcmp(scenario, "cancel")) {
        menu_cancel();
        answer(0);
        finish();
        assert(!mq_pend && released == 2 && !memcmp(old, mtab, sizeof *old));
        return;
    }
    if (strcmp(scenario, "partial")) answer(1);
    finish();
    if (!strcmp(scenario, "unavailable")) {
        /* Both rows replied. Keep the original seeded order and cached favorite. */
        assert(!mq_pend && mq_done && mcount == 2);
        assert(mtab[0].ip == second && mtab[0].ping == 22);
        assert(mtab[1].ip == first && mtab[1].ping == 22);
        return;
    }
    assert(!mq_pend && mq_done && mtab[0].ip == first && mtab[0].ping == 22);
    if (!strcmp(scenario, "blocked") || !strcmp(scenario, "removed")) {
        assert(mcount == 1);
        return;
    }
    assert(mcount == 2 && mtab[1].ip == second && mtab[1].port == 27015);
    assert(mtab[1].ping == (!strcmp(scenario, "partial") ? 0 : 22));
}
