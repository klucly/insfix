/* Execute real paint and worker gates. Only the OS and game are simulated. */
#include "browser.h"
#include "../upd.h"

typedef int (__attribute__((stdcall)) *worker)(void *);
static worker queue[16];
static int head, tail, closed, reject, calls[6], starts, paints;
static unsigned char panel[0x200], record[128];
unsigned char fake_STATS_OBJ[0x200];
extern unsigned char upd_boot, upd_busy, js_once, menu_pending, menu_real;
extern unsigned char spam_busy, news_busy;
extern struct news_source news_pending, news_active;
extern void replay_spam_refresh(void);
extern void replay_paint(void *), replay_click(void);

void fake_vm_install(void) {}
void fake_fav_on_menu(void) { ++paints; }
void fake_menu_begin(void) { if (++starts == 2) js_once = 1; }
void *fake_nwi_lookup(void) { return panel[0x1b1] ? record : NULL; }

WIN void *service_load(const char *name, void *file, unsigned flags) {
    assert(!file && !flags && !strcasecmp(name, "kernel32.dll"));
    return reject == 2 ? NULL : panel;
}
static WIN unsigned launch(void *attrs, unsigned stack, worker fn, void *arg,
                           unsigned flags, void *id) {
    assert(!attrs && !stack && fn && !arg && !flags && !id);
    if (reject) return 0;
    assert(tail < 16);
    queue[tail++] = fn;
    return 123;
}
WIN void *service_proc(void *lib, const char *name) {
    assert(lib == panel && !strcmp(name, "CreateThread"));
    return reject == 3 ? NULL : launch;
}

WIN int service_close(unsigned handle) {
    assert(handle == 123);
    ++closed;
    return 1;
}

__attribute__((force_align_arg_pointer))
int upd_go(void *imports, int mode, void *spam, struct news_source *source) {
    assert(imports && spam && mode >= 0 && mode < 6);
    assert(source == (mode == 5 ? &news_active : &news_pending));
    if (mode == 0 || mode == 1) {
        strcpy(source->url, mode ? "second" : "first");
        strcpy(source->sig, "signature");
    }
    if (mode == 5) {
        assert(!strcmp(source->url, calls[5] ? "second" : "first"));
        assert(!strcmp(source->sig, "signature"));
    }
    ++calls[mode];
    return mode == 1 && calls[1] == 2 ? -1 : 0; /* Worker reported failure. */
}
static void finish(int mode) {
    int before = calls[mode];
    assert(head < tail && queue[head++](NULL) == 0);
    assert(calls[mode] == before + 1);
}

static void cooldown(void) {
    int before = tail;
    for (int i = 0; i < 30; ++i) replay_paint(panel);
    assert(tail == before);
}

void service_tests(void) {
    for (reject = 2; reject <= 3; ++reject) {
        replay_click();
        assert(!upd_busy && !tail && !calls[1]);
    }
    reject = 1;
    replay_paint(panel);
    assert(!upd_boot && !upd_busy && !tail && !calls[0] && starts == 1);
    reject = 0;
    cooldown();
    fake_STATS_OBJ[0x60] = 1;
    fake_STATS_OBJ[0x88] = 42;
    fake_STATS_OBJ[0x168] = 21;
    fake_STATS_OBJ[0xa4] = 12;
    fake_STATS_OBJ[0x184] = 6;
    record[0x14] = 9;
    replay_paint(panel);
    assert(upd_boot && upd_busy && starts == 2 && menu_pending && !menu_real);
    replay_click();
    panel[0x1b1] = 1;
    replay_paint(panel);
    assert(tail == 2 && starts == 2 && paints == 33 && menu_real && !menu_pending);
    assert(record[0x30] == 42 && record[0x10] == 21);
    assert(record[0x2c] == 12 && record[0x0c] == 6 && record[0x14] == 9);
    replay_spam_refresh();
    assert(spam_busy && tail == 2);
    finish(0);
    assert(!upd_busy && spam_busy);
    reject = 1;
    replay_paint(panel);
    assert(!upd_busy && !news_busy && news_pending.url[0]);
    reject = 0;
    cooldown();
    replay_paint(panel);
    assert(upd_busy && news_busy && !news_pending.url[0] && tail == 4);
    replay_click();
    assert(tail == 4);
    finish(3);
    assert(!spam_busy);
    /* Finish repair before news and allow the next verified publication. */
    worker news = queue[head];
    queue[head] = queue[head + 1];
    queue[head + 1] = news;
    finish(4);
    replay_click();
    replay_click();
    assert(tail == 5 && upd_busy);
    queue[head] = queue[head + 1];
    queue[head + 1] = news;
    finish(1);
    replay_paint(panel);
    assert(news_busy && tail == 5);
    finish(5);
    replay_paint(panel);
    finish(5);
    replay_spam_refresh();
    replay_spam_refresh();
    finish(2);
    replay_paint(panel);
    assert(tail == head && calls[4] == 1 && calls[0] == 1 && calls[3] == 1);
    reject = 1;
    replay_click();
    assert(!upd_busy && calls[1] == 1 && head == tail);
    reject = 0;
    replay_click();
    assert(upd_busy && calls[1] == 1);
    finish(1);
    assert(!upd_busy && closed == tail);
}
