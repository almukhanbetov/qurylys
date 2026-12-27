#!/usr/bin/env python3
"""Timing, facet counts and query plans of the catalogue on the perf database.

Called by scripts/perf.sh (bench | explain). Starts the API built by `perf.sh
load` on 127.0.0.1:8516 against qurylys_perf only, picks the scenarios from the
data itself (the largest category with a template, its own facets) and writes
WORK/perf/<name>/{report.md,results.json[,explain/*.txt]}.

  bench   — each scenario warm 10×: p50/p95 of the list and the facets
            requests; facet counts against the list totals and an independent
            SQL count; 8 parallel clients for 20 s.
  explain — the same scenarios once with auto_explain (ANALYZE, BUFFERS) for
            the API's own sessions; the database settings are reset afterwards.
"""
import json
import os
import random
import re
import signal
import statistics
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

MODE, DB, WORK, NAME = sys.argv[1], sys.argv[2], sys.argv[3], (sys.argv[4] if len(sys.argv) > 4 else "")
API = "http://127.0.0.1:8516/api/v1"
CONTAINER = "qurylys-perf-pg16"


def psql(sql):
    out = subprocess.run(["psql", "-XAtq", "-v", "ON_ERROR_STOP=1", DB, "-c", sql], check=True, capture_output=True, text=True).stdout
    return out.strip()


def q(s):
    return "'" + str(s).replace("'", "''") + "'"


assert psql("SELECT current_database()") == "qurylys_perf", "not the perf database"
CARDS = int(psql("SELECT count(*) FROM products"))
NAME = NAME or f"{CARDS}"
OUT = os.path.join(WORK, NAME)
os.makedirs(OUT, exist_ok=True)


def get(path, params=None, base=None):
    url = (base or API) + path + ("?" + urllib.parse.urlencode(params, safe=",") if params else "")
    t = time.perf_counter()
    try:
        with urllib.request.urlopen(url, timeout=120) as r:
            body = json.load(r)
            code = r.status
    except urllib.error.HTTPError as e:
        body, code = json.load(e), e.code
    ms = (time.perf_counter() - t) * 1000
    if code != 200:
        raise RuntimeError(f"{url}: {code} {body}")
    return body.get("data", body), ms, body


def start_api(binary=None, port=8516):
    """The API under test: PERF_API or the one built by `perf.sh load`."""
    binary = binary or os.environ.get("PERF_API") or os.path.join(WORK, "bin", "api")
    base = f"http://127.0.0.1:{port}/api/v1"
    env = dict(os.environ, APP_ENV="development", DATABASE_URL=DB, HTTP_ADDR=f"127.0.0.1:{port}",
               CORS_ALLOWED_ORIGINS="http://localhost:3516", PUBLIC_SITE_URL="http://localhost:3516")
    log = open(os.path.join(OUT, f"api-{MODE}-{port}.log"), "w")
    p = subprocess.Popen([binary], env=env, stdout=log, stderr=log, start_new_session=True)
    for _ in range(100):
        try:
            urllib.request.urlopen(base + "/health", timeout=2)
            return p
        except Exception:
            time.sleep(0.2)
    p.kill()
    sys.exit("API did not start; see " + log.name)


# ---- scenarios from the data ------------------------------------------------

