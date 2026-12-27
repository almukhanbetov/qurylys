#!/usr/bin/env python3
"""Helpers of scripts/prod-rehearsal.sh (Catalog 2.0, stage 10). Standard library only.

Every command prints counts, codes, timings, table names and request paths
(ids and slugs of public pages) only — never row contents or answer bodies.

  cmp A B [--allow REGEX]       fingerprints (table | count | md5): which tables differ
  compat OLD NEW PATHS           the same GET on the old and the new API: codes, old ⊆ new
  status BASE PATHS [AGENT]      codes of GETs on one API
  perf BASE PATHS N              timings of GETs, N runs each: median and max, ms
  connects LOG...                strace -e connect logs: destinations, non-local ones
  scan BASE PATHS SECRETS        pages contain none of the lines of SECRETS (BIN, e-mail, phone)
  templates BASE PATHS [AGENT]   category templates: how many are none (null) and of which version
"""
import json, os, re, statistics, sys, time, urllib.error, urllib.request

def read_fp(path):
    out = {}
    for line in open(path):
        parts = [p.strip() for p in line.rstrip("\n").split("|")]
        if len(parts) >= 3:
            out[parts[0]] = (parts[1], parts[2])
    return out

def cmd_cmp(a, b, *rest):
    allow = re.compile(rest[1]) if len(rest) == 2 and rest[0] == "--allow" else None
    fa, fb = read_fp(a), read_fp(b)
    common = sorted(set(fa) & set(fb))
    differ = [t for t in common if fa[t] != fb[t]]
    bad = [t for t in differ if not (allow and allow.fullmatch(t))]
    print(f"tables in both: {len(common)}, same: {len(common) - len(differ)}, differ: {len(differ)}")
    for t in differ:
        print(f"  {'allowed' if t not in bad else 'CHANGED'}: {t} rows {fa[t][0]} -> {fb[t][0]}")
    for t in sorted(set(fa) - set(fb)):
        print(f"  only before: {t} ({fa[t][0]} rows)")
        bad.append(t)
    for t in sorted(set(fb) - set(fa)):
        print(f"  only after: {t} ({fb[t][0]} rows)")
    return 1 if bad else 0

def get(base, path, agent=None):
    headers = {"User-Agent": agent or "qurylys-rehearsal"}
    # A session of a temporary test user of the copy and the app features, from the environment (never printed).
    if os.environ.get("REHEARSAL_COOKIE"):
        headers["Cookie"] = os.environ["REHEARSAL_COOKIE"]
    if os.environ.get("REHEARSAL_FEATURES"):
        headers["X-Qurylys-Features"] = os.environ["REHEARSAL_FEATURES"]
    req = urllib.request.Request(base + path, headers=headers)
    t = time.perf_counter()
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.status, r.read(), (time.perf_counter() - t) * 1000
    except urllib.error.HTTPError as e:
        return e.code, e.read(), (time.perf_counter() - t) * 1000

def subset(old, new):
    """Every value of the old answer is in the new one (new fields are allowed)."""
    if isinstance(old, dict):
        return isinstance(new, dict) and all(k in new and subset(v, new[k]) for k, v in old.items())
    if isinstance(old, list):
        return isinstance(new, list) and len(old) == len(new) and all(subset(a, b) for a, b in zip(old, new))
    return old == new

def paths(file):
    return [l.strip() for l in open(file) if l.strip()]

def group(p):
    p = re.sub(r"/suppliers/[^/?]+", "/suppliers/:slug", p.split("?")[0])
    return re.sub(r"/\d+", "/:id", p)

