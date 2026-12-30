#ifndef UPD_H
#define UPD_H

/* Host callbacks. The game fills these with Win32 calls. The self-test
   fills them with ordinary files. Return 0 on success unless noted. */

struct upd_host {
    /* Fresh zero-filled storage, released by the matching callback. */
    void *(*alloc)(void *ctx, unsigned n);
    void (*release)(void *ctx, void *p);
    /* Copy the whole body. Fail if it does not fit in cap. *out is the size.
       Return 404 for a missing endpoint and -1 for other failures. */
    int (*fetch)(void *ctx, const char *url, unsigned char *dst, unsigned cap, unsigned *out);
    int (*write_file)(void *ctx, const unsigned short *path, const void *data, unsigned n);
    /* Replace `to` when it already exists. `from` is the existing file. */
    int (*move_file)(void *ctx, const unsigned short *from, const unsigned short *to);
    int (*delete_file)(void *ctx, const unsigned short *path);
    /* Start InsFix.exe beside the game and wait there for this process. */
    /* With n == 0, return 1 only for a missing/invalid executable. A retry
       can supply the verified image of the installed helper for repair. */
    int (*launch)(void *ctx, const unsigned char *image, unsigned n);
    /* Optional. Write a dev server base URL (http://host:port, no path).
       0 on success. NULL skips the search. */
    int (*discover)(void *ctx, char *url, unsigned cap);
    void *ctx;
    /* Game directory, no trailing slash: the parent of bin\. */
    const unsigned short *game;
    /* Optional. Copy a whole existing file. Fail if it does not fit.
       NULL skips the spam-list cache. *out is the size. */
    int (*read_file)(void *ctx, const unsigned short *path, unsigned char *dst,
                     unsigned cap, unsigned *out);
    /* Read the exact track setting or the installed receipt outside the game assets. */
    int (*read_state)(void *ctx, int receipt, unsigned char *dst, unsigned cap, unsigned *out);
    /* Two aligned words. Current revision and the revision at Update click. */
    const unsigned *track_revision;
};

/* The WinHTTP and discovery adapters consume the outputs only on success.
   host and path must hold 128 and 200 UTF-16 units respectively. */
int upd_split_url(const char *url, unsigned short host[128], unsigned short path[200],
                  unsigned *port, int *secure);
int upd_beacon(const char *packet, unsigned n, char *url, unsigned cap);

/* Two banks so a refresh can publish a finished list while the menu
   thread is still reading the other one. `on` is 1 while the player
   wants spam servers hidden. The dword layout matches the asm block
   spam_state: cur, n[2], ip[2][256], on. 2064 bytes. */
enum { SPAM_MAX = 256 };

struct spam_state {
    unsigned cur;
    unsigned n[2];
    unsigned ip[2][SPAM_MAX];
    unsigned on;
};

/* Parse a RogueIPs-style body into sorted unique IPv4 dwords.
   The dword is (a<<24)|(b<<16)|(c<<8)|d, the same order the menu prints.
   0 is a count, including a comment-only body. -1 is not a list.
   An empty result does not match every address. */
int spam_parse(unsigned *dst, unsigned cap, const unsigned char *text, unsigned n);
int spam_publish(struct spam_state *st, const unsigned char *text, unsigned n);
int spam_hit(unsigned ip, const struct spam_state *st);
/* boot = 1 reads cfg/insfix_spam.cfg. A leading '0' turns the filter
   off and skips the fetch. A missing file, an empty file, or any other
   byte leaves it on. boot = 0 refreshes the list and leaves `on` alone. */
void spam_boot(const struct upd_host *host, struct spam_state *st, int boot);
/* Write the embedded InsFix menu resources when the disk copies differ.
   A custom folder is mounted only at boot, so a write while the status
   file says this build is current asks for another restart. */
void res_boot(const struct upd_host *host);

/* An empty URL means no queued work. A verified LAN manifest selects LAN
   news. Otherwise the news worker uses the independent GitHub feed. */
struct news_source {
    char url[220], sig[220];
};
void news_run(const struct upd_host *host, const struct news_source *source);

/* full = 0 compares the signed offer. A click (full = 1) also
   downloads a newer release and starts InsFix.exe. Return 1 for a
   queued update, 0 for no handoff, -1 on failure. */
int upd_run(const struct upd_host *host, int full, struct news_source *pending);

/* Wide module path, character count not including the terminator.
   Writes the insurgency directory. 0 on success. */
int upd_parent_game(unsigned short *dst, unsigned cap, const unsigned short *mod, unsigned n);

#endif
