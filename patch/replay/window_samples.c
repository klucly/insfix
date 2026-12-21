/* Observe Xwayland window damage without reading any game memory or pixels.
   Run under timeout to limit sampling to a fixed interval. */
#include <X11/Xlib.h>
#include <X11/extensions/Xdamage.h>
#include <time.h>
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    Display *d = XOpenDisplay(NULL);
    int base, error;
    if (!d || !XDamageQueryExtension(d, &base, &error)) return 1;
    Window w = strtoul(argv[1], NULL, 0);
    XDamageCreate(d, w, XDamageReportRawRectangles);
    setbuf(stdout, NULL);
    for (;;) {
        XEvent ev;
        XNextEvent(d, &ev);
        if (ev.type != base + XDamageNotify) continue;
        XDamageNotifyEvent *event = (void *)&ev;
        struct timespec t;
        clock_gettime(CLOCK_MONOTONIC, &t);
        printf("%ld %lu %d %d\n", t.tv_sec * 1000000 + t.tv_nsec / 1000,
               event->timestamp, event->area.width, event->area.height);
    }
}
