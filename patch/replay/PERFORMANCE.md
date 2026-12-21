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