def cmd_compat(old, new, file):
    rows = {}
    for p in paths(file):
        so, bo, _ = get(old, p)
        sn, bn, _ = get(new, p)
        g = rows.setdefault(group(p), {"n": 0, "same_code": 0, "same_body": 0, "old5xx": 0, "new5xx": 0, "diff": []})
        g["n"] += 1
        g["old5xx"] += so >= 500
        g["new5xx"] += sn >= 500
        if so == sn:
            g["same_code"] += 1
            try:
                ok = subset(json.loads(bo), json.loads(bn)) if so == 200 else True
            except ValueError:
                ok = bo == bn
            if ok:
                g["same_body"] += 1
            elif len(g["diff"]) < 5:
                g["diff"].append(p)
        elif len(g["diff"]) < 5:
            g["diff"].append(f"{p} ({so} -> {sn})")
    bad = 0
    for k, g in sorted(rows.items()):
        print(f"  {k}: {g['n']} requests, same code {g['same_code']}, old answer kept in new {g['same_body']}, 5xx old {g['old5xx']} / new {g['new5xx']}"
              + (f"; differ: {', '.join(g['diff'])}" if g["diff"] else ""))
        bad += g["old5xx"] + g["new5xx"] + (g["n"] - g["same_body"])
    return 1 if bad else 0

def cmd_status(base, file, agent=None):
    codes = {}
    for p in paths(file):
        s, _, _ = get(base, p, agent)
        codes.setdefault(group(p), {}).setdefault(s, 0)
        codes[group(p)][s] += 1
    five = 0
    for k, c in sorted(codes.items()):
        print(f"  {k}: " + ", ".join(f"{s}×{n}" for s, n in sorted(c.items())))
        five += sum(n for s, n in c.items() if s >= 500)
    return 1 if five else 0

def cmd_perf(base, file, n):
    slow = 0
    for p in paths(file):
        times, codes = [], set()
        for _ in range(int(n)):
            s, _, ms = get(base, p)
            times.append(ms)
            codes.add(s)
        mx = max(times)
        slow += mx > 1000
        print(f"  {p}: codes {sorted(codes)}, median {statistics.median(times):.0f} ms, max {mx:.0f} ms")
    return 1 if slow else 0

def cmd_connects(*logs):
    dest = {}
    for log in logs:
        for line in open(log, errors="replace"):
            m = re.search(r"connect\(\d+, \{sa_family=(AF_INET6?|AF_UNIX)(.*?)\}", line)
            if not m:
                continue
            fam, rest = m.groups()
            if fam == "AF_UNIX":
                key = "unix socket"
            else:
                port = re.search(r"sin6?_port=htons\((\d+)\)", rest)
                addr = re.search(r'inet_(?:addr|pton)\((?:AF_INET6?, )?"([^"]+)"', rest)
                key = f"{addr.group(1) if addr else '?'}:{port.group(1) if port else '?'}"
            dest[key] = dest.get(key, 0) + 1
    local = lambda k: k == "unix socket" or k.startswith("127.") or k.startswith("::1:") or k.startswith("::ffff:127.")
    for k, n in sorted(dest.items()):
        print(f"  {'local' if local(k) else 'OUTSIDE'} {k}: {n}")
    outside = sum(n for k, n in dest.items() if not local(k))
    print(f"connections outside this machine: {outside}")
    return 1 if outside else 0

def cmd_scan(base, file, secrets):
    found = [s.strip() for s in open(secrets) if len(s.strip()) >= 6]
    bad = checked = 0
    for p in paths(file):
        s, body, _ = get(base, p)
        if s >= 500:
            print(f"  {p}: {s}")
            bad += 1
            continue
        checked += 1
        text = body.decode("utf-8", "replace")
        if any(x in text for x in found):
            print(f"  {p}: a BIN, e-mail or phone of a real row is on the page")
            bad += 1
    print(f"pages checked: {checked}, with problems: {bad}")
    return 1 if bad else 0

def cmd_templates(base, file, agent=None):
    codes, versions, five = {}, {}, 0
    for p in paths(file):
        s, body, _ = get(base, p, agent)
        codes[s] = codes.get(s, 0) + 1
        five += s >= 500
        if s == 200:
            t = json.loads(body)
            t = t.get("data") if isinstance(t, dict) and "data" in t else t  # the {"data": …} envelope
            v = "none" if t is None else f"version {t.get('version')}"
            versions[v] = versions.get(v, 0) + 1
    print("  codes: " + ", ".join(f"{s}×{n}" for s, n in sorted(codes.items())))
    print("  templates: " + ", ".join(f"{v}×{n}" for v, n in sorted(versions.items())))
    return 1 if five else 0

if __name__ == "__main__":
    cmd, *args = sys.argv[1:]
    sys.exit(globals()["cmd_" + cmd](*args))
