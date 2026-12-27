#!/usr/bin/env python3
"""Checks the templates built into the backend against the PDF drafts and the category snapshot.

  check-templates.py           check only (make check-templates)
  check-templates.py --write   also rewrite ../templates-review.md, the list for the customer's approval

The format itself (codes, types, names, conditions) is checked by the Go tests of
backend/internal/templates; here: every PDF field is covered or left out on
purpose, "required" agrees with the PDF, the category is the right leaf.
"""
import csv, json, sys
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ in the repository
sys.path.insert(0, str(Path(__file__).resolve().parent))
import datafiles  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT.parents[2] / "backend/internal/templates/data"
REVIEW = ROOT / "templates-review.md"


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


pdf = {t["no"]: t for p in sorted((ROOT / "draft").glob("*.json")) for t in read(p)["templates"]}
cats = {c["slug"]: c for c in csv.DictReader(open(ROOT / "categories.tsv", encoding="utf8"), delimiter="\t")}

# Categories approved by the customer but not on the site yet (T11): the
# templates of these PDF numbers are built and checked against them; they are
# created on the site before the import (docs/plans/product-templates/README.md).
NEW_CATEGORIES = list(csv.DictReader(open(ROOT / "new-categories.tsv", encoding="utf8"), delimiter="\t"))
for c in NEW_CATEGORIES:
    cats[c["slug"]] = {**c, "leaf": "t", "is_active": "t", "planned": "t"}
    pdf[int(c["pdf_no"])]["category"] = {"id": None, "slug": c["slug"], "name_kk": c["name_kk"],
                                         "path_ru": cats[c["parent_slug"]]["name_ru"] + " > " + c["name_ru"]}
# Schema 2: units by code, base sets expanded; the checks see what the import writes.
attrs, templates, bases = datafiles.load(DATA)
err = []
# A base set is included only under its category (as the import checks in the database).
by_id = {c["id"]: c["slug"] for c in cats.values() if c.get("id")}
parent = {slug: c.get("parent_slug") or by_id.get(c.get("parent_id", "")) for slug, c in cats.items()}


def under(slug, top):
    while (slug := parent.get(slug)):
        if slug == top:
            return True
    return False


for t in templates:
    for code in t.get("bases", []):
        for slug in t["categories"]:
            if not under(slug, bases[code]["category"]):
                err.append(f"template {t['code']}: category {slug} is not under {bases[code]['category']}, the category of base set {code}")
for t in templates:
    w, src = f"template {t['code']}", pdf.get(t["pdf_no"])
    if not src:
        err.append(f"{w}: no template {t['pdf_no']} in the PDF")
        continue
    for slug in t["categories"]:
        if slug not in cats or cats[slug]["leaf"] != "t" or cats[slug]["is_active"] != "t":
            err.append(f"{w}: {slug} is not an active leaf category")
    if src["category"] and src["category"]["slug"] not in t["categories"]:
        err.append(f"{w}: the PDF template belongs to category {src['category']['slug']}")
    for u in set(src["units"]) - set(t["units"]):
        err.append(f"{w}: unit {u} of the PDF is missing")
    want = {a["source"]: a["required"] for a in src["attributes"]}
    have = {}
    for f in t["attributes"]:
        for s in [f["source"], *f.get("source_also", [])]:
            have.setdefault(s, []).append(f["required"])
    # An optional supplement of a required PDF field (Catalog 2.0 stage 8, e.g.
    # the passport configurations of scaffolding) is allowed only by a
    # customer's decision and while a required field still covers the PDF field.
    for f in t["attributes"]:
        if f.get("decision") and not f["required"] and want.get(f["source"]) and have[f["source"]].count(True):
            have[f["source"]].remove(False)
    omitted = {o["source"] for o in t.get("omitted", [])}
    err += [f"{w}: «{s}» is not in the PDF" for s in (have.keys() | omitted) - want.keys()]
    for s, required in want.items():
        if s not in have and s not in omitted:
            err.append(f"{w}: the PDF field «{s}» is not covered")
        elif s in omitted and required:
            err.append(f"{w}: the required PDF field «{s}» is left out")
        elif s in have and any(r != required for r in have[s]):
            err.append(f"{w}: «{s}» must be {'required' if required else 'optional'}, as in the PDF")

