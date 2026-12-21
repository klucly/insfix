"""Summarize refresh traces and optional full-window XDamage sample files."""
import argparse
import json
import math
import statistics
from pathlib import Path


def refresh_metrics(lines):
    now = start = 0
    durations = []
    active = False
    requests = dict(master=0, rules=0, ping=0, cancel=0)
    for line in lines:
        fields = line.split()
        if fields[0] == "frame":
            now = int(fields[1])
        requests["master"] += fields.count("request")
        for kind in ("rules", "ping", "cancel"):
            requests[kind] += line.count(kind + "(")
        if "gate=1" in fields and not active:
            start, active = now, True
        if "gate=0" in fields and active:
            durations.append(now - start)
            active = False
    if active or not durations:
        raise ValueError("incomplete refresh trace")
    return {"simulated_refresh_ms": durations, "requests": requests}


def intervals(path):
    # Ignore the initial notification covering pre-existing window contents.
    times = [int(row.split()[0]) for row in path.read_text().splitlines()
             if row.endswith("1280 720")][1:]
    samples = sorted((b - a) / 1000 for a, b in zip(times, times[1:]))
    if len(samples) < 2 or samples[0] < 0:
        raise ValueError(f"invalid window timestamps in {path}")
    return dict(samples=len(samples), median_ms=statistics.median(samples),
                p95_ms=samples[math.ceil(len(samples) * .95) - 1])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--trace", type=Path, default=Path(__file__).with_name("refresh.txt"))
    parser.add_argument("frames", type=Path, nargs="*")
    args = parser.parse_args()
    print(json.dumps(refresh_metrics(args.trace.read_text().splitlines())))
    for path in args.frames:
        print(path.name, json.dumps(intervals(path)))


if __name__ == "__main__":
    main()
