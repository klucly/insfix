/* Exercise the real installer with a synthetic engine and simulated Win32 imports. */
#include "browser.h"

extern void vm_install(void);
extern int upd_restart_go(void);
extern unsigned char snd_ok;
extern void *snd_cont, *fake_IAT_LOADLIB, *fake_IAT_GETPROC, *fake_IAT_GETMOD;
static unsigned char engine[0x30000];
static unsigned char *const entry = engine + 0x2f870;
static const unsigned char prologue[] = {0x55, 0x8b, 0xec, 0xb9, 1, 0, 0, 0};
static int kernel, engine_loaded, protects, flushes, launches;
static void *local_slot;
enum { OK, NO_PROTECT, NO_FLUSH, DENIED, FLUSH_FAILED, RESTORE_FAILED };
static int fault;

static WIN int module(unsigned flags, const void *name, void **out) {
    assert(flags == 2 && !((uintptr_t)name & 1));
    assert(!memcmp(name, u"engine.dll", sizeof(u"engine.dll")));
    local_slot = out;
    *out = engine;
    return engine_loaded;
}

static WIN void *load(const char *name, void *file, unsigned flags) {
    assert(!strcmp(name, "kernel32.dll") && !file && !flags);
    return &kernel;
}

static WIN int protect(void *addr, unsigned size, unsigned prot, unsigned *old) {
    assert(addr == entry && size == 8 && old == local_slot);
    assert(prot == (protects ? 0x80u : 0x40u)); /* Restore the exact original flags. */
    assert(flushes == protects);
    *old = 0x80;
    ++protects;
    return fault != DENIED && !(protects == 2 && fault == RESTORE_FAILED);
}

static WIN int flush(int process, void *addr, unsigned size) {
    assert(process == -1 && addr == entry && size == 8 && protects == 1);
    assert(entry[0] == 0xe9 && snd_cont == entry + 8);
    ++flushes;
    return fault != FLUSH_FAILED;
}

static WIN void *resolve(void *lib, const char *name) {
    assert(lib == &kernel);
    if (!strcmp(name, "VirtualProtect")) return fault == NO_PROTECT ? NULL : protect;
    if (!strcmp(name, "FlushInstructionCache")) return fault == NO_FLUSH ? NULL : flush;
    assert(!strcmp(name, "CreateProcessW"));
    ++launches;
    return NULL; /* Stop before starting a process. */
}

static void check(int error, int status, int calls) {
    fault = error;
    snd_ok = protects = flushes = 0;
    snd_cont = NULL;
    memcpy(entry, prologue, sizeof prologue);
    vm_install();
    vm_install(); /* No second write or retry after a permanent failure. */
    assert(snd_ok == status && protects == calls);
    if (status == 2) {
        assert(!flushes && !snd_cont && !memcmp(entry, prologue, sizeof prologue));
    } else {
        assert(flushes == 1 && snd_cont == entry + 8);
    }
}

void host_tests(void) {
    fake_IAT_GETMOD = module;
    fake_IAT_GETPROC = resolve;
    fake_IAT_LOADLIB = load;
    vm_install();
    assert(!snd_ok); /* engine.dll has not loaded yet. */
    engine_loaded = 1;
    vm_install();
    assert(snd_ok == 2 && !protects); /* Unexpected entry bytes. */
    check(OK, 1, 2);
    check(NO_PROTECT, 2, 0);
    check(NO_FLUSH, 2, 0);
    check(DENIED, 2, 1);
    check(FLUSH_FAILED, 3, 2);
    check(RESTORE_FAILED, 3, 2);
    assert(!upd_restart_go() && launches == 1);
}
