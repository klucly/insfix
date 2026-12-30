/* Fixed, synthetic Play inputs. No Steam, network, or game files. */
#include "browser.h"
#include <strings.h>

struct item { char pad[0xec], tags[128]; };
struct clock_data *replay_globals;
extern void replay_tags(const struct item *, struct row *);
extern int replay_match(const char *, const char *);
extern int replay_due(void);
extern int replay_timeout(const float *);
extern void replay_stamp(float *);

/* The game calls this with Win32 stack alignment. The fixtures are ASCII. */
__attribute__((force_align_arg_pointer))
int replay_stricmp(const char *a, const char *b) { return strcasecmp(a, b); }

static struct page page;
static struct row rows[2];

static void select_page(const char *name) {
    mm = name ? &page : NULL;
    if (name) {
        if (strlen(name) >= sizeof(page.playlist)) abort();
        strcpy(page.playlist, name);
    }
}

static void tags(int id, const char *value) {
    struct item item = {0};
    if (strlen(value) >= sizeof(item.tags)) abort();
    strcpy(item.tags, value);
    replay_tags(&item, &rows[id]);
}

/* Report playlist decisions only. A real panel applies additional filters. */
static void snapshot(const char *event) {
    printf("%s page=%s", event, mm ? mm->playlist : "(none)");
    for (int i = 0; i < 2; ++i) {
        struct row *r = &rows[i];
        int show = replay_match(r->playlist, r->mode);
        printf(" %d=[%s,%s,%u]=>%d", i, r->playlist, r->mode, r->flags, show);
    }
    puts("");
}

extern char req_pl[64];
extern int replay_covers(const char *, const char *);

static void coverage(void) {
    const char *pages[] = {"nwi/all_pvp", "nwi/all_default_coop", "NWI/COOP", "custom"};
    const char *servers[] = {"", "nwi/coop", "nwi/coop_elite", "nwi/comp", "CUSTOM", "custom2"};
    const char *modes[] = {NULL, "", "HUNT", "push"};
    for (unsigned i = 0; i < sizeof(pages)/sizeof(*pages); ++i) {
        strcpy(req_pl, pages[i]);
        select_page(pages[i]);
        strcat(page.playlist, "#local");
        for (unsigned j = 0; j < sizeof(servers)/sizeof(*servers); ++j)
            for (unsigned k = 0; k < sizeof(modes)/sizeof(*modes); ++k) {
                int visible = replay_match(servers[j], modes[k]);
                int covered = replay_covers(servers[j], modes[k]);
                assert(j ? covered == visible : covered && !visible);
            }
    }
    select_page("nwi/coop");
    assert(replay_covers("custom", "push") && !replay_match("custom", "push"));
    req_pl[0] = 0;
    select_page(NULL);
}

static void playlists(void) {
    coverage();
    snapshot("detached");
    select_page("");
    snapshot("unfiltered");
    select_page("nwi/all_default_coop#local");
    snapshot("awaiting-tags");
    tags(0, "cp:ignored,p:nwi/coop,g:checkpoint");
    tags(1, "g:hunt,p:nwi/coop_hardcore");
    snapshot("coop-union");
    select_page("NWI/COOP");
    snapshot("exact");
    tags(0, "cp:wrong,g:survival");
    snapshot("retain-playlist");
    select_page("nwi/all_pvp");
    snapshot("switch");
    tags(0, "p:custom,g:Checkpoint");
    tags(1, "p:nwi/pvp_tactical,g:push");
    snapshot("custom-coop");
    tags(0, "p:custom,g:push");
    snapshot("custom-pvp");
    tags(0, "p:custom");
    snapshot("missing-mode");
    printf("null-mode=%d\n", replay_match("custom", NULL));

    const char *modes[] = {"checkpoint", "hunt", "survival", "outpost", "conquer", "push"};
    for (unsigned i = 0; i < sizeof(modes)/sizeof(*modes); ++i)
        printf("custom/%s=%d\n", modes[i], replay_match("custom", modes[i]));

    const char *names[] = {"nwi/coop", "nwi/coop_hardcore", "nwi/coop_elite", "nwi/conquer",
                           "nwi/pvp_sustained", "nwi/pvp_tactical", "nwi/comp", "custom"};
    for (unsigned i = 0; i < sizeof(names)/sizeof(*names); ++i) {
        select_page("nwi/all_default_coop");
        int coop = replay_match(names[i], "");
        select_page("nwi/all_pvp");
        printf("%s coop=%d pvp=%d\n", names[i], coop, replay_match(names[i], ""));
    }
}

extern void replay_show(struct row *, int);
static struct panel panels[2];
static int visible[2];

