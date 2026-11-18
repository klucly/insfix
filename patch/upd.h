#ifndef UPD_H
#define UPD_H

/* Host callbacks. The game fills these with Win32 calls. The self-test
   fills them with ordinary files. Return 0 on success unless noted. */

struct upd_host {
    void *(*alloc)(void *ctx, unsigned n);
    void (*release)(void *ctx, void *p);
    /* Copy the whole body. Fail if it does not fit in cap. *out is the size. */
    int (*fetch)(void *ctx, const char *url, unsigned char *dst, unsigned cap, unsigned *out);
    int (*write_file)(void *ctx, const unsigned short *path, const void *data, unsigned n);
    /* Replace `to` when it already exists. `from` is the existing file. */
    int (*move_file)(void *ctx, const unsigned short *from, const unsigned short *to);
    int (*delete_file)(void *ctx, const unsigned short *path);
    /* 1 when the path exists. */
    int (*exists)(void *ctx, const unsigned short *path);
    /* Optional. When insfix.dev exists, write a dev server base URL
       (http://host:port, no path). 0 on success. NULL skips the search. */
    int (*discover)(void *ctx, char *url, unsigned cap);
    void *ctx;
    /* Game directory, no trailing slash: the parent of bin\. */
    const unsigned short *game;
};

/* full = 0 finishes a staged client.dll, then compares the signed
   manifest. A newer build stays idle so the click can install it.
   full = 1 writes "busy" first, compares, and downloads when the
   manifest is newer. The click runs that on another thread.
   0  same version, idle, or boot with nothing staged
   1  new client.dll is in place; restart the game
   2  client.dll.new is staged; the mapped dll could not be renamed
  -1  rejected */
int upd_run(const struct upd_host *host, int full);

/* Wide module path, character count not including the terminator.
   Writes the insurgency directory. 0 on success. */
int upd_parent_game(unsigned short *dst, unsigned cap, const unsigned short *mod, unsigned n);

#endif
