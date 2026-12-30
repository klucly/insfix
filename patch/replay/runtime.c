/* Contract tests at the actual stack-realigning cdecl entry points. */
#include "browser.h"

extern int menu_command(const char *, unsigned *);
extern int menu_line(const struct row *, const struct favorite *, unsigned, char *);
extern void menu_rule(struct row *, const char *, const char *);
extern unsigned menu_filters_fill(char *, int, unsigned);
extern void server_restore(void *, const struct row *);
extern void server_arrive(struct row *, const void *, int);
extern int server_peek(const void *, char *, char *);
extern void replay_tags(const void *, struct row *);
extern void widget_set(struct row *, unsigned, unsigned, unsigned);
extern uint64_t widget_get(const struct row *, unsigned);
extern void widget_clear(struct row *, unsigned);

static void commands(void) {
    unsigned pair[2];
    assert(menu_command("https://example.org/", pair) == 0);
    assert(menu_command("fav://192.0.2.255:27015", pair) == 3);
    assert(pair[0] == 0xc00002ff && pair[1] == 27015);
    assert(menu_command("unfav://01..3.4:65535", pair) == 2);
    assert(pair[0] == 0x01000304 && pair[1] == 65535);
    assert(menu_command("fav://192.0.2.1:0", pair) == 1);
    assert(menu_command("fav://192.0.2.1:65536", pair) == 1);
    assert(menu_command("fav://256.0.2.1:1", pair) == 1);
    assert(menu_command("fav://192.0.2.1:1/", pair) == 1);
    assert(menu_command("restart://", pair) == 4);
    assert(menu_command("update://now", pair) == 5);
    assert(menu_command("favs://", pair) == 6);
    assert(menu_command("reload://", pair) == 7);
    assert(menu_command("filt://coop", pair) == 8);
    assert(menu_command("filt://pvp", pair) == 9);
    assert(menu_command("filt://both", pair) == 10);
    assert(menu_command("filt://both/", pair) == 1);
    char filters[2048];
    assert(menu_filters_fill(filters, 1, 4294967295u) == 4);
    assert(!strcmp(filters + 1536, "gametagsand") && !strcmp(filters + 1792, "v:4294967295"));
    assert(menu_filters_fill(filters, 0, 0) == 3);
    assert(!strcmp(filters, "dedicated") && !strcmp(filters + 256, "1"));
    assert(!strcmp(filters + 512, "secure") && !strcmp(filters + 768, "1"));
    assert(!strcmp(filters + 1024, "gametagsnor") && !strcmp(filters + 1280, "mm:ignore"));
    for (unsigned i = 1536; i < sizeof filters; ++i) assert(!filters[i]);
}

static void line(void) {
    struct row row = {.ip = 0xc0000201, .port = 27015, .ping = -1, .max = 8,
                      .name = "a\"b\\c\t\n", .map = "market"};
    struct favorite fav[64] = {{row.ip, row.port, 27016, 222880}};
    char out[640];
    assert(!menu_line(&row, fav, 0, out));
    menu_rule(&row, "gamemode", "hunt");
    menu_rule(&row, "gamemode", "ignored");
    menu_rule(&row, "mod_support", "2suffix");
    assert(menu_line(&row, fav, 1, out));
    assert(!strcmp(out, "[\"192.0.2.1\",27015,0,8,4294967295,1,\"a\\\"b\\\\c\",\"market\",\"hunt\",1],\n"));
    row.players = 1;
    menu_rule(&row, "mod_support", "0");
    assert(menu_line(&row, fav, 0, out));
    assert(!strcmp(out, "[\"192.0.2.1\",27015,1,8,4294967295,0,\"a\\\"b\\\\c\",\"market\",\"hunt\",0],\n"));
    row.port = 0;
    assert(!menu_line(&row, fav, 1, out));
}

static void items(void) {
    unsigned char storage[385] = {0}, *item = storage + 1;
    char *tags = (char *)item + 0xec, playlist[64], mode[32];
    struct row row = {.ip = 1, .port = 27015, .query = 27016, .ping = 4, .players = 3, .bots = 1,
                      .max = 12, .mod = 1, .password = 1, .name = "test", .map = "market",
                      .mode = "hunt", .playlist = "nwi/coop"};
    server_restore(item, &row);
    assert(!strcmp(tags, "g:hunt,p:nwi/coop,pure:0"));
    assert(!strcmp((char *)item + 14, "insurgency") && item[12] == 1);
    struct row copy = {0};
    server_arrive(&copy, item, 0);
    row.flags = F_PL | F_SEEN;
    row.mod = 0; /* Populated later from game keyvalues. */
    assert(!memcmp(&row, &copy, sizeof row));
    strcpy(tags, "g:checkpoint,p:,p:custom,g:hunt,p:other");
    assert(server_peek(item, playlist, mode));
    assert(!strcmp(mode, "checkpoint") && !strcmp(playlist, "custom"));
    replay_tags(item, &copy);
    assert(!strcmp(copy.mode, "hunt") && !strcmp(copy.playlist, "other"));
    server_arrive(&copy, item, 1);
    assert(!strcmp(copy.mode, "checkpoint"));
    tags[0] = 0;
    replay_tags(item, &copy);
    assert(!strcmp(copy.mode, "checkpoint"));
    strcpy(tags, "cp:ignored");
    replay_tags(item, &copy);
    assert(!copy.mode[0] && !strcmp(copy.playlist, "other"));
    memset(tags, 'x', 128);
    memcpy(tags, "p:", 2);
    replay_tags(item, &copy);
    assert(strlen(copy.playlist) == 63 && !copy.mode[0]);
    widget_set(&copy, 11, 0, 21);
    widget_set(&copy, 12, 1, 22);
    assert(widget_get(&copy, 11) == (21ull << 32));
    widget_clear(&copy, 11);
    assert(!widget_get(&copy, 11) && widget_get(&copy, 12) == (22ull << 32) + 1);
}

