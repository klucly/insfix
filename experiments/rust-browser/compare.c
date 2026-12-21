/* Same-process comparison of both 32-bit objects, including ABI adapters. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <strings.h>
#include <string.h>
#include <time.h>

typedef int match_fn(const char *, const char *, const char *);
typedef int humans_fn(unsigned, unsigned);
typedef int flag_fn(int, unsigned);
extern match_fn browser_matches, c_browser_matches;
extern humans_fn browser_humans, c_browser_humans;
extern flag_fn browser_flag_rejects, c_browser_flag_rejects;

__attribute__((force_align_arg_pointer))
int browser_compare(const char *a, const char *b) { return strcasecmp(a, b); }

static const char *const tags[] = {
    "nwi/all_default_coop", "nwi/all_pvp", "nwi/conquer", "nwi/coop",
    "nwi/coop_hardcore", "nwi/coop_elite", "nwi/pvp_sustained", "nwi/pvp_tactical",
    "nwi/comp", "custom", "NWI/ALL_PVP", "NWI/ALL_DEFAULT_COOP", "CUSTOM",
    "nwi/coop_extra", "nwi/COOP", "nwi/comp ", "nwi/", "other", ""
};
static const char *const modes[] = {
    NULL, "", "checkpoint", "hunt", "survival", "outpost", "conquer",
    "PUSH", "HUNT", "Checkpoint", "hunts", "skirmish", "other"
};
#define LENGTH(a) (sizeof(a) / sizeof((a)[0]))

static void check(void) {
    unsigned n = 0;
    for (unsigned i = 0; i < LENGTH(tags); ++i)
        for (unsigned j = 0; j < LENGTH(tags); ++j)
            for (unsigned k = 0; k < LENGTH(modes); ++k) {
                int c = c_browser_matches(tags[i], tags[j], modes[k]);
                int rust = browser_matches(tags[i], tags[j], modes[k]);
                if (rust != c) {
                    fprintf(stderr, "match mismatch at %u/%u/%u\n", i, j, k);
                    exit(1);
                }
                ++n;
            }
    printf("%u playlist cases matched\n", n);

    const unsigned edges[] = {0, 1, 2, 48, 255, 0x7fffffff, 0x80000000, 0xffffffff};
    unsigned seed = 42;
    for (unsigned i = 0; i < 100064; ++i) {
        unsigned a = i < 64 ? edges[i / 8] : (seed = seed * 1664525u + 1013904223u);
        unsigned b = i < 64 ? edges[i % 8] : (seed = seed * 1664525u + 1013904223u);
        if (browser_humans(a, b) != c_browser_humans(a, b) ||
            browser_flag_rejects((int)a, b) != c_browser_flag_rejects((int)a, b)) {
            fprintf(stderr, "numeric mismatch at %u/%u\n", a, b);
            exit(1);
        }
    }
    puts("100064 numeric pairs matched for each helper");
}

static uint64_t now(void) {
    struct timespec ts;
    if (clock_gettime(CLOCK_MONOTONIC, &ts)) exit(1);
    return (uint64_t)ts.tv_sec * 1000000000 + ts.tv_nsec;
}

static volatile unsigned sink;

static double measure(match_fn *match, humans_fn *humans, flag_fn *flag, int numeric) {
    unsigned sum = 0;
    const unsigned batches = numeric ? 20000 : 2000;
    uint64_t start = now();
    for (unsigned i = 0; i < batches; ++i) {
        for (unsigned j = 0; j < 512; ++j) {
            if (numeric) {
                sum += humans(j & 63, i & 7);
                sum += flag((int)(j % 3) - 1, i & 1);
            } else {
                /* Equal mix of union pages and direct playlist selection. */
                sum += match(tags[(i + j) % 4], tags[2 + j % 8], modes[(i + j) % LENGTH(modes)]);
            }
        }
    }
    uint64_t elapsed = now() - start;
    sink = sum;
    return (double)elapsed / (batches * 512);
}

extern void table_check(void);

int main(int argc, char **argv) {
    check();
    table_check();
    if (argc == 2 && !strcmp(argv[1], "--check")) return 0;
    for (int kind = 0; kind < 2; ++kind) {
        for (int round = 0; round < 22; ++round) {
            double times[2];
            unsigned sums[2];
            for (int which = 0; which < 2; ++which) {
                int rust = which ^ (round & 1);
                times[rust] = rust ? measure(browser_matches, browser_humans, browser_flag_rejects, kind)
                                   : measure(c_browser_matches, c_browser_humans, c_browser_flag_rejects, kind);
                sums[rust] = sink;
            }
            if (sums[0] != sums[1]) return 1;
            if (round >= 2)
                printf("%s %.4f %.4f\n", kind ? "numeric" : "match", times[0], times[1]);
        }
    }
}