def pick():
    cats = json.loads(psql("""
        SELECT json_agg(x ORDER BY n DESC) FROM (
          SELECT c.slug, c.name_ru, count(*) AS n FROM products p JOIN categories c ON c.id = p.category_id
          WHERE p.slug LIKE 'perf-%' GROUP BY c.slug, c.name_ru) x"""))
    # The largest category whose facets have a number with a unit, an enum
    # and a multi_enum; else one with a number and some list.
    good, fair = None, None
    for c in cats[:25]:
        facets, _, _ = get(f"/categories/{c['slug']}/facets")
        kinds = {f["type"] for f in facets["facets"]}
        units = [f for f in facets["facets"] if f["kind"] == "number" and f.get("quantity") and f.get("min") != f.get("max")]
        if units and {"enum", "multi_enum"} <= kinds:
            good = c | {"facets": facets["facets"]}
            break
        if units and kinds & {"enum", "multi_enum"} and not fair:
            fair = c | {"facets": facets["facets"]}
    big = good or fair
    assert big, "no category with a number and a list facet"
    mid = cats[min(9, len(cats) - 1)]
    small = cats[min(99, len(cats) - 1)]
    parent = psql(f"SELECT p.slug FROM categories c JOIN categories p ON p.id = c.parent_id WHERE c.slug = {q(big['slug'])}")
    fs = big["facets"]

    def first(pred):
        return next((f for f in fs if pred(f)), None)

    opt = first(lambda f: f["type"] == "enum" and sum(o["count"] > 0 for o in f["options"]) >= 3) or first(lambda f: f["kind"] == "options")
    multi = first(lambda f: f["type"] == "multi_enum" and f is not opt)
    num = first(lambda f: f["kind"] == "number" and f.get("quantity") and f.get("min") != f.get("max"))
    num2 = first(lambda f: f["kind"] == "number" and f is not num and f.get("min") != f.get("max"))
    boolean = first(lambda f: f["kind"] == "boolean")

    def top(f, k):
        return [o["code"] for o in sorted(f["options"], key=lambda o: -o["count"])[:k]]

    def rng(f):
        lo, hi = float(f["min"]), float(f["max"])
        return f"{lo + (hi - lo) * 0.1:g}", f"{lo + (hi - lo) * 0.6:g}"

    # The same range of num in another unit of its quantity (u.).
    other = json.loads(psql(f"""SELECT json_build_object('code', o.code, 'f', (u.to_base / o.to_base)::float8)
        FROM measure_units u JOIN measure_units o ON o.quantity = u.quantity AND o.code <> u.code
        WHERE u.code = {q(num['unit_code'])} ORDER BY abs(ln(u.to_base / o.to_base)) LIMIT 1""") or "null")
    lo, hi = rng(num)
    S = {}
    S["opt1"] = {f"f.{opt['code']}": top(opt, 1)[0]}
    S["opt2"] = {f"f.{opt['code']}": ",".join(top(opt, 2))}
    if multi:
        S["multi2"] = {f"f.{multi['code']}": ",".join(top(multi, 2))}
    S["range"] = {f"min.{num['code']}": lo, f"max.{num['code']}": hi}
    if other:
        S["range_unit"] = {f"min.{num['code']}": f"{float(lo) * other['f']:g}", f"max.{num['code']}": f"{float(hi) * other['f']:g}",
                           f"u.{num['code']}": other["code"]}
    combo = dict(S["opt2"]) | S["range"]
    if multi:
        combo |= S["multi2"]
    S["combo3"] = combo
    combo4 = dict(combo)
    if boolean:
        combo4[f"b.{boolean['code']}"] = "true"
    elif num2:
        combo4[f"min.{num2['code']}"] = rng(num2)[0]
    S["combo4"] = combo4
    searchable = psql("""SELECT o.name_ru FROM template_attributes ta JOIN attributes a ON a.id = ta.attribute_id
        JOIN attribute_options o ON o.attribute_id = a.id
        JOIN product_attribute_options po ON po.option_id = o.id
        WHERE ta.searchable AND a.value_type IN ('enum', 'multi_enum') GROUP BY o.name_ru ORDER BY count(*) DESC LIMIT 1""")
    return {"big": big, "mid": mid, "small": small, "parent": parent, "filters": S, "searchable": searchable,
            "fields": {"options": opt["code"], "multi": multi and multi["code"], "number": num["code"],
                       "unit": other and other["code"], "boolean": boolean and boolean["code"]}}


