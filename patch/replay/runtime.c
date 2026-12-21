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

void runtime_tests(void) {
    commands();
    line();
    items();
}
