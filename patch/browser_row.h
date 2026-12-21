#ifndef INSFIX_BROWSER_ROW_H
#define INSFIX_BROWSER_ROW_H
#include <stddef.h>

enum { POOL_CAPACITY = 512, F_PL = 1, F_QUEUED = 2, F_FLY = 4, F_SEEN = 16 };
enum { HOME_CAPACITY = 128 };

struct favorite {
    unsigned ip;
    unsigned short port, query;
    unsigned app;
};
_Static_assert(sizeof(struct favorite) == 12, "FSIZE");

/* Native 32-bit layout from cave32/base.s, shared with the replay. */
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

_Static_assert(offsetof(struct row, port) == 4, "O_CPORT");
_Static_assert(offsetof(struct row, players) == 28, "O_PLAYERS");
_Static_assert(offsetof(struct row, query) == 6, "O_QPORT");
_Static_assert(offsetof(struct row, entry) == 12, "O_ENTRY");
_Static_assert(offsetof(struct row, entry2) == 244, "O_ENTRY2");
_Static_assert(sizeof(struct row) == 252, "ESIZE");
_Static_assert(offsetof(struct row, flags) == 8, "O_FLAGS");
_Static_assert(offsetof(struct row, ping) == 24, "O_PING");
_Static_assert(offsetof(struct row, mod) == 42, "O_MOD");
_Static_assert(offsetof(struct row, name) == 44, "O_NAME");
_Static_assert(offsetof(struct row, mode) == 204, "O_MODE");
#endif