def scenarios(p):
    big, F = p["big"]["slug"], p["filters"]
    base = {"page_size": "24"}
    L = []

    def add(name, params, facets=None):
        L.append({"name": name, "params": base | params, "facets": facets})

    add("catalog: all cards, newest", {})
    add("catalog: all cards, price asc", {"sort": "price_asc"})
    add("parent category (subtree)", {"category": p["parent"]})
    add(f"small category ({p['small']['n']} cards)", {"category": p["small"]["slug"]}, p["small"]["slug"])
    add(f"mid category ({p['mid']['n']} cards)", {"category": p["mid"]["slug"]}, p["mid"]["slug"])
    add(f"largest category ({p['big']['n']} cards)", {"category": big}, big)
    for k, v in F.items():
        add(f"largest + {k}", {"category": big} | v, big)
    add("largest + combo4, price asc", {"category": big, "sort": "price_asc"} | F["combo4"], big)
    add("largest + combo3, page 20", {"category": big, "page": "20"} | F["combo3"], big)
    add("largest + in stock + price ≤", {"category": big, "in_stock": "true", "price_max": "200000"} | F["opt2"], big)
    add("search: name word, all", {"q": "морозостойкий"})
    add("search: 'ПЕРФ' (every card)", {"q": "ПЕРФ"})
    add("search: searchable text value", {"q": "классик"})
    if p["searchable"]:
        add(f"search: option name '{p['searchable']}'", {"q": p["searchable"]})
    add("search: no match", {"q": "zzqxw"})
    add("search: GTIN-like digits", {"q": "4870001234567"})
    add("search + largest + combo3", {"q": "морозостойкий", "category": big} | F["combo3"], big)
    return L


def run(sc):
    _, ms, body = get("/products", sc["params"])
    out = {"list_ms": ms, "total": body["data"]["total"]}
    if sc["facets"]:
        params = {k: v for k, v in sc["params"].items() if k not in ("category", "page", "page_size", "sort")}
        data, ms2, _ = get(f"/categories/{sc['facets']}/facets", params)
        out |= {"facets_ms": ms2, "facets_total": data["total"], "facets_n": len(data["facets"])}
    return out


def pct(xs, p):
    xs = sorted(xs)
    return xs[min(len(xs) - 1, int(round(p / 100 * (len(xs) - 1))))]


# ---- facet counts ------------------------------------------------------------

def sql_total(slug, params):
    """Cards of the query counted independently of the API's SQL: sets of
    product ids per filter, intersected."""
    sets = [f"""SELECT p.id FROM products p JOIN categories cat ON cat.id = p.category_id
        WHERE p.is_active AND p.blocked_at IS NULL AND cat.is_active AND cat.id IN (
          WITH RECURSIVE t AS (SELECT id FROM categories WHERE slug = {q(slug)} UNION ALL
            SELECT c.id FROM categories c JOIN t ON c.parent_id = t.id) SELECT id FROM t)"""]
    codes = {}
    for k, v in params.items():
        kind, _, code = k.partition(".")
        codes.setdefault(code, {})[kind] = v
    for code, f in codes.items():
        if not code:
            continue
        attr = f"(SELECT id FROM attributes WHERE code = {q(code)})"
        if "f" in f:
            vals = ",".join(q(x) for x in f["f"].split(","))
            t = psql(f"SELECT value_type FROM attributes WHERE code = {q(code)}")
            if t in ("enum", "multi_enum"):
                sets.append(f"SELECT po.product_id FROM product_attribute_options po JOIN attribute_options o ON o.id = po.option_id "
                            f"WHERE po.attribute_id = {attr} AND o.code IN ({vals})")
            else:
                sets.append(f"SELECT product_id FROM product_attribute_values WHERE attribute_id = {attr} AND value IN ({vals})")
        if "b" in f:
            sets.append(f"SELECT product_id FROM product_attribute_values WHERE attribute_id = {attr} AND value = {q(f['b'])}")
        if "min" in f or "max" in f:
            u = f.get("u")
            col = "value_base" if u else "value_number"
            mul = f" * (SELECT to_base FROM measure_units WHERE code = {q(u)})" if u else ""
            c = []
            if "min" in f:
                c.append(f"{col} >= {q(f['min'])}::numeric{mul}")
            if "max" in f:
                c.append(f"{col} <= {q(f['max'])}::numeric{mul}")
            sets.append(f"SELECT product_id FROM product_attribute_values WHERE attribute_id = {attr} AND {' AND '.join(c)}")
    return int(psql("SELECT count(*) FROM (" + " INTERSECT ".join(f"({s})" for s in sets) + ") x"))


