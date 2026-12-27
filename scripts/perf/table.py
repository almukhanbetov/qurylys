#!/usr/bin/env python3
"""Markdown tables «before → after» from the bench results of `perf.sh compare`
(WORK/perf/CARDS-before and CARDS-after, or CARDS-AFTER given): p50/p95/p99 of every scenario, list
and facets, and the 8-client throughput (scripts/perf.sh table)."""
import glob
import json
import os
import sys

WORK = sys.argv[1]
AFTER = sys.argv[2] if len(sys.argv) > 2 else "after"  # e.g. final: CARDS-final


def load(path):
    return json.load(open(path)) if os.path.exists(path) else None


def fmt(v):
    return "—" if v is None else (f"{v:.0f}" if v >= 100 else f"{v:.1f}")


sizes = sorted(int(os.path.basename(p).split("-")[0]) for p in glob.glob(os.path.join(WORK, "*-" + AFTER)) if os.path.basename(p).split("-")[0].isdigit())
print("### 8 clients, 20 s\n")
print("| cards | rps before | rps after | p50 | p95 | p99 (ms, before → after) |")
print("|---:|---:|---:|---|---|---|")
for n in sizes:
    b, a = load(f"{WORK}/{n}-before/results.json"), load(f"{WORK}/{n}-{AFTER}/results.json")
    if not (a and b):
        continue
    cb, ca = b["concurrent"], a["concurrent"]
    print(f"| {n} | {cb['rps']} | {ca['rps']} | " + " | ".join(f"{fmt(cb[k])} → {fmt(ca[k])}" for k in ("p50", "p95", "p99")) + " |")
for n in sizes:
    b, a = load(f"{WORK}/{n}-before/results.json"), load(f"{WORK}/{n}-{AFTER}/results.json")
    if not (a and b):
        continue
    print(f"\n### {n} cards (ms, before → after)\n")
    print("| scenario | list p50 | list p95 | list p99 | facets p50 | facets p95 | facets p99 |")
    print("|---|---|---|---|---|---|---|")
    bs = {s["name"]: s for s in b["scenarios"]}
    for s in a["scenarios"]:
        o = bs.get(s["name"], {})
        cells = [f"{fmt(o.get(f'{w}_{k}'))} → {fmt(s.get(f'{w}_{k}'))}" if s.get(f"{w}_{k}") is not None else ""
                 for w in ("list", "facets") for k in ("p50", "p95", "p99")]
        print(f"| {s['name']} | " + " | ".join(cells) + " |")
