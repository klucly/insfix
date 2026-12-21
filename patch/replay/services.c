/* Execute real paint and worker gates. Only the OS and game are simulated. */
#include "browser.h"

typedef int (__attribute__((stdcall)) *worker)(void *);
static worker queue[16];
static int head, tail, reject, calls[6], starts, paints;
static unsigned char panel[0x200], record[128];
unsigned char fake_STATS_OBJ[0x200];
extern unsigned char upd_boot, upd_busy, js_once, menu_pending, menu_real;
extern void replay_paint(void *), replay_click(void);

void fake_vm_install(void) {}
void fake_fav_on_menu(void) { ++paints; }
void fake_menu_begin(void) { if (++starts == 2) js_once = 1; }
void *fake_nwi_lookup(void) { return panel[0x1b1] ? record : NULL; }

WIN void *service_load(const char *name, void *file, unsigned flags) {
    assert(!file && !flags && !strcasecmp(name, "kernel32.dll"));
    return panel;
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
    return launch;
}

__attribute__((force_align_arg_pointer))
int upd_go(void *imports, int mode, void *spam) {
    assert(imports && spam && mode >= 0 && mode < 6);
    ++calls[mode];
    return 0;
}
static void finish(int mode) {
    int before = calls[mode];
    assert(head < tail && queue[head++](NULL) == 0);
    assert(calls[mode] == before + 1);
}

void service_tests(void) {
    reject = 1;
    replay_paint(panel);
    assert(!upd_boot && !upd_busy && !tail && !calls[0] && starts == 1);
    reject = 0;
    fake_STATS_OBJ[0x60] = 1;
    fake_STATS_OBJ[0x88] = 42;
    replay_paint(panel);
    assert(upd_boot && upd_busy && starts == 2 && menu_pending && !menu_real);
    replay_click();
    panel[0x1b1] = 1;
    replay_paint(panel);
    assert(tail == 1 && starts == 2 && paints == 3 && menu_real && !menu_pending);
    assert(record[0x30] == 42);
    finish(0);
    assert(!upd_busy);
    replay_click();
    replay_click();
    assert(tail == 2 && upd_busy);
    finish(1);
    reject = 1;
    replay_click();
    assert(!upd_busy && calls[1] == 2); /* Existing synchronous fallback. */
}
