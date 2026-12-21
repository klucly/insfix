/* Steam dispatch, panel slots and time are fixtures. The client owns the
   refresh decisions, outstanding handles, row compaction and visible vector. */
#include "browser.h"

extern void replay_refresh(struct page *);
extern void replay_request(struct view *);
extern void replay_complete(struct view *);
extern void replay_answer(void *callback, void *item);
extern void hook_frame(void);
extern unsigned responded, inflight;
extern void pump(void);
extern void replay_enqueue(void);
extern void replay_rule(void *, const char *, const char *);
extern void replay_rules_done(void *);

struct entry {
    unsigned vtable;
    char pad[0x1c4];
    unsigned char selected;
    char gap[0x27];
    int rules, unused, ping;
    unsigned short port, query;
    unsigned ip;
};
_Static_assert(offsetof(struct entry, ping) == 0x1f8, "ping handle");
static struct entry entries[2];
static struct child children[2];
static struct panel panel;
static struct view view = {.panel = &panel};
static struct page page = {.playlist = "nwi/coop", .view = &view, .mode = 1};
static struct clock_data clock_data;
static int indices[2], shown[2];
static unsigned sends, cancels, drops;
static int pending, immediate;
static void *callback;

void refresh_visibility(struct panel *p, int index, int show) {
    assert(p == &panel && (unsigned)index < 2 && children[index].widget);
    shown[index] = show;
}

static METHOD void drop(struct panel *p, int index) {
    assert(p == &panel && (unsigned)index < 2 && children[index].widget);
    children[index].widget = NULL;
    shown[index] = 0;
    ++drops;
    printf(" drop(%d)", index);
}

static void answer(void) {
    assert(pending && callback);
    unsigned char item[0xec + 128] = {0};
    item[8] = pending == 101 ? 55 : 33;
    item[0x94] = 9;
    item[0x98] = 32;
    strcpy((char *)item + 0xec, "p:nwi/coop,g:hunt");
    printf(" answer(%d)", pending);
    replay_answer(callback, item);
    callback = NULL;
    if (!cb_depth) pending = 0;
}

static METHOD int ping(void *self, unsigned ip, unsigned port, void *target) {
    assert(self && cb_depth && !pending && ip >= 1 && ip <= 2 && port == 27016);
    assert(target == (char *)&entries[ip-1] + 0x18c);
    callback = target;
    pending = 100 + ip;
    ++sends;
    printf(" ping(%u)", ip);
    hook_frame(); /* A nested tick must not start another request. */
    if (immediate) answer();
    return pending;
}

static METHOD void cancel(void *self, int handle) {
    assert(self && pending && handle == pending);
    printf(" cancel(%d)", handle);
    ++cancels;
    callback = NULL;
    pending = 0;
}

static METHOD int rules(void *self, unsigned ip, unsigned port, void *target) {
    assert(self && cb_depth && !pending && ip == 1 && port == 27016);
    assert(target == (char *)&entries[0] + 0x188);
    printf(" rules(%u)", ip);
    callback = target;
    pending = 201;
    return pending;
}

METHOD void fake_SETSEL(struct entry *e, int value) {
    assert(e == &entries[0] && !value);
    printf(" deselect(0)");
    e->selected = 0;
}
METHOD void fake_SETPH(void *slot, int value) {
    assert(slot == (char *)&panel + 0x1d0 && !value);
}

static int compare_ping(const void *a, const void *b) {
    int x, y;
    memcpy(&x, (const char *)a + 8, 4);
    memcpy(&y, (const char *)b + 8, 4);
    return (x > y) - (x < y);
}
typedef int (*compare_fn)(const void *, const void *);
compare_fn replay_comparators[10] = {compare_ping};
__attribute__((force_align_arg_pointer))
void fake_QSORT(void *data, unsigned n, unsigned size, compare_fn compare) {
    assert(compare == compare_ping && size == 24 && n == 2);
    printf(" sort");
    qsort(data, n, size, compare);
}

static void *steam_methods[] = {[0x3c/4] = rules, [0x34/4] = ping, [0x40/4] = cancel};
static void **servers = steam_methods;
static void *context[] = {[0x1c/4] = &servers};
void *fake_STEAM = context;
static METHOD void layout(struct panel *p, int now, int reload) {
    assert(p == &panel && !now && !reload);
}
static METHOD void repaint(struct panel *p) { assert(p == &panel); }
static void *panel_methods[] = {[0x3bc/4] = drop, [0x108/4] = layout, [0x10/4] = repaint};

