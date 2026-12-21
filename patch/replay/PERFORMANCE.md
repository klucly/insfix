# Browser performance baseline

The baseline uses c0e03a2 and the 32-bit client with digest starting cacaa766f312230c. Five fresh game processes used the same disposable installation and warmed Proton 9.0-4 prefix under the Steam Linux Runtime sniper. The game ran windowed at 1280×720 with four threads, no intro or sound and a 120 FPS limit. Steam was already running.

| Run | Menu ready (s) | Intervals | Median (ms) | p95 (ms) |
|---|---:|---:|---:|---:|
| 1 | 4.859 | 593 | 8.341 | 10.550 |
| 2 | 4.475 | 594 | 8.287 | 10.636 |
| 3 | 4.341 | 593 | 8.348 | 10.726 |
| 4 | 3.940 | 593 | 8.309 | 10.503 |
| 5 | 4.082 | 569 | 8.394 | 10.683 |
| Median of runs | 4.341 | 593 | 8.341 | 10.636 |

Time from Proton invocation until the new menu_servers.js and visible logo and navigation text appeared. The readiness check polled every 150 ms. In the 1280×720 game window it required over 4,400 bright pixels on the left (x < 270) and 1,700 on the right (x > 700) in rows 40–84, with RGB channels above 180, 180 and 160 respectively. This approximates menu readiness. It does not measure first input response or a cold OS file cache.

After focusing the menu and waiting two seconds, sample full-window XDamage notifications for five seconds. These measure Xwayland update intervals, which include compositor and observer scheduling. They are a proxy for frame time. Keep focus and display settings fixed. Investigate a repeatable p95 increase above 5% across five runs.

```sh
gcc patch/replay/window_samples.c -lX11 -lXdamage -o /tmp/insfix-samples
timeout 5 /tmp/insfix-samples "$GAME_WINDOW_ID" > /tmp/menu.frames
python3 patch/replay/benchmark.py /tmp/menu.frames
```

The timeout ends sampling. The summarizer skips the initial damage notification. Run the browser tests before comparing the checked-in trace. With fixed simulated time the three refresh passes took 201, 3,899 and 3,900 ms. The complete scenario issued two master requests, one rules request, five pings and four cancellations. These durations reflect fixture scheduling and timeouts, independent of public servers or CPU speed.

## Phase 2 comparison

The client from bc7d0c0 (digest starting 0c9f802d80a030d8) ran in the same disposable copy and prefix with the settings above. Two concurrent isolated builds produced identical output trees, including the tested client. The client code section used 54,860 bytes.

| Run | Menu ready (s) | Intervals | Median (ms) | p95 (ms) |
|---|---:|---:|---:|---:|
| 1 | 3.817 | 594 | 8.325 | 10.271 |
| 2 | 3.781 | 594 | 8.291 | 10.632 |
| 3 | 3.805 | 594 | 8.273 | 10.648 |
| 4 | 3.820 | 587 | 8.346 | 10.725 |
| 5 (repeat) | 3.953 | 593 | 8.286 | 10.789 |
| Median of focused runs | 3.817 | 594 | 8.291 | 10.648 |

The first attempt at run 5 lost focus (3.806 s startup, 255 intervals, 9.706 ms median, 53.075 ms p95). It was excluded and repeated to match the focused baseline.

The median p95 increased by 0.012 ms (0.11%), below the 5% review threshold. Menu readiness came 0.524 s earlier. The baseline ran first, so cache warming and run order could explain that difference. The fixed refresh trace, timings and request counts were unchanged. These runs covered the menu only. Multiplayer, profile, voice and updater interactions still need separate live checks.

## Phase 3 Home polling

[Home replay](home.js) runs the inline page script in headless Firefox. Each cycle delivers all four script callbacks. The stable sample has one selected server, one announcement and an idle update button. A MutationObserver counts mutations below the app, excluding the polling script elements. The waiting sample covers one cycle before a live server list arrives.

| Measurement | Before (255c9fe) | After |
|---|---:|---:|
| Waiting mutations | 7 | 0 |
| App mutations in 100 unchanged cycles | 300 | 0 |
| Elapsed ms for 100 cycles, five fresh pages | 8, 8, 10, 8, 8 | 5, 6, 6, 6, 5 |

The median fell from 8 to 6 ms in Firefox 159. Timings are indicative because the samples are short. Only mutation counts are asserted. These samples exclude file reads, timer waits, game rendering and network activity. The game still polls four scripts at 500 ms intervals.
