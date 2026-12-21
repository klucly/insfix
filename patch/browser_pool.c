#include "browser_row.h"

/* Play keys on the query port. The connection port may change on refresh. */
struct row *pool_find(struct row *rows, unsigned count, unsigned ip, unsigned short query) {
    for (unsigned i = 0; i < count; ++i)
        if (rows[i].ip == ip && rows[i].query == query) return &rows[i];
    return NULL;
}

/* Both arrival paths fill the endpoint immediately after claiming the slot.
 * Updating an existing row must preserve both pages' live widget bindings. */
struct row *pool_claim(struct row *rows, unsigned *count, unsigned ip, unsigned short query) {
    struct row *row = pool_find(rows, *count, ip, query);
    if (row || *count >= POOL_CAPACITY) return row;
    row = &rows[(*count)++];
    *row = (struct row){0};
    return row;
}

int pool_has_tags(const struct row *rows, unsigned count) {
    for (unsigned i = 0; i < count; ++i)
        if (rows[i].flags & F_PL) return 1;
    return 0;
}
