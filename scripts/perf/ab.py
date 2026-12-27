#!/usr/bin/env python3
"""Interleaved timing of several API binaries on the same perf data
(scripts/perf.sh ab NAME=BIN …): every request goes to each binary in turn,
so cache and machine load are shared fairly. Search inside categories (small,
mid, largest; with and without characteristic filters) and the facets with
several chosen filters. Also checks that all binaries give the same JSON."""
import json
import os
import signal
import statistics
import subprocess
import sys
import time
import urllib.parse
import urllib.request

DB, WORK, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
BINS = [a.split("=", 1) for a in sys.argv[4:]]


def psql(sql):
    return subprocess.run(["psql", "-XAtq", DB, "-c", sql], check=True, capture_output=True, text=True).stdout.strip()


assert psql("SELECT current_database()") == "qurylys_perf"
CARDS = int(psql("SELECT count(*) FROM products"))
procs, bases = [], {}
for i, (name, binary) in enumerate(BINS):
    port = 8520 + i
    env = dict(os.environ, APP_ENV="development", DATABASE_URL=DB, HTTP_ADDR=f"127.0.0.1:{port}",
               CORS_ALLOWED_ORIGINS="http://localhost:3516", PUBLIC_SITE_URL="http://localhost:3516")
    procs.append(subprocess.Popen([binary], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True))
    bases[name] = f"http://127.0.0.1:{port}/api/v1"
for b in bases.values():
    for _ in range(100):
        try:
            urllib.request.urlopen(b + "/health", timeout=2)
            break
        except Exception:
            time.sleep(0.2)


def get(base, path, params):
    t = time.perf_counter()
    with urllib.request.urlopen(base + path + "?" + urllib.parse.urlencode(params, safe=","), timeout=300) as r:
        body = r.read()
    return (time.perf_counter() - t) * 1000, body


res = json.load(open(os.path.join(WORK, f"{CARDS}-after", "results.json")))
pk = res["picked"]
F = pk["filters"]
cases = []
for slug, label in ((pk["small"]["slug"], "small"), (pk["mid"]["slug"], "mid"), (pk["big"]["slug"], "largest")):
    for w in ("морозостойкий", "классик", "ПЕРФ"):
        cases.append((f"search '{w}' in {label}", "/products", {"category": slug, "q": w, "page_size": "24"}))
for w in ("морозостойкий", "классик"):
    cases.append((f"search '{w}' in largest + combo3", "/products", {"category": pk["big"]["slug"], "q": w, "page_size": "24"} | F["combo3"]))
    cases.append((f"facets: '{w}' in largest + combo3", f"/categories/{pk['big']['slug']}/facets", {"q": w} | F["combo3"]))
for k in ("opt2", "combo3", "combo4"):
    cases.append((f"facets: largest + {k}", f"/categories/{pk['big']['slug']}/facets", F[k]))
    cases.append((f"list: largest + {k}", "/products", {"category": pk["big"]["slug"], "page_size": "24"} | F[k]))
for w in ("морозостойкий", "классик", "ПЕРФ", "zzqxw"):
    cases.append((f"search '{w}' whole catalogue", "/products", {"q": w, "page_size": "24"}))

reps = 15 if CARDS < 200000 else 5
out, diff = [], []
try:
    for name, path, params in cases:
        times = {n: [] for n in bases}
        bodies = {}
        for n, b in bases.items():  # warm
            _, bodies[n] = get(b, path, params)
        if len(set(bodies.values())) != 1:
            diff.append(name)
        for _ in range(reps):
            for n, b in bases.items():
                ms, _ = get(b, path, params)
                times[n].append(ms)
        row = {"case": name} | {n: round(statistics.median(t), 1) for n, t in times.items()}
        row |= {n + "_max": round(max(t), 1) for n, t in times.items()}
        out.append(row)
        print("  %-45s " % name[:45] + "  ".join(f"{n} {row[n]:>9}" for n in bases), flush=True)
finally:
    for p in procs:
        os.killpg(p.pid, signal.SIGTERM)
print(f"same answers: {len(cases) - len(diff)}/{len(cases)}" + (f"; different: {diff}" if diff else ""))
json.dump({"cards": CARDS, "rows": out, "different": diff}, open(OUT, "w"), ensure_ascii=False, indent=1)
