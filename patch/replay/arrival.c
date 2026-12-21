#include "browser.h"
#include "../upd.h"

extern struct spam_state spam_state;
extern unsigned fcount, mcount, responded;
extern struct row mtab[];
extern struct favorite { unsigned ip; unsigned short port, query; unsigned time; } ftab[];
extern int replay_arrival(void *);
extern void replay_record(void *, void *, int *, struct view *);
extern void replay_seed(void);
extern void replay_menu(void *);
extern void replay_page(struct page *);
extern void replay_rebuild(void), replay_spawn(void), replay_apply(void);
extern void replay_refresh(struct page *), replay_complete(struct view *);

static struct panel panels[2];
static struct view views[2];
static struct page pages[2];
static struct child slots[2][4];
static int indices[2][4], shown[2][4];
static unsigned char widgets[8][0x218];
static int created, expected_guard;
static struct { int min, max, password, official, mod, mode; } filters = {0, 48, 0, -1, -1, 1};

METHOD int fake_KV_INT(void *self, const char *key, int fallback) {
    /* A game call during filtering must observe the true master guard. */
    assert(in_list == expected_guard);
    if (self == &filters.mode) return !strcmp(key, "hunt") ? filters.mode : fallback;
    assert(self == &filters);
    if (!strcmp(key, "require_maxplayers_max")) return filters.max;
    if (!strcmp(key, "minplayers")) return filters.min;
    if (!strcmp(key, "maxplayers")) return filters.max;
    if (!strcmp(key, "show_passworded_servers")) return filters.password;
    if (!strcmp(key, "official")) return filters.official;
    if (!strcmp(key, "mod_support")) return filters.mod;
    if (!strcmp(key, "modes_filter_exclusive")) return 1;
    abort();
}

METHOD void *fake_FINDKEY(void *self, const char *key, int create) {
    assert(self == &filters && !strcmp(key, "modes") && !create);
    return &filters.mode;
}

__attribute__((force_align_arg_pointer)) void *fake_MALLOC(unsigned n) {
    assert(n == 0x218 && created < 8);
    return widgets[created++];
}
METHOD void *fake_CTOR(void *widget, struct panel *p, const void *name, int type) {
    assert(p == list->panel && name && type == 0);
    unsigned vtable = 0x1058b4c0;
    memcpy(widget, &vtable, 4);
    memset((char *)widget + 0x1f0, 0xff, 12);
    return widget;
}
METHOD void fake_ITEMCOPY(void *widget, const void *item) {
    memcpy((char *)widget + 0x1fc, item, 8);
}
static METHOD int add(struct panel *p, int zero, void *widget) {
    assert(p == list->panel && !zero && p->count < 4);
    int i = p->count++;
    p->last = i;
    p->children[i].widget = widget;
    printf(" add(%td,%d)", p-panels, i);
    return i;
}
static METHOD void dirty(struct panel *p, int now, int reload) {
    assert(p == list->panel && !now && !reload);
}
static METHOD void paint(struct panel *p) { assert(p == list->panel); }
static void *methods[] = {[0x3b0/4] = add, [0x108/4] = dirty, [0x10/4] = paint};

int arrival_visibility(struct panel *p, int index, int show) {
    if (p != panels && p != panels+1) return 0;
    assert((unsigned)index < 4);
    shown[p-panels][index] = show;
    return 1;
}

static void snapshot(const char *event) {
    replay_rebuild();
    printf(" %s active=%td rows=%u widgets=%d visible=%d%d/%d%d guard=%d\n",
           event, mm-pages, count, created, shown[0][0], shown[0][1], shown[1][0], shown[1][1], in_list);
}