def check_counts(p):
    """Every shown facet count equals what the list returns after choosing the
    value (disjunctive within a characteristic), and the totals agree with an
    independent SQL count."""
    big = p["big"]["slug"]
    checks, bad = 0, []
    states = {"no filters": {}} | {k: v for k, v in p["filters"].items() if k in ("opt2", "multi2", "range", "range_unit", "combo4")}
    for sname, st in states.items():
        facets, _, _ = get(f"/categories/{big}/facets", st)
        _, _, body = get("/products", {"category": big} | st)
        checks += 2
        if facets["total"] != body["data"]["total"]:
            bad.append(f"{sname}: facets total {facets['total']} ≠ list total {body['data']['total']}")
        indep = sql_total(big, st)
        if indep != facets["total"]:
            bad.append(f"{sname}: total {facets['total']} ≠ independent SQL {indep}")
        for f in facets["facets"][:8]:
            code = f["code"]
            rest = {k: v for k, v in st.items() if k.partition(".")[2] != code}
            if f["kind"] == "options":
                for o in [o for o in f["options"] if o["count"] > 0][:4]:
                    _, _, b = get("/products", {"category": big, "page_size": "1"} | rest | {f"f.{code}": o["code"]})
                    checks += 1
                    if b["data"]["total"] != o["count"]:
                        bad.append(f"{sname}: {code}={o['code']} shows {o['count']}, list gives {b['meta']['total']}")
            elif f["kind"] == "number" and f.get("min") is not None:
                _, _, b = get("/products", {"category": big, "page_size": "1"} | rest | {f"min.{code}": f["min"]})
                checks += 1
                if b["data"]["total"] != f["count"]:
                    bad.append(f"{sname}: {code} count {f['count']}, list with min gives {b['meta']['total']}")
            elif f["kind"] == "boolean":
                _, _, b = get("/products", {"category": big, "page_size": "1"} | rest | {f"b.{code}": "true"})
                checks += 1
                if b["data"]["total"] != f["true_count"]:
                    bad.append(f"{sname}: {code}=true shows {f['true_count']}, list gives {b['meta']['total']}")
    return checks, bad


def concurrent(p, seconds=20, workers=8):
    big, F = p["big"]["slug"], p["filters"]
    pool = [{}, F["opt1"], F["opt2"], F["range"], F["combo3"], F["combo4"]]
    lat, errs, stop = [], [], time.time() + seconds
    lock = threading.Lock()

    def worker(seed):
        rnd = random.Random(seed)
        while time.time() < stop:
            st = rnd.choice(pool)
            try:
                if rnd.random() < 0.5:
                    _, ms, _ = get("/products", {"category": big, "page_size": "24"} | st)
                else:
                    _, ms, _ = get(f"/categories/{big}/facets", st)
                with lock:
                    lat.append(ms)
            except Exception as e:  # noqa: BLE001 - counted, reported
                with lock:
                    errs.append(str(e)[:200])

    ts = [threading.Thread(target=worker, args=(i,)) for i in range(workers)]
    [t.start() for t in ts]
    [t.join() for t in ts]
    return {"workers": workers, "seconds": seconds, "requests": len(lat), "rps": round(len(lat) / seconds, 1),
            "p50": round(pct(lat, 50), 1), "p95": round(pct(lat, 95), 1), "p99": round(pct(lat, 99), 1), "errors": len(errs)}


# ---- modes -------------------------------------------------------------------

