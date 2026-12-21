/* Exercise the production hooks with a simulated scoreboard block list. */
#include "browser.h"

struct sound;
typedef const char * (METHOD *name_fn)(struct sound *, char *, int);
struct sound { name_fn *vtable; const char *path; };
struct params { int pad, player, unused; struct sound *sound; };

extern void hook_chat(void *, int, int, const char *, ...);
extern void hook_sound(struct params *);
extern void (*snd_cont)(void);
extern void replay_sound_tail(void);
int printed, played, replay_voice_ready;
static int blocked, available;

void *fake_VOICE_OBJ(void) { return available ? &blocked : NULL; }

int METHOD fake_PLAYER_BLOCKED(void *self, int player) {
    assert(self == &blocked && player > 0 && replay_voice_ready);
    return player == blocked;
}

static const char *METHOD name(struct sound *s, char *buf, int size) {
    assert(size == 260);
    snprintf(buf, size, "%s", s->path);
    return NULL;
}

static void check(int player, const char *path, int chat, int audio) {
    name_fn get_name = name;
    struct sound sound = { &get_name, path };
    struct params params = { 0, player, 0, &sound };
    printed = played = 0;
    hook_chat(NULL, player, 0, "%s", "test");
    hook_sound(&params);
    assert(printed == chat && played == audio);
}

void mute_tests(void) {
    const char *radio = "sound/player/voice/radio.wav";
    snd_cont = replay_sound_tail;
    available = replay_voice_ready = 1;
    check(7, radio, 1, 1);
    blocked = 7;
    check(7, radio, 0, 0);
    check(7, "player\\voice\\response.wav", 0, 0);
    check(7, "player/footsteps/run.wav", 0, 1);
    check(7, "Player/Voice/radio.wav", 0, 1);
    char long_path[261];
    memset(long_path, 'x', sizeof(long_path));
    strcpy(long_path + 248, "player/voice");
    check(7, long_path, 0, 1);
    check(7, long_path + 1, 0, 0);
    check(7, "weapons/fire.wav", 0, 1);
    check(8, radio, 1, 1);
    check(0, radio, 1, 1);
    replay_voice_ready = 0;
    check(7, radio, 1, 1);
    replay_voice_ready = 1;
    available = 0;
    check(7, radio, 1, 1);
    available = 1;
    blocked = 0;
    check(7, radio, 1, 1);
}
