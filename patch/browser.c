/* Synchronous policy over normalized strings. The x86 adapter supplies the
 * game's case comparison, so exact matches keep the native locale rules. */
extern int browser_compare(const char *, const char *);

static int equal(const char *a, const char *b) {
    return browser_compare(a, b) == 0;
}

static int coop_mode(const char *mode) {
    return mode && *mode &&
        (equal("checkpoint", mode) || equal("hunt", mode) ||
         equal("survival", mode) || equal("outpost", mode) || equal("conquer", mode));
}

/* Both callers handle absent playlists first. A missing tag has opposite
 * meanings for page visibility and eviction after a completed request. */
int browser_matches(const char *page, const char *playlist, const char *mode) {
    if (equal("nwi/all_default_coop", page))
        return equal("nwi/conquer", playlist) || equal("nwi/coop", playlist) ||
               equal("nwi/coop_hardcore", playlist) || equal("nwi/coop_elite", playlist);
    if (equal("nwi/all_pvp", page))
        return equal("nwi/pvp_sustained", playlist) || equal("nwi/pvp_tactical", playlist) ||
               equal("nwi/comp", playlist) || (equal("custom", playlist) && !coop_mode(mode));
    return equal(page, playlist);
}

/* Match the 32-bit subtraction and sign test even for invalid counts. */
int browser_humans(unsigned players, unsigned bots) {
    unsigned humans = players - bots;
    return humans > 0x7fffffffu ? 0 : (int)humans;
}

/* Official and mod filters share the same tri-state convention. */
int browser_flag_rejects(int filter, unsigned value) {
    return filter >= 0 && value != (unsigned)(filter != 0);
}
