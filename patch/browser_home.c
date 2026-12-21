#include "browser_row.h"
#include "upd.h"

/* Steam favorites and Home use the connection port. A query port may
 * change between the saved snapshot and the live server response. */
int home_index(const struct row *rows, unsigned count, unsigned ip, unsigned short port) {
    for (unsigned i = 0; i < count; ++i)
        if (rows[i].ip == ip && rows[i].port == port) return (int)i;
    return -1;
}

const struct favorite *home_favorite(const struct favorite *favorites, unsigned count,
                                      unsigned ip, unsigned short port) {
    for (unsigned i = 0; i < count; ++i)
        if (favorites[i].ip == ip && favorites[i].port == port) return &favorites[i];
    return NULL;
}

static void insert(struct row *rows, unsigned *count, const struct favorite *fav) {
    if (*count < HOME_CAPACITY)
        rows[(*count)++] = (struct row){.ip = fav->ip, .port = fav->port, .query = fav->query};
}

static void remove_at(struct row *rows, unsigned *count, unsigned index) {
    unsigned last = --*count;
    if (index != last) rows[index] = rows[last];
}

void home_seed(struct row *rows, unsigned *count, const struct favorite *favorites,
               unsigned n, const struct spam_state *spam) {
    for (unsigned i = 0; i < n && *count < HOME_CAPACITY; ++i) {
        const struct favorite *f = &favorites[i];
        if (!spam_hit(f->ip, spam) && home_index(rows, *count, f->ip, f->port) < 0)
            insert(rows, count, f);
    }
}

void home_prune(struct row *rows, unsigned *count, const struct favorite *favorites, unsigned n) {
    /* Walk backwards so the last row moved into a gap has already passed. */
    for (unsigned i = *count; i > 0; --i) {
        struct row *r = &rows[i - 1];
        if (r->players <= 0 && !home_favorite(favorites, n, r->ip, r->port))
            remove_at(rows, count, i - 1);
    }
}

/* Only accept a refresh over a nonempty snapshot when at least one
 * previously published server answered. The caller handles restoration. */
int home_kept(const struct row *rows, unsigned count, const struct row *saved, unsigned n) {
    for (unsigned i = 0; i < n; ++i) {
        int index = home_index(rows, count, saved[i].ip, saved[i].port);
        if (index >= 0 && (rows[index].flags & F_SEEN)) return 1;
    }
    return 0;
}

unsigned home_compact(struct row *rows, unsigned count) {
    unsigned kept = 0;
    for (unsigned i = 0; i < count; ++i) {
        if (!(rows[i].flags & F_SEEN)) continue;
        if (i != kept) rows[kept] = rows[i];
        rows[kept++].flags &= ~F_SEEN;
    }
    return kept ? kept : count;
}

/* The Steam item stays in the adapter. Pass the spam result separately
 * from the endpoint so it cannot replace the IP during favorite lookup. */
struct row *home_arrival(struct row *rows, unsigned *count,
                         const struct favorite *favorites, unsigned n,
                         unsigned ip, unsigned short port, int players,
                         int blocked, int refreshing) {
    int index = home_index(rows, *count, ip, port);
    if (blocked || (players <= 0 && !home_favorite(favorites, n, ip, port))) {
        /* Keep saved rows visible until the complete refresh is assessed. */
        if (index >= 0 && !refreshing) remove_at(rows, count, index);
        return NULL;
    }
    if (index >= 0) return &rows[index];
    if (*count >= HOME_CAPACITY) return NULL;
    struct row *row = &rows[(*count)++];
    *row = (struct row){0};
    return row;
}

/* Reconcile only the edited endpoint after rereading Steam favorites. */
void home_edit(struct row *rows, unsigned *count, const struct favorite *favorites, unsigned n,
               unsigned ip, unsigned short port, int adding) {
    int index = home_index(rows, *count, ip, port);
    if (adding && index < 0) {
        const struct favorite *f = home_favorite(favorites, n, ip, port);
        if (f) insert(rows, count, f);
    } else if (!adding && index >= 0 && rows[index].players <= 0) {
        remove_at(rows, count, index);
    }
}