def bench(p):
    res = []
    for sc in scenarios(p):
        try:
            first = run(sc)
        except Exception as e:  # noqa: BLE001 - a timeout is a result too
            res.append({"name": sc["name"], "params": sc["params"], "error": str(e)[:300]})
            print(f"  {sc['name']:<45} ERROR {str(e)[:120]}", flush=True)
            continue
        # A slow scenario is repeated less: the point is its order, not a percentile.
        slow = first["list_ms"] + first.get("facets_ms", 0) > 3000
        if not slow:
            run(sc)
        runs = [run(sc) for _ in range(2 if slow else 20)]
        r = {"name": sc["name"], "params": sc["params"], "total": first["total"], "first_list_ms": round(first["list_ms"], 1),
             "list_p50": round(pct([x["list_ms"] for x in runs], 50), 1), "list_p95": round(pct([x["list_ms"] for x in runs], 95), 1),
             "list_p99": round(pct([x["list_ms"] for x in runs], 99), 1)}
        if sc["facets"]:
            r |= {"first_facets_ms": round(first["facets_ms"], 1), "facets_p50": round(pct([x["facets_ms"] for x in runs], 50), 1),
                  "facets_p95": round(pct([x["facets_ms"] for x in runs], 95), 1),
                  "facets_p99": round(pct([x["facets_ms"] for x in runs], 99), 1), "facets_n": first["facets_n"]}
        res.append(r)
        print(f"  {r['name']:<45} total {r['total']:>8}  list p50 {r['list_p50']:>8} ms"
              + (f"  facets p50 {r['facets_p50']:>8} ms" if "facets_p50" in r else ""), flush=True)
    checks, bad = check_counts(p)
    print(f"  facet counts: {checks} checks, {len(bad)} mismatches", flush=True)
    load = concurrent(p)
    print(f"  8 clients 20 s: {load}", flush=True)
    size = psql("SELECT pg_size_pretty(pg_database_size('qurylys_perf'))")
    rows = json.loads(psql("""SELECT json_object_agg(t, n) FROM (SELECT 'values' t, count(*) n FROM product_attribute_values
        UNION ALL SELECT 'options', count(*) FROM product_attribute_options UNION ALL SELECT 'offers', count(*) FROM offers) x"""))
    out = {"cards": CARDS, "db_size": size, "rows": rows, "picked": {k: v for k, v in p.items() if k != "big"} | {"big": {k: p["big"][k] for k in ("slug", "name_ru", "n")}},
           "scenarios": res, "count_checks": checks, "count_mismatches": bad, "concurrent": load}
    json.dump(out, open(os.path.join(OUT, "results.json"), "w"), ensure_ascii=False, indent=1)
    md = [f"# Perf {CARDS} cards — {size}", "", f"Largest category: {p['big']['name_ru']} ({p['big']['n']}); fields {p['fields']}", "",
          "| scenario | total | list first | list p50 | list p95 | facets first | facets p50 | facets p95 |", "|---|---:|---:|---:|---:|---:|---:|---:|"]
    for r in res:
        if "error" in r:
            md.append(f"| {r['name']} | error: {r['error'][:80]} |||||||")
            continue
        md.append(f"| {r['name']} | {r['total']} | {r['first_list_ms']} | {r['list_p50']} | {r['list_p95']} | "
                  f"{r.get('first_facets_ms', '')} | {r.get('facets_p50', '')} | {r.get('facets_p95', '')} |")
    md += ["", f"Facet counts: {checks} checks, mismatches: {bad or 'none'}", "", f"Concurrent: {load}"]
    open(os.path.join(OUT, "report.md"), "w").write("\n".join(md) + "\n")


def explain(p):
    d = os.path.join(OUT, "explain")
    os.makedirs(d, exist_ok=True)
    summary = []
    for i, sc in enumerate(scenarios(p)):
        try:
            run(sc)  # warm
        except Exception as e:  # noqa: BLE001
            print(f"  {sc['name']}: {str(e)[:120]}", flush=True)
            continue
        since = time.time()
        time.sleep(0.05)
        run(sc)
        time.sleep(0.3)
        logs = subprocess.run(["docker", "logs", "--since", f"{since:.3f}", CONTAINER], capture_output=True, text=True).stderr
        open(os.path.join(d, f"{i:02d}.txt"), "w").write(f"-- {sc['name']}\n-- {sc['params']}\n\n{logs}")
        plans = re.split(r"\n(?=\S.*LOG:  duration: )", logs)
        for pl in plans:
            m = re.search(r"duration: ([\d.]+) ms", pl)
            if not m:
                continue
            text = re.search(r"Query Text: (.*?)(?:\n\s+(?:Aggregate|Limit|Result|Sort|Nested|Hash|Seq|Index|Bitmap|GroupAggregate|HashAggregate|CTE|Gather|Merge|Unique|Finalize|Append|Subquery))", pl, re.S)
            qt = " ".join((text.group(1) if text else "").split())[:110]
            hits = re.search(r"Buffers: shared hit=(\d+)(?: read=(\d+))?", pl)
            seq = sorted(set(re.findall(r"Seq Scan on (\w+)", pl)))
            summary.append({"scenario": sc["name"], "ms": float(m.group(1)), "query": qt,
                            "hit": int(hits.group(1)) if hits else 0, "read": int(hits.group(2) or 0) if hits else 0, "seq": seq})
    json.dump(summary, open(os.path.join(d, "summary.json"), "w"), ensure_ascii=False, indent=1)
    top = sorted(summary, key=lambda x: -x["ms"])[:25]
    md = [f"# EXPLAIN ANALYZE, BUFFERS — {CARDS} cards (slowest 25 statements)", "",
          "| scenario | ms | shared hit | read | seq scans | statement |", "|---|---:|---:|---:|---|---|"]
    for x in top:
        md.append(f"| {x['scenario']} | {x['ms']:.1f} | {x['hit']} | {x['read']} | {', '.join(x['seq'])} | `{x['query']}` |")
    open(os.path.join(d, "summary.md"), "w").write("\n".join(md) + "\n")
    print("\n".join(md))


