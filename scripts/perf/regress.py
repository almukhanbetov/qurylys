#!/usr/bin/env python3
"""Existing catalogue behaviour on the large perf database (scripts/perf.sh
regress): categories, demo cards and their offers, real offers and the price
"from", a hidden card, closed prices and the admin API without a session.
Answers of the API are compared with plain SQL. qurylys_perf only; the one
card it hides is shown again at the end."""
import json
import os
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

DB, WORK = sys.argv[1], sys.argv[2]
API = "http://127.0.0.1:8516/api/v1"


def psql(sql):
    return subprocess.run(["psql", "-XAtq", "-v", "ON_ERROR_STOP=1", DB, "-c", sql], check=True, capture_output=True, text=True).stdout.strip()


def get(path, params=None):
    url = API + path + ("?" + urllib.parse.urlencode(params, safe=",") if params else "")
    try:
        with urllib.request.urlopen(url, timeout=300) as r:
            return r.status, json.load(r)
    except urllib.error.HTTPError as e:
        return e.code, json.load(e)


assert psql("SELECT current_database()") == "qurylys_perf", "not the perf database"
env = dict(os.environ, APP_ENV="development", DATABASE_URL=DB, HTTP_ADDR="127.0.0.1:8516",
           CORS_ALLOWED_ORIGINS="http://localhost:3516", PUBLIC_SITE_URL="http://localhost:3516")
api = subprocess.Popen([os.path.join(WORK, "bin", "api")], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
for _ in range(100):
    try:
        urllib.request.urlopen(API + "/health", timeout=2)
        break
    except Exception:
        time.sleep(0.2)

results = []


def check(name, ok, detail=""):
    results.append((name, bool(ok), detail))
    print(("  ok   " if ok else "  FAIL ") + name + (f" — {detail}" if detail and not ok else ""), flush=True)


PUBLIC = "p.is_active AND p.blocked_at IS NULL AND cat.is_active"
try:
    code, tree = get("/categories/tree")

    def nodes(xs):
        return sum(1 + nodes(x.get("children") or []) for x in xs)
    check("category tree", code == 200 and nodes(tree["data"]) == int(psql("SELECT count(*) FROM categories WHERE is_active")),
          f"{code}")

    # Demo categories (seed): totals as plain SQL over the subtree.
    for slug in psql("SELECT DISTINCT c.slug FROM products p JOIN categories c ON c.id = p.category_id WHERE p.is_demo ORDER BY 1").split():
        want = int(psql(f"""WITH RECURSIVE t AS (SELECT id FROM categories WHERE slug = '{slug}' AND is_active UNION ALL
            SELECT c.id FROM categories c JOIN t ON c.parent_id = t.id WHERE c.is_active)
            SELECT count(*) FROM products p JOIN categories cat ON cat.id = p.category_id WHERE {PUBLIC} AND p.category_id IN (SELECT id FROM t)"""))
        code, body = get("/products", {"category": slug})
        check(f"demo category {slug}: {want} cards", code == 200 and body["data"]["total"] == want, f"{code} {body.get('data', {}).get('total')}")

    demo = psql("SELECT p.id FROM products p JOIN offers o ON o.product_id = p.id WHERE p.is_demo ORDER BY p.id LIMIT 1")
    code, d = get(f"/products/{demo}")
    check("demo card opens, marked demo", code == 200 and d["data"]["is_demo"] is True, str(code))
    code, o = get(f"/products/{demo}/offers")
    n = int(psql(f"SELECT count(*) FROM offers o JOIN companies s ON s.id = o.supplier_company_id WHERE o.product_id = {demo} AND o.is_demo AND o.is_active AND s.is_supplier AND s.status = 'active'"))
    check(f"demo card offers: {n}, all demo", code == 200 and len(o["data"]) == n and all(x["is_demo"] for x in o["data"]), str(code))

    # A real card with several public offers: count and the price "from".
    pid = psql("SELECT product_id FROM public_offers GROUP BY product_id HAVING count(*) >= 2 ORDER BY product_id LIMIT 1")
    code, o = get(f"/products/{pid}/offers")
    n = int(psql(f"SELECT count(*) FROM public_offers WHERE product_id = {pid}"))
    check(f"real offers of card {pid}: {n}", code == 200 and len([x for x in o["data"] if not x["is_demo"]]) == n, str(code))
    lo = psql(f"SELECT min(price_tiyn) FROM public_offers o WHERE product_id = {pid} AND o.stock_quantity >= o.min_order_quantity")
    code, d = get(f"/products/{pid}")
    got = (d["data"].get("min_price") or {}).get("amount_tiyn")
    check("price «from» = min public retail price in stock", code == 200 and str(got or "") == lo, f"{got} vs {lo}")
    tiers = json.dumps(o)
    check("public offers carry no wholesale tiers", "tier" not in tiers and "wholesale" not in tiers)

    # A hidden card leaves the list, its page and the facet counts.
    slug, cat = psql(f"""SELECT p.slug || ' ' || c.slug FROM products p JOIN categories c ON c.id = p.category_id
        JOIN category_templates ct ON ct.category_id = c.id WHERE p.slug LIKE 'perf-%' ORDER BY p.id LIMIT 1""").split()
    hid = psql(f"SELECT id FROM products WHERE slug = '{slug}'")
    _, before = get("/products", {"category": cat, "page_size": "1"})
    _, fb = get(f"/categories/{cat}/facets")
    psql(f"UPDATE products SET is_active = FALSE WHERE id = {hid}")
    try:
        _, after = get("/products", {"category": cat, "page_size": "1"})
        _, fa = get(f"/categories/{cat}/facets")
        code, _ = get(f"/products/{hid}")
        check("hidden card: list total −1", after["data"]["total"] == before["data"]["total"] - 1)
        check("hidden card: facets total −1", fa["data"]["total"] == fb["data"]["total"] - 1)
        check("hidden card: page 404", code == 404, str(code))
    finally:
        psql(f"UPDATE products SET is_active = TRUE WHERE id = {hid}")

    sup = psql("SELECT id FROM companies WHERE slug = 'perf-supplier-1'")
    code, _ = get(f"/companies/{sup}/prices", {"product_id": pid})
    check("closed prices without a session: 401", code == 401, str(code))
    code, _ = get("/admin/dashboard")
    check("admin API without a session: refused", code in (401, 403), str(code))
    code, b = get("/products", {"category": cat, "f.no_such_field": "x"})
    check("unknown characteristic: 400 invalid_filter", code == 400 and b["error"]["code"] == "invalid_filter", str(code))
    plain = psql("SELECT c.slug FROM categories c WHERE c.is_active AND NOT EXISTS (SELECT 1 FROM category_templates ct WHERE ct.category_id = c.id) ORDER BY c.id LIMIT 1")
    code, b = get(f"/categories/{plain}/facets")
    check("category without a template: no facets", code == 200 and b["data"]["facets"] == [], str(code))
finally:
    os.killpg(api.pid, signal.SIGTERM)
    api.wait()

bad = [r for r in results if not r[1]]
print(f"regress: {len(results)} checks, {len(bad)} failed")
open(os.path.join(WORK, "regress.md"), "w").write("\n".join(f"- {'ok' if ok else 'FAIL'} {n}" + (f" ({d})" if not ok and d else "") for n, ok, d in results) + "\n")
sys.exit(1 if bad else 0)