void arrival_tests(void) {
    for (int i = 0; i < 2; i++) {
        panels[i] = (struct panel){.methods=methods, .children=slots[i], .indices=indices[i], .capacity=4};
        views[i].panel = &panels[i];
        views[i].filters = &filters;
        pages[i].view = &views[i];
        pages[i].mode = i+1;
        strcpy(pages[i].playlist, "nwi/coop");
    }
    extern int __attribute__((thiscall)) hook_maxplayers(void *);
    struct { char pad[0x29c]; void *key; } limit = {0};
    assert(hook_maxplayers(&limit) == 49);
    limit.key = &filters;
    const int limits[] = {10, 24, 32, 48};
    for (unsigned i = 0; i < 4; ++i) {
        filters.max = limits[i];
        printf("limit %d=>%d\n", filters.max, hook_maxplayers(&limit));
    }
    unsigned char item[0x180] = {0};
    unsigned fields[] = {0x69886987, 0xc0000201, 20};
    memcpy(item, fields, 12);
    strcpy((char *)item + 0xec, "p:nwi/coop,g:hunt");
    replay_menu(item);
    assert(!mcount);
    ftab[0] = (struct favorite){fields[1], 27015, 27016, 0};
    fcount = 1;
    /* Neither a shared IP nor a shared connection port is enough. */
    item[0] ^= 1;
    replay_menu(item);
    assert(!mcount);
    item[0] ^= 1;
    item[4] ^= 1;
    replay_menu(item);
    assert(!mcount);
    item[4] ^= 1;
    replay_seed();
    assert(mcount == 1);
    replay_menu(item);
    assert(mcount == 1 && mtab[0].ip == fields[1] && mtab[0].port == 27015);
    assert(mtab[0].query == 27016 && mtab[0].ping == 20 && !mtab[0].players);
    printf("empty favorite after arrival=%u\n", mcount);
    replay_seed();
    assert(mcount == 1 && mtab[0].ip == fields[1]);
    const unsigned char blocked[] = "192.0.2.1\n";
    assert(spam_publish(&spam_state, blocked, sizeof blocked-1) == 1);
    replay_menu(item);
    assert(!mcount);
    replay_refresh(pages);
    assert(!replay_arrival(item) && !count && responded == 1);
    puts("favorite seeded, spam arrival removed Home and blocked Play");
    spam_state.on = 0;
    item[0x94] = 6;
    item[0x9c] = 2;
    assert(replay_arrival(item));
    void *widget = fake_CTOR(fake_MALLOC(0x218), panels, "row", 0);
    fake_ITEMCOPY(widget, item);
    int index = add(panels, 0, widget);
    replay_record(item, widget, &index, views);
    expected_guard = 1;
    assert(count == 1 && in_list && tab[0].entry == widget);
    assert(!replay_arrival(item) && count == 1);
    snapshot("duplicate");
    item[4] = 2;
    item[0xa0] = 1;
    assert(!replay_arrival(item) && count == 2);
    replay_complete(views);
    expected_guard = 0;
    replay_spawn();
    snapshot("password-hidden");
    filters.password = 1;
    replay_spawn();
    snapshot("password-shown");
    filters.min = filters.max = 4;
    tab[0].official = 1;
    tab[1].mod = 1;
    filters.official = 1;
    filters.mod = 0;
    snapshot("four-humans-official");
    filters.official = 0;
    filters.mod = 1;
    snapshot("four-humans-modded");
    filters.mode = 0;
    snapshot("mode-excluded");
    filters.mode = 1;
    filters.min = filters.max = 5;
    snapshot("too-few-humans");
    filters.min = 0;
    filters.max = 48;
    filters.official = filters.mod = -1;
    tab[0].flags &= ~1u;
    replay_apply();
    snapshot("unknown-next-to-known");
    tab[1].flags &= ~1u;
    snapshot("both-unknown");
    tab[0].flags |= 1;
    tab[1].flags |= 1;
    full_ok = 1;
    full_time = 0;
    static struct clock_data clock;
    replay_globals = &clock;
    replay_refresh(pages);
    assert(ping_gate && pass_list == views);
    replay_page(pages+1);
    replay_spawn();
    snapshot("switch-during-pass");
    replay_page(pages);
    snapshot("return-still-waiting");
    assert(created == 4 && panels[1].length == 2 && !panels[0].length);

    /* Filtered arrivals are still recorded up to the pool limit. */
    strcpy((char *)item + 0xec, "p:nwi/coop_hardcore");
    for (unsigned i = 3; i <= 513; ++i) {
        memcpy(item+4, &i, 4);
        assert(!replay_arrival(item));
        assert(count == (i > 512 ? 512 : i));
    }
    assert(tab[511].ip == 512);
    puts("513 arrivals retained=512");
}
