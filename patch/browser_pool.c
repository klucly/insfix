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

/* qhead and qtail are adjacent in data.s. The index array lives separately.
 * Keep one slot empty to distinguish a full queue from an empty one. */
struct cursors { unsigned head, tail; };

static unsigned advance(unsigned index) {
    return (index + 1) % POOL_CAPACITY;
}

void rules_push(struct cursors *q, unsigned *indices, struct row *row, unsigned index) {
    if (row->flags & (F_PL | F_QUEUED | F_FLY)) return;
    if (!row->entry && !row->entry2) return;
    unsigned next = advance(q->tail);
    if (next == q->head) return;
    indices[q->tail] = index;
    q->tail = next;
    row->flags |= F_QUEUED;
}

/* Compaction invalidates every queued index. Active Steam handles remain
 * owned by the caller and must not be submitted a second time. */
void rules_rebuild(struct cursors *q, unsigned *indices, struct row *rows, unsigned count) {
    q->head = q->tail = 0;
    for (unsigned i = 0; i < count; ++i) {
        rows[i].flags &= ~F_QUEUED;
        rules_push(q, indices, &rows[i], i);
    }
}

struct row *rules_pop(struct cursors *q, const unsigned *indices, struct row *rows) {
    if (q->head == q->tail) return NULL;
    struct row *row = &rows[indices[q->head]];
    q->head = advance(q->head);
    row->flags &= ~F_QUEUED;
    return row;
}