extern unsigned char vars[], in_pump, did_save, need_sort, full_ok;
extern unsigned qhead, qtail, inflight, responded;
extern int ping_at;
extern float pass_t0;
extern int request_choice(void *, void *, int), pump_begin(void *), save_due(void *), rules_ready(void *);
extern int ping_ready(void *, struct row *), rebuild_choice(void *, void *, int, int, int, int, int, int, int);
extern struct row *ping_next(void *, struct row *);
extern struct view *take_sort(void *);

static void scheduler(void) {
    struct view first = {0}, second = {0};
    struct clock_data clock = {.now = 11};
    replay_globals = &clock;
    count = 3;
    full_time = 10;
    full_ok = 1;
    assert(request_choice(vars, &first, 0) == 1);
    assert(request_choice(vars, &first, 1) == 1);
    clock.now = 40;
    assert(!request_choice(vars, &first, 1));
    state = 1;
    list = refreshing = &first;
    assert(request_choice(vars, &first, 0) == 1);
    assert(request_choice(vars, &second, 0) == 2);
    assert(request_choice(vars, &first, 1) == 2);
    responded = 1;
    assert(rebuild_choice(vars, list, 1, 0, 1, 0, 0, 0, 0) == 1);
    assert(rebuild_choice(vars, list, 0, 0, 1, 0, 0, 0, 0) == 2);
    assert(rebuild_choice(vars, list, 1, 1, 0, 0, 1, 2, 0) == 1);
    assert(rebuild_choice(vars, list, 0, 1, 0, 0, 0, 0, 1) == 3);
    assert(rebuild_choice(vars, list, 0, 1, 0, 0, 0, 0, 0) == 4);
    need_sort = 1;
    assert(!take_sort(vars) && need_sort);
    cb_depth = 1;
    assert(!pump_begin(vars) && !in_pump);
    cb_depth = 0;
    state = 2;
    assert(take_sort(vars) == list && !need_sort);
    ping_gate = need_paint = 1;
    pass_list = list;
    assert(!rebuild_choice(vars, list, 0, 0, 1, 0, 0, 0, 0));
    assert(pump_begin(vars) == 1 && !need_paint && !pump_begin(vars));
    in_pump = 0;
    pass_list = &second;
    need_paint = 1;
    assert(pump_begin(vars) == 2);
    inflight = 1;
    pass_t0 = clock.now;
    tab[0].flags = F_FLY | F_PL;
    tab[2].flags = 128;
    assert(!ping_ready(vars, tab) && inflight == 1);
    clock.now += 3;
    assert(ping_ready(vars, tab) && !inflight && tab[0].flags == F_PL);
    assert(ping_next(vars, tab) == tab + 2 && ping_at == 3 && !ping_next(vars, tab));
    qtail = 1;
    assert(!rules_ready(vars));
    ping_gate = 0;
    assert(rules_ready(vars) && !save_due(vars));
    qhead = 1;
    assert(!rules_ready(vars) && save_due(vars));
    did_save = 1;
    assert(!save_due(vars));
    replay_globals = NULL;
    list = refreshing = pass_list = NULL;
}

extern int option_command(const char *);
extern void version_label(char *, const char *);
extern int module_path(unsigned short *, unsigned, const unsigned short *, int);

static void ui(void) {
    assert(option_command("SpamOff") == 1 && option_command("SpamOn") == 2);
    assert(option_command("SpamToggle") == 3 && option_command("BtnInsFix") == 4);
    assert(option_command("InsFixRelease") == 5 && option_command("InsFixPrerelease") == 6);
    assert(!option_command("SpamOnx") && !option_command("spamoff"));
    char label[65] = "Version";
    version_label(label, " test");
    assert(!strcmp(label, "Version test"));
    memset(label, 'a', sizeof(label));
    label[62] = 0;
    version_label(label, "XY");
    assert(label[62] == 'X' && !label[63] && label[64] == 'a');
    label[63] = 'Z';
    version_label(label, "XY");
    assert(label[62] == 'X' && !label[63] && label[64] == 'a');

    unsigned short path[520] = u"C:\\\u03b1/game.exe";
    const unsigned short suffix[] = u"cfg\\x";
    assert(module_path(path, 13, suffix, 0));
    assert(!memcmp(path, u"C:\\\u03b1/cfg\\x", sizeof(u"C:\\\u03b1/cfg\\x")));
    assert(module_path(path, 10, suffix, 1));
    assert(!memcmp(path, u"C:\\\u03b1/cfg\\cfg\\x", sizeof(u"C:\\\u03b1/cfg\\cfg\\x")));
    assert(!module_path(path, 0, suffix, 0));
    assert(!module_path(path, 290, suffix, 0));
    assert(!module_path(path, 489, suffix, 1));
}

void runtime_tests(void) {
    ui();
    scheduler();
    commands();
    line();
    items();
}