TYPES = {"text": "текст", "integer": "целое число", "number": "число", "boolean": "да/нет", "enum": "список", "multi_enum": "список, несколько значений", "groups": "группы: число × значение"}
STATUS = {"draft": "ждёт утверждения", "approved": "утверждён"}
UNITS = {"piece": "шт.", "set": "комплект (набор)", "kg": "кг", "tonne": "т", "bag": "мешок", "m": "м", "m2": "м²", "m3": "м³", "litre": "л", "pack": "упаковка", "roll": "рулон", "sheet": "лист", "pallet": "паллета"}
PACKAGES = {"coil": "бухта", "reel": "катушка", "box": "коробка", "balloon": "баллон", "bucket": "ведро", "canister": "канистра", "pallet": "паллета", "bag": "мешок"}


def review():
    out = ["# Шаблоны характеристик: на утверждение", "",
           "Файл создаёт `tools/check-templates.py --write` из JSON, вручную не править. Источник — `backend/internal/templates/data/`.",
           "", "Казахские названия и отмеченные предложения в PDF отсутствуют: их нужно подтвердить или исправить."]
    for t in templates:
        out += ["", f"## {t['name_ru']} / {t['name_kk']}", "",
                f"Шаблон PDF {t['pdf_no']:03d}, статус: {STATUS[t['status']]}. Единицы: {', '.join(UNITS[u] for u in t['units']).rstrip('.')}."
                + (f" Упаковка в предложении (предложено): {', '.join(PACKAGES[p] for p in t['packages'])}." if t.get("packages") else "")
                + (" Товар без GTIN: разрешён с причиной и проверкой модератора (предложено)." if t.get("gtin_optional") else ""), "",
                "| Характеристика (RU) | Атауы (KK) | Тип | Обяз. | Значения RU / KK | Предложение сверх PDF или решение | Условие показа |", "|---|---|---|---|---|---|---|"]
        for f in t["attributes"]:
            a = attrs[f["attribute"]]
            unit = f", {a['unit_ru']}" + (f" / {a['unit_kk']}" if a["unit_kk"] != a["unit_ru"] else "") if a.get("unit_ru") else ""
            options = "; ".join(o["name_ru"] if o["name_ru"] == o["name_kk"] else f"{o['name_ru']} / {o['name_kk']}" for o in a.get("options", []))
            cond = f.get("show_if")
            if cond:
                by = attrs[cond["attribute"]]
                cond = f"{by['name_ru']}: " + ", ".join(o["name_ru"] for o in by["options"] if o["code"] in cond["in"])
            out.append(f"| {a['name_ru']} | {a['name_kk']} | {TYPES[a['type']]}{unit} | {'да' if f['required'] else ''} | {options} | {f.get('decision') or f.get('proposal', '')} | {cond or ''} |")
        for o in t.get("omitted", []):
            out += ["", f"Не включено: «{o['source']}» — {o['reason']}."]
        if t.get("questions"):
            out += ["", "Вопросы:", ""] + [f"- {q}" for q in t["questions"]]
    return "\n".join(out) + "\n"

GTIN = {int(r["pdf_no"]) for r in csv.DictReader(open(ROOT / "gtin-exceptions.tsv", encoding="utf8"), delimiter="\t") if r["reason_ru"].strip()}
optional = {t["pdf_no"] for t in templates if t.get("gtin_optional")}
if GTIN != optional:
    err.append(f"gtin-exceptions.tsv must list a reason for exactly the gtin_optional templates: {sorted(optional ^ GTIN)}")

if err:
    print("\n".join(["ERRORS"] + err))
    sys.exit(1)
if "--write" in sys.argv:
    REVIEW.write_text(review(), encoding="utf8")
elif not REVIEW.exists() or REVIEW.read_text(encoding="utf8") != review():
    sys.exit(f"{REVIEW.name} is out of date: run make templates-review")
print("OK:", len(templates), "templates,", len(attrs), "attributes, approved", sum(t["status"] == "approved" for t in templates))
