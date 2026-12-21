/* Fixed, synthetic Play inputs. No Steam, network, or game files. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

struct page { char pad[0x2d5], playlist[128]; };
struct item { char pad[0xec], tags[128]; };
struct row {
    char pad[8];
    unsigned flags;
    void *entry;
    int handle;
    void *panel;
    char rest[116], playlist[64], mode[32];
    int handle2;
    void *panel2, *entry2;
    char tail[4];
};
_Static_assert(sizeof(struct row) == 252, "browser row size");
struct clock_data { char pad[12]; float now; };
struct clock_data *replay_globals;
extern struct page *mm;
extern float full_time;
extern unsigned char full_ok;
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

static void playlists(void) {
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

/* A list points to its panel at +0x194. Each child occupies 16 bytes. */
struct child { void *widget; char pad[12]; };
struct panel {
    char pad[0x18c];
    struct child *children;
    int count;
    char unused[24];
    int last;
};
struct view { char pad[0x194]; struct panel *panel; };
extern struct view *list, *pass_list;
extern unsigned char ping_gate;
extern void replay_show(struct row *, int);
static struct panel panels[2];
static int visible[2];

__attribute__((thiscall, force_align_arg_pointer))
void replay_showhide(struct panel *p, int index, int show) {
    if (p != panels && p != panels + 1) abort();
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

int main(void) {
    playlists();
    page_switch();
    deadlines();
    return 0;
}