METHOD void fake_REQUEST(struct view *v, int a, int b) {
    assert(v == &view && in_req && state == 1 && !a && !b);
    printf(" request");
    if (!count) {
        replay_complete(v);
        assert(in_req && need_paint);
        return;
    }
    /* The host has delivered the two saved servers before returning. */
    responded = count;
    in_list = 1;
    for (unsigned i = 0; i < count; ++i) tab[i].flags |= 16;
}

static void bind_rows(void) {
    assert(count == 2);
    panel = (struct panel){.methods = panel_methods, .children = children, .count = 2,
                           .last = 1, .indices = indices, .capacity = 2, .length = 2};
    for (int i = 0; i < 2; ++i) {
        entries[i] = (struct entry){.vtable = 0x1058b4c0, .ping = -1, .rules = -1,
                                    .ip = tab[i].ip, .query = tab[i].query};
        children[i].widget = &entries[i];
        indices[i] = i;
        shown[i] = 1;
        tab[i].panel = &panel;
        tab[i].entry = &entries[i];
        tab[i].handle = i;
    }
    did_hide = 1; /* Initial arrival filtering has already completed. */
    entries[0].selected = 1;
}

static void snapshot(void) {
    assert(count <= 2 && !cb_depth && panel.length >= 0 && panel.length <= 2);
    printf(" state=%u gate=%u pending=%d rows=", state, ping_gate, pending);
    for (unsigned i = 0; i < count; ++i)
        printf("[%u,%u,%d]", tab[i].ip, tab[i].flags, tab[i].ping);
    printf(" vector=");
    for (int i = 0; i < panel.length; ++i) printf("%d", indices[i]);
    printf(" shown=%d%d\n", shown[0], shown[1]);
}

static void tick(int ms) {
    clock_data.now = ms / 1000.0f;
    printf("frame %d", ms);
    hook_frame();
    snapshot();
}

void refresh_tests(void) {
    seed_cache();
    replay_globals = &clock_data;
    full_ok = 0;
    mm = NULL;
    printf("master");
    replay_refresh(&page);
    assert(state == 1 && count == 2 && refreshing == &view);
    replay_request(&view);
    bind_rows();
    snapshot();
    printf("refresh-during-master");
    replay_refresh(&page);
    snapshot();
    tick(0);
    assert(!sends && !panel.length);
    printf("complete");
    replay_complete(&view);
    snapshot();
    immediate = 1;
    tick(1);
    immediate = 0;
    tick(2);
    tick(200);
    printf("delayed");
    answer();
    snapshot();
    tick(201);
    assert(!ping_gate && sends == 2 && cancels == 1 && !drops && count == 2);
    assert(tab[1].players == 9 && tab[0].ping == 55 && panel.length == 2);

    assert(indices[0] == 1 && !entries[0].selected);
    /* A rules query has started when the player refreshes. */
    printf("untagged");
    tab[0].flags &= ~1u;
    tab[0].playlist[0] = 0;
    replay_enqueue();
    pump();
    assert(pending == 201 && inflight == 1);
    snapshot();
    printf("refresh-within-window");
    replay_refresh(&page);
    snapshot();
    tick(500);
    assert(sends == 2 && pending == 201);
    printf("rules-reply");
    replay_rule(callback, "sv_playlist", "nwi/coop");
    replay_rules_done(callback);
    assert(!pending && !inflight && !strcmp(tab[0].playlist, "nwi/coop"));
    snapshot();
    tick(1000);
    tick(3999);
    tick(4000);
    printf("second-only");
    answer();
    snapshot();
    tick(4100);
    assert(count == 1 && tab[0].ip == 2 && drops == 1 && !ping_gate);
    unsigned saved = cache_writes();
    printf("refresh-no-answers");
    replay_refresh(&page);
    snapshot();
    tick(5000);
    tick(8000);
    assert(!count && !ping_gate && drops == 2 && !pending && cache_writes() == saved);

    /* Empty master with completion inside the request defers painting. */
    clock_data.now = 31;
    replay_refresh(&page);
    assert(state == 1 && !count);
    printf("empty-master");
    view.panel = NULL; /* Keep restoration deferred until the panel exists. */
    replay_request(&view);
    view.panel = &panel;
    assert(count == 1 && tab[0].ip == 2 && need_paint && !ping_gate);
    assert(cache_writes() == saved);
    printf(" restored=%u paint=%u sends=%u cancels=%u drops=%u\n",
           count, need_paint, sends, cancels, drops);
}