def same(p):
    """Old (PERF_BEFORE) and new (PERF_API) API on the same data: every answer
    of search, filters, facets, sorting and paging must be the same JSON."""
    a_base, b_base = "http://127.0.0.1:8517/api/v1", API
    old = start_api(os.environ["PERF_BEFORE"], 8517)
    reqs = []
    for sc in scenarios(p):
        for page in ("1", "2"):
            reqs.append(("/products", sc["params"] | {"page": sc["params"].get("page", page)}))
        if sc["facets"]:
            reqs.append((f"/categories/{sc['facets']}/facets", {k: v for k, v in sc["params"].items() if k not in ("category", "page", "page_size", "sort")}))
    for slug in psql("SELECT DISTINCT c.slug FROM products p JOIN categories c ON c.id = p.category_id ORDER BY 1").split():
        reqs.append((f"/categories/{slug}/facets", {}))
        reqs.append(("/products", {"category": slug, "page_size": "48"}))
        reqs.append(("/products", {"category": slug, "sort": "price_asc", "page_size": "48"}))
    for slug in (p["mid"]["slug"], p["small"]["slug"], p["parent"]):
        for w in ("морозостойкий", "классик", "ПЕРФ", "PF-1", "QB000", "zzqxw"):
            reqs.append(("/products", {"category": slug, "q": w, "page_size": "48"}))
    for w in ("PF-1-1", "PF-1", "QB0000", "Демо", "цемент"):
        reqs.append(("/products", {"q": w, "page_size": "48"}))
    bad = []
    try:
        for i, (path, params) in enumerate(reqs):
            _, _, a = get(path, params, a_base)
            _, _, b = get(path, params, b_base)
            if a != b:
                bad.append(f"{path} {params}")
                print(f"  DIFF {path} {params}", flush=True)
            if i % 100 == 0:
                print(f"  {i}/{len(reqs)}", flush=True)
    finally:
        os.killpg(old.pid, signal.SIGTERM)
        old.wait()
    print(f"same: {len(reqs)} requests, {len(bad)} different", flush=True)
    json.dump({"requests": len(reqs), "different": bad}, open(os.path.join(OUT, "same.json"), "w"), ensure_ascii=False, indent=1)
    if bad:
        sys.exit(1)


def main():
    if MODE == "explain":
        psql("ALTER DATABASE qurylys_perf SET session_preload_libraries = 'auto_explain'")
        for k, v in {"log_min_duration": "0", "log_analyze": "on", "log_buffers": "on", "log_timing": "on",
                     "log_nested_statements": "on", "log_format": "text"}.items():
            psql(f"ALTER DATABASE qurylys_perf SET auto_explain.{k} = {q(v)}")
    api = start_api()
    try:
        p = pick()
        print(f"perf {MODE}: {CARDS} cards; largest {p['big']['slug']} ({p['big']['n']}); fields {p['fields']}", flush=True)
        {"bench": bench, "explain": explain, "same": same}[MODE](p)
    finally:
        os.killpg(api.pid, signal.SIGTERM)
        api.wait()
        if MODE == "explain":
            psql("ALTER DATABASE qurylys_perf RESET ALL")
    print("results: " + OUT)


main()
