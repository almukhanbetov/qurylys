#!/usr/bin/env python3
"""Checks ../draft/*.json against ../categories.tsv and prints the totals used in audit.md."""
import csv, json, sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TYPES = {"text", "enum", "bool", "number", "range", "dimensions", "composite"}
SECTIONS = [61, 64, 19, 15, 15, 13, 12, 16, 12, 2, 15, 8, 7, 8, 12, 5, 4, 8, 8, 7]  # table of contents of the PDF
err, docs = [], [json.loads(p.read_text(encoding="utf8")) for p in sorted((ROOT / "draft").glob("*.json"))]
cats = {c["id"]: c for c in csv.DictReader(open(ROOT / "categories.tsv", encoding="utf8"), delimiter="\t")}
T = [t for d in docs for t in d["templates"]]
A = [(t, a) for t in T for a in t["attributes"]]
if [len(d["templates"]) for d in docs] != SECTIONS:
    err.append("section sizes differ from the table of contents")
if [t["no"] for t in T] != list(range(1, 312)):
    err.append("template numbers are not 1..311")
for t in T:
    w = f"template {t['no']}"
    c = t["category"]
    if c and (str(c["id"]) not in cats or cats[str(c["id"])]["slug"] != c["slug"] or cats[str(c["id"])]["leaf"] != "t"):
        err.append(f"{w}: category {c} is not a leaf of the tree")
    codes = Counter(a["code"] for a in t["attributes"])
    err += [f"{w}: duplicate code {k}" for k, v in codes.items() if v > 1]
    if not any(a["required"] for a in t["attributes"]) or all(a["required"] for a in t["attributes"]):
        err.append(f"{w}: no required or no optional attributes")
    for a in t["attributes"]:
        if a["type"] not in TYPES or not a["code"] or not a["name_ru"] or a["source"].count("(") != a["source"].count(")"):
            err.append(f"{w}: bad attribute {a['source']}")
dup = [k for k, v in Counter(t["category"]["id"] for t in T if t["category"]).items() if v > 1]
err += [f"category {k} has several templates" for k in dup]
used = {str(t["category"]["id"]) for t in T if t["category"]}
print("templates", len(T), "existing", len(used), "proposed", sum(not t["category"] for t in T))
print("attributes", len(A), "required", sum(a["required"] for _, a in A), "distinct source texts", len({a["source"] for _, a in A}), "distinct codes", len({a["code"] for _, a in A}))
print("types", dict(Counter(a["type"] for _, a in A)))
print("filter", dict(Counter(a["filter"] for _, a in A)), "search", sum(a["search"] for _, a in A), "variant", sum(a["variant_axis"] for _, a in A))
print("issues", dict(Counter(i for _, a in A for i in a["issues"])), "with options", sum("options" in a for _, a in A), "conditions", sum("condition_ru" in a for _, a in A))
print("attributes without issues", sum(not a["issues"] for _, a in A))
print("unsupported units", dict(Counter(u for t in T for u in t["units_not_supported"])), "templates without any supported unit", [t["no"] for t in T if not t["units"]])
print("code with several types/units", [(k, sorted(v)) for k, v in __import__("functools").reduce(lambda m, x: (m.setdefault(x[1]["code"], set()).add((x[1]["type"], x[1]["unit"] or "")), m)[1], A, {}).items() if len(v) > 1][:20])
print("leaves without a template", [(c["id"], c["path"]) for c in cats.values() if c["leaf"] == "t" and c["id"] not in used])
print("\n".join(["ERRORS"] + err) if err else "OK")
sys.exit(bool(err))
