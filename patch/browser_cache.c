#include "browser_row.h"

/* SBX is little endian like its x86 host. The two scalar blocks contain
 * IP and ports, then ping through mod. Never persist pointers or row flags. */
enum { SBX2 = 224, ENDPOINT = 8, STATS = 19 };

static void clear(unsigned char *dst, unsigned n) {
    while (n--) *dst++ = 0;
}

static void copy(unsigned char *dst, const unsigned char *src, unsigned n) {
    while (n--) *dst++ = *src++;
}

/* Destinations have already been cleared. Reserve the last byte for NUL. */
static void field(char *dst, const char *src, unsigned capacity) {
    for (unsigned i = 0; i + 1 < capacity && src[i]; ++i)
        dst[i] = src[i];
}

/* load_cache checks header, width and read length before calling here. */
void browser_decode(struct row *row, const unsigned char *record, unsigned width) {
    unsigned char *bytes = (unsigned char *)row;
    const char *text = (const char *)record;
    clear(bytes, sizeof *row);
    copy(bytes, record, ENDPOINT);
    copy(bytes + offsetof(struct row, ping), record + 8, STATS);
    field(row->name, text + 28, sizeof row->name);
    field(row->map, text + 92, sizeof row->map);
    field(row->playlist, text + 124, sizeof row->playlist);
    if (width == SBX2)
        field(row->mode, text + 192, sizeof row->mode);
    if (row->playlist[0]) row->flags = 1; /* F_PL */
}

void browser_encode(unsigned char *record, const struct row *row) {
    const unsigned char *bytes = (const unsigned char *)row;
    char *text = (char *)record;
    clear(record, SBX2);
    copy(record, bytes, ENDPOINT);
    copy(record + 8, bytes + offsetof(struct row, ping), STATS);
    field(text + 28, row->name, sizeof row->name);
    field(text + 92, row->map, sizeof row->map);
    field(text + 124, row->playlist, sizeof row->playlist);
    field(text + 192, row->mode, sizeof row->mode);
}
