/* The real cache codec calls these in-memory Win32 file operations. */
#include "browser.h"

enum { TXT = 1, TMP, TRACE, LIMIT = 12 + 512 * 224 };
struct file { unsigned size; unsigned char data[LIMIT]; };
static struct file files[4], expected;
static unsigned active, pos, writes, reads;

unsigned cache_writes(void) { return writes; }

WIN unsigned replay_module(void *module, unsigned short *out, unsigned cap) {
    const char path[] = "C:\\game.exe";
    assert(!module && cap >= sizeof path);
    for (unsigned i = 0; i < sizeof path; ++i) out[i] = path[i];
    return sizeof path - 1;
}

WIN unsigned replay_open(const unsigned short *name, unsigned access, unsigned share,
                         void *security, unsigned disposition, unsigned attrs, void *tmpl) {
    char path[128];
    for (unsigned i = 0; ; ++i) {
        assert(i < sizeof path && name[i] < 128);
        if (!(path[i] = name[i])) break;
    }
    assert(!active && share == 1 && !security && attrs == 128 && !tmpl);
    if (!strcmp(path, "C:\\insurgency\\html\\menu_servers.js")) return (unsigned)-1;
    const char *prefix = "C:\\insurgency\\cfg\\serverbrowser_";
    assert(!strncmp(path, prefix, strlen(prefix)));
    const char *suffix = path + strlen(prefix);
    if (!strcmp(suffix, "cache.txt")) active = TXT;
    else if (!strcmp(suffix, "cache.tmp")) active = TMP;
    else if (!strcmp(suffix, "trace.txt")) active = TRACE;
    else abort();
    pos = 0;
    if (access == 0x80000000u) {
        assert(active == TXT && disposition == 3);
        ++reads;
        if (!files[TXT].size) { active = 0; return (unsigned)-1; }
    } else {
        assert(access == 0x40000000u && disposition == 2);
        files[active].size = 0;
        if (active == TXT) ++writes;
    }
    return active;
}

WIN int replay_read(unsigned fd, void *buf, unsigned n, unsigned *done, void *async) {
    assert(fd == active && fd == TXT && !async);
    unsigned left = files[fd].size - pos;
    *done = n < left ? n : left;
    memcpy(buf, files[fd].data + pos, *done);
    pos += *done;
    return 1;
}

WIN int replay_write(unsigned fd, const void *buf, unsigned n, unsigned *done, void *async) {
    assert(fd == active && active && !async && n <= LIMIT - pos);
    memcpy(files[fd].data + pos, buf, n);
    pos += n;
    files[fd].size = pos;
    *done = n;
    return 1;
}

WIN int replay_close(unsigned fd) {
    assert(active && active == fd);
    active = 0;
    return 1;
}

/* Independent little-endian wire fixtures. SBX1 lacks the final mode string. */
static void fixture(struct file *f, int version, unsigned n) {
    unsigned width = version == 1 ? 192 : 224;
    f->size = 12 + (n > 512 ? 0 : n * width);
    memset(f->data, 0, f->size);
    memcpy(f->data, version == 1 ? "SBX1" : "SBX2", 4);
    memcpy(f->data + 4, &n, 4);
    for (unsigned i = 0; i < n && n <= 512; ++i) {
        unsigned char *r = f->data + 8 + i * width;
        unsigned fields[] = {i+1, 0x69886987, 42+i, 8, 32, 1};
        memcpy(r, fields, sizeof fields);
        r[24] = 1;
        r[25] = i % 2;
        r[26] = 1 - r[25];
        memcpy(r+28, "server", 6);
        memcpy(r+92, "map", 3);
        memcpy(r+124, "nwi/coop", 8);
        if (version == 2) memcpy(r+192, "hunt", 4);
    }
    memcpy(f->data + f->size - 4, f->data, 4);
}

static void load(const char *event, unsigned n) {
    loaded = count = 0;
    unsigned before = reads;
    replay_load();
    replay_load();
    assert(!active && reads == before + 1 && loaded && !in_list && count == n);
    printf("cache %s count=%u guard=%u\n", event, count, in_list);
}

void cache_tests(void) {
    load("missing", 0);
    fixture(&files[TXT], 1, 2);
    load("SBX1", 2);
    assert(tab[1].flags == 1 && !tab[1].mode[0] && tab[1].official == 1);
    fixture(&expected, 2, 2);
    for (int i = 0; i < 2; ++i) memset(expected.data + 8 + 224*i + 192, 0, 32);
    replay_save();
    assert(files[TXT].size == expected.size && !memcmp(files[TXT].data, expected.data, expected.size));
    fixture(&files[TXT], 2, 512);
    load("SBX2", 512);
    assert(tab[511].ip == 512 && !strcmp(tab[511].mode, "hunt"));
    expected = files[TXT];
    replay_save();
    for (int fd = TXT; fd <= TMP; ++fd) {
        assert(files[fd].size == expected.size && !memcmp(files[fd].data, expected.data, expected.size));
    }
    printf("cache roundtrip bytes=%u\n", expected.size);
    fixture(&files[TXT], 2, 513);
    load("oversize", 0);
    fixture(&files[TXT], 2, 0);
    load("zero", 0);
    fixture(&files[TXT], 2, 1);
    files[TXT].data[0] = 'X';
    load("bad-header", 0);
    fixture(&files[TXT], 2, 1);
    load("single", 1);
    files[TXT].data[235] = 'X';
    load("bad-tail", 0);
    fixture(&files[TXT], 2, 1);
    --files[TXT].size;
    load("short-trailer", 0);
    files[TXT].size = 231;
    load("short-record", 0);
    files[TXT].size = 7;
    load("short-header", 0);
    /* Unterminated fields, padding and runtime bindings must not leak. */
    fixture(&files[TXT], 2, 1);
    unsigned char *record = files[TXT].data + 8;
    memset(record + 27, 'x', 224 - 27);
    record[124] = 0;
    memset(tab, 0xff, sizeof *tab);
    loaded = count = 0;
    replay_load();
    assert(count == 1 && !tab->flags && !tab->entry && !tab->panel2);
    assert(tab->name[62] == 'x' && !tab->name[63] && !tab->map[31] && !tab->mode[31]);
    tab->entry = tab->panel2 = tab;
    tab->flags = ~0u;
    tab->unused = 0xff;
    tab->mode[31] = 'x';
    replay_save();
    assert(!record[27] && !record[91] && !record[123] && !record[223]);
    for (int i = 124; i < 192; ++i) assert(!record[i]);

    /* A cache read must not alias the master callback guard. */
    for (int version = 1; version <= 2; ++version) {
        fixture(&files[TXT], version, 1);
        for (int truncated = 0; truncated < 2; ++truncated) {
            files[TXT].size -= truncated;
            loaded = count = 0;
            in_list = 1;
            replay_load();
            assert(in_list == 1 && count == (unsigned)!truncated && !active);
        }
    }
    in_list = 0;
    files[TXT].size = 7;
    unsigned before = writes;
    replay_save();
    assert(!active && writes == before && files[TXT].size == 7);
}

void seed_cache(void) {
    fixture(&files[TXT], 2, 2);
}
