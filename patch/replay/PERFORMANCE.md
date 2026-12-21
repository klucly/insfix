# Browser performance baseline

The baseline uses c7b66d7 and the 32-bit client with digest starting cacaa766f312230c. Five fresh game processes used the same disposable installation and warmed Proton 9.0-4 prefix under the Steam Linux Runtime sniper. The game ran windowed at 1280×720 with four threads, no intro or sound and a 120 FPS limit. Steam was already running.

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

The client from e8d83f8 (digest starting 0c9f802d80a030d8) ran in the same disposable copy and prefix with the settings above. Two concurrent isolated builds produced identical output trees, including the tested client. The client code section used 54,860 bytes.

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

| Measurement | Before (81aa32f) | After |
|---|---:|---:|
| Waiting mutations | 7 | 0 |
| App mutations in 100 unchanged cycles | 300 | 0 |
| Elapsed ms for 100 cycles, five fresh pages | 8, 8, 10, 8, 8 | 5, 6, 6, 6, 5 |

The median fell from 8 to 6 ms in Firefox 159. Timings are indicative because the samples are short. Only mutation counts are asserted. These samples exclude file reads, timer waits, game rendering and network activity. The game still polls four scripts at 500 ms intervals.

## Proton check of the three-section client

The new client from c93e83e (SHA-256 prefix `30fea813a616`) ran against the previous installed build (`ecdbab6ab99e`) in a disposable game copy. Both used the same Home page and Proton 9 prefix. WinHTTP was disabled for both builds to keep the updater offline. The comparison uses the menu settings and sampling method above.

The first warmup started with all three InsFix menu resources removed from the copy. The new client restored `basemodpanel.res`, `options.res` and `gamesettings.res` byte for byte. A control warmup followed. Both warmups are excluded below. Each pair reversed the starting build from the preceding pair.

| Build and pair | Menu ready (s) | Intervals | Median (ms) | p95 (ms) |
|---|---:|---:|---:|---:|
| Control 1 | 4.699 | 556 | 8.358 | 10.974 |
| New 1 | 4.315 | 596 | 8.287 | 11.166 |
| New 2 | 4.079 | 592 | 8.262 | 11.057 |
| Control 2 | 4.397 | 590 | 8.247 | 11.053 |
| Control 3 | 4.633 | 584 | 8.296 | 11.212 |
| New 3 | 4.251 | 594 | 8.383 | 10.924 |
| New 4 | 4.331 | 589 | 8.323 | 11.603 |
| Control 4 | 4.275 | 593 | 8.298 | 10.788 |
| Control 5 | 4.161 | 590 | 8.357 | 11.269 |
| New 5 | 4.335 | 583 | 8.242 | 10.741 |
| Control median | 4.397 | 590 | 8.298 | 11.053 |
| New median | 4.315 | 592 | 8.287 | 11.057 |

All 12 processes mapped the intended file in the disposable copy and exited cleanly. At the relocated base of `0x75200000`, the new section starts showed read/execute for `.sbc`, read-only for `.sbr` and read/write for `.sbd`. The game window had focus at both ends of every sample.

The median p95 rose by 0.004 ms (0.04%) against the paired control and by 3.96% against the original baseline. Pair 4 rose by 7.6%, then pair 5 fell by 4.7%. The increase above 5% did not repeat. The 82 ms median startup difference is smaller than the 150 ms polling interval. These results cover menu startup and idle rendering only. Multiplayer, voice and online updates remain outside this check.