__attribute__((thiscall, force_align_arg_pointer))
void replay_showhide(struct panel *p, int index, int show) {
    if (p != panels && p != panels + 1) {
        if (!arrival_visibility(p, index, show)) refresh_visibility(p, index, show);
        return;
    }
    int id = p == panels ? 0 : 1;
    if (index != id) abort();
    visible[id] = show;
    printf(" call(%d,%d,%d)", id, index, show);
}

static void show_event(const char *event, struct row *r, int show) {
    printf("%s", event);
    replay_show(r, show);
    printf(" visible=%d,%d\n", visible[0], visible[1]);
}

static void page_switch(void) {
    struct child children[2] = {0};
    struct view views[2] = {0};
    struct row r = {0};
    for (int i = 0; i < 2; ++i) {
        children[i].widget = &views[i];
        panels[i].children = children;
        panels[i].count = 2;
        panels[i].last = 1;
        views[i].panel = &panels[i];
    }
    r.entry = children[0].widget;
    r.panel = &panels[0];
    r.entry2 = children[1].widget;
    r.panel2 = &panels[1];
    r.handle2 = 1;
    list = pass_list = &views[0];
    show_event("first-child", &r, 1);
    ping_gate = 1;
    r.flags = 128; /* F_AWAIT */
    show_event("blank", &r, 0);
    show_event("late-rules", &r, 1);
    list = &views[1];
    show_event("other-page", &r, 1);
    list = &views[0];
    show_event("return", &r, 1);
    r.flags = 0;
    show_event("answered", &r, 1);
    children[0].widget = NULL;
    show_event("missing-child", &r, 0);
    children[0].widget = r.entry;
    show_event("restored-child", &r, 0);
    ping_gate = 0;
    list = pass_list = NULL;
}

static void deadlines(void) {
    struct clock_data clock = {0};
    float ping;
    replay_globals = &clock;
    printf("cold due=%d\n", replay_due());
    /* Seed the state hook_req leaves after a request at game time zero. */
    full_time = clock.now;
    full_ok = 1;
    replay_stamp(&ping);
    const int ms[] = {0, 2999, 3000, 3001, 29999, 30000, 30001};
    for (unsigned i = 0; i < sizeof(ms)/sizeof(*ms); ++i) {
        clock.now = ms[i] / 1000.0f;
        int expired = replay_timeout(&ping);
        printf("t=%d timeout=%d due=%d\n", ms[i], expired, replay_due());
    }
    full_time = clock.now;
    replay_stamp(&ping);
    clock.now = 1;
    int expired = replay_timeout(&ping);
    printf("rewind timeout=%d due=%d\n", expired, replay_due());
    replay_globals = NULL;
    replay_stamp(&ping);
    expired = replay_timeout(&ping);
    printf("no-clock stamp=%.0f timeout=%d due=%d\n", ping, expired, replay_due());
}

extern int browser_humans(unsigned, unsigned);
extern int browser_flag_rejects(int, unsigned);

static void numeric_filters(void) {
    assert(browser_humans(5, 1) == 4);
    assert(browser_humans(1, 5) == 0);
    assert(browser_humans(0x80000000u, 0) == 0);
    assert(browser_humans(0, 0xffffffffu) == 1);
    for (int f = -2; f <= 2; ++f) {
        assert(browser_flag_rejects(f, 0) == (f > 0));
        assert(browser_flag_rejects(f, 1) == (f == 0));
        assert(browser_flag_rejects(f, 2) == (f >= 0));
    }
}

extern void home_tests(const char *);
extern void runtime_tests(void);
extern void table_tests(void);
extern void mute_tests(void);
extern void host_tests(void);
extern void service_tests(void);

int main(int argc, char **argv) {
    setbuf(stdout, NULL);
    if (argc != 2) return 2;
    if (!strncmp(argv[1], "home-", 5)) { home_tests(argv[1] + 5); return 0; }
    if (!strcmp(argv[1], "runtime")) { runtime_tests(); return 0; }
    if (!strcmp(argv[1], "tables")) { table_tests(); return 0; }
    if (!strcmp(argv[1], "mute")) { mute_tests(); return 0; }
    if (!strcmp(argv[1], "host")) { host_tests(); return 0; }
    if (!strcmp(argv[1], "services")) { service_tests(); return 0; }
    if (!strcmp(argv[1], "arrival")) { arrival_tests(); return 0; }
    if (!strcmp(argv[1], "cache")) { cache_tests(); return 0; }
    if (!strcmp(argv[1], "refresh")) { refresh_tests(); return 0; }
    if (strcmp(argv[1], "filters")) return 2;
    numeric_filters();
    playlists();
    page_switch();
    deadlines();
    return 0;
}
