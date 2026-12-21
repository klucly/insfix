#ifndef REPLAY_BROWSER_H
#define REPLAY_BROWSER_H
#include <assert.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define METHOD __attribute__((thiscall, force_align_arg_pointer))
#define WIN __attribute__((stdcall, force_align_arg_pointer))

struct page {
    char pad[0x2d5], playlist[128], gap[0x93];
    struct view *view;
    char unused[24];
    int mode;
};
struct row {
    unsigned ip;
    unsigned short port, query;
    unsigned flags;
    void *entry;
    int handle;
    void *panel;
    int ping, players, max, bots;
    unsigned char password, official, mod, unused;
    char name[64], map[32], playlist[64], mode[32];
    int handle2;
    void *panel2, *entry2;
    char tail[4];
};
struct clock_data { char pad[12]; float now; };
struct child { void *widget; char pad[12]; };
struct panel {
    void **methods;
    char pad[0x188];
    struct child *children;
    int count;
    char unused[24];
    int last, reserved;
    int *indices, capacity, grow, length, *elements;
    char layout[0x30];
};
struct view { char pad[0x194]; struct panel *panel; char rest[0x44]; void *filters; char tail[0x1b8]; };
_Static_assert(sizeof(struct row) == 252, "row size");
_Static_assert(offsetof(struct page, mode) == 0x404, "page mode");
_Static_assert(offsetof(struct panel, length) == 0x1c0, "visible vector");

extern struct clock_data *replay_globals;
extern struct page *mm;
extern struct view *list, *pass_list, *refreshing;
extern struct row tab[512];
extern unsigned count;
extern unsigned char ping_gate, in_list, loaded, state, cb_depth, in_req;
extern unsigned char did_hide, need_paint;
extern float full_time;
extern unsigned char full_ok;
void replay_load(void);
void replay_save(void);
void seed_cache(void);
void arrival_tests(void);
int arrival_visibility(struct panel *, int, int);
void cache_tests(void);
void refresh_tests(void);
void refresh_visibility(struct panel *p, int index, int show);
unsigned cache_writes(void);
#endif
