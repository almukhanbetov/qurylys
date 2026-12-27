#!/usr/bin/env python3
"""Converts the templates of schema 1 to schema 2 (Catalog 2.0, stage 2).

  convert.py V1_DIR OUT_DIR

V1_DIR is backend/internal/templates/data of the last schema-1 commit
(make catalog-v2-convert takes it from git). Only what the customer approved
changes (docs/plans/catalog-2.0/README.md): the unit text becomes a unit of
units.tsv, codes of merges.tsv are merged, lists of multi-enum.tsv become
multi_enum, «Мощность, Вт/ВА» is split, and the power fields of power tools come
from the base set power-tools-power. Everything else is copied as it is; the
comparison (compare.py) proves it.
"""
import collections, csv, json, shutil, sys
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ in the repository
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "product-templates/tools"))
import datafiles as v2json  # noqa: E402
sys.path.insert(0, str(Path(__file__).resolve().parent))
import decisions  # noqa: E402

PLAN = Path(__file__).resolve().parent.parent


def tsv(name):
    return list(csv.DictReader(open(PLAN / name, encoding="utf8"), delimiter="\t"))


def signature(a):
    """What must coincide for a merge (README, section 4); the order of options included."""
    low = lambda s: s.lower().replace("ё", "е")
    return (a["type"], low(a["name_ru"]), low(a["name_kk"]), a.get("unit_ru"), a.get("unit_kk"), a.get("min"), a.get("max"),
            tuple((o["code"], o["name_kk"], o["name_ru"]) for o in a.get("options", [])))


def units_of_tsv():
    out = []
    for r in tsv("units.tsv"):
        u = {"code": r["код"], "quantity": r["величина"], "symbol_kk": r["kk"], "symbol_ru": r["ru"], "to_base": r["в базовой единице"]}
        if r["базовая"] == "да":
            u["base"] = True
        out.append(u)
    return out


# «Мощность, Вт/ВА» of power-supplies-transformers: decisions of 25.12.2026.
SPLIT_OLD = "moschnost_vt_va"
SPLIT_DECISION = "решение заказчика 25.12.2026: поле PDF разделено на активную (Вт) и полную (ВА) мощность, без пересчёта; для типа «другое» — только Вт"
SPLIT = [
    ({"code": "active_power_w", "type": "number", "name_kk": "Активті қуат", "name_ru": "Активная мощность", "unit": "w"},
     ["blok_pitaniya", "preobrazovatel", "drugoe"]),
    ({"code": "apparent_power_va", "type": "number", "name_kk": "Толық қуат", "name_ru": "Полная мощность", "unit": "va"},
     ["ponizhayuschiy_transformator", "stabilizator_napryazheniya"]),
]
SPLIT_BY = "power_supplies_transformers_tip"

# The base set of power tools: power source, mains power, battery voltage. Its
# fields are those of most templates; an include overrides the rest.
BASE = "power-tools-power"
BASE_CODES = ["power_source", "power_w", "battery_voltage_v"]


def main(v1, out):
    v1, out = Path(v1), Path(out)
    d = v2json.read(v1 / "attributes.json")
    assert d["schema"] == 1, "V1_DIR must hold schema 1"
    attrs = {a["code"]: a for a in d["attributes"]}
    order = [a["code"] for a in d["attributes"]]
    templates = {p.name: v2json.read(p) for p in sorted(v1.glob("[0-9]*.json"))}
    problems, notes = [], []

    # 1. Merges: only groups whose attributes coincide in everything.
    renamed = {}
    for r in tsv("merges.tsv"):
        if r["решение"] != "объединить":
            continue
        target, codes = r["код после"], [c.strip() for c in r["заменяемые коды"].split(",")]
        group = codes + ([target] if target in attrs and target not in codes else [])
        if len({signature(attrs[c]) for c in group}) > 1:
            notes.append(f"not merged, the order of options differs: {target} ← {', '.join(codes)}")
            continue
        if target not in attrs:  # a new code takes the place of the first replaced one
            first = min(codes, key=order.index)
            attrs[target] = {**attrs[first], "code": target}
            order[order.index(first)] = target
        for c in codes:
            if c != target:
                renamed[c] = target
    for c in renamed:
        attrs.pop(c, None)
    order = [c for c in order if c in attrs]
    for t in templates.values():
        for f in t["attributes"]:
            f["attribute"] = renamed.get(f["attribute"], f["attribute"])
            if "show_if" in f:
                f["show_if"]["attribute"] = renamed.get(f["show_if"]["attribute"], f["show_if"]["attribute"])
        codes = [f["attribute"] for f in t["attributes"]]
        if len(codes) != len(set(codes)):
            problems.append(f"{t['code']}: two merged codes in one template")

    # 2. multi_enum.
    multi = {renamed.get(r["код"], r["код"]) for r in tsv("multi-enum.tsv") if r["решение"] == "multi_enum"}
    for c in sorted(multi):
        if c not in attrs or attrs[c]["type"] != "enum":
            problems.append(f"multi_enum {c}: not a list of the dictionary")
            continue
        attrs[c]["type"] = "multi_enum"

    # 3. The split of «Вт/ВА».
    for name, t in templates.items():
        fields = t["attributes"]
        i = next((i for i, f in enumerate(fields) if f["attribute"] == SPLIT_OLD), None)
        if i is None:
            continue
        old = fields[i]
        new = []
        for a, options in SPLIT:
            new.append({"attribute": a["code"], "required": old["required"], "filter": old["filter"], "searchable": old["searchable"],
                        "variant": old["variant"], "show_if": {"attribute": SPLIT_BY, "in": options}, "source": old["source"], "decision": SPLIT_DECISION})
        fields[i:i + 1] = new
    split_from = attrs.pop(SPLIT_OLD)
    at = order.index(SPLIT_OLD)
    order[at:at + 1] = [a["code"] for a, _ in SPLIT]
    for a, _ in SPLIT:
        attrs[a["code"]] = {**a, **({"min": split_from["min"]} if "min" in split_from else {})}

    # 4. Units.
    units = units_of_tsv()
    by_symbol = {u["symbol_ru"]: u for u in units}
    for c in order:
        a = attrs[c]
        if "unit" in a or "unit_ru" not in a:
            continue
        text = "°" if a["unit_ru"] == "градусы" else a["unit_ru"]
        u = by_symbol.get(text)
        if not u:
            problems.append(f"attribute {c}: unit {a['unit_ru']} is not in units.tsv")
            continue
        if a["unit_kk"] != u["symbol_kk"]:
            notes.append(f"attribute {c}: unit text {a['unit_ru']} / {a['unit_kk']} becomes {u['symbol_ru']} / {u['symbol_kk']}")
        keys = list(a)
        at = keys.index("unit_kk")
        a = {k: v for k, v in a.items() if k not in ("unit_kk", "unit_ru")}
        items = list(a.items())
        items.insert(at, ("unit", u["code"]))
        attrs[c] = dict(items)

    # 5. The base set of power tools.
    users = []
    for t in templates.values():
        codes = [f["attribute"] for f in t["attributes"]]
        if "power_source" not in codes:
            continue
        i = codes.index("power_source")
        if codes[i:i + 3] == BASE_CODES:
            users.append(t)
    # The base takes for each field the most common use; equal counts: the first template.
    base_fields = []
    for j, code in enumerate(BASE_CODES):
        uses = collections.Counter()
        for t in users:
            f = t["attributes"][[x["attribute"] for x in t["attributes"]].index("power_source") + j]
            uses[v2json.one(f)] += 1
        best = max(uses.items(), key=lambda kv: kv[1])[0]
        base_fields.append(json.loads(best))
    base = {"schema": 2, "code": BASE, "category": "power-tools", "name_kk": "Электр құралының қуат көзі", "name_ru": "Питание электроинструмента",
            "attributes": base_fields}
    for t in users:
        codes = [f["attribute"] for f in t["attributes"]]
        i = codes.index("power_source")
        override = {}
        for b, f in zip(base_fields, t["attributes"][i:i + 3]):
            diff = {k: f[k] for k in v2json.OVERRIDE if f.get(k) != b.get(k) and k in f}
            gone = [k for k in v2json.OVERRIDE if k in b and k not in f]
            if gone or f.get("show_if") != b.get("show_if"):
                problems.append(f"{t['code']}: {b['attribute']} cannot be expressed by an override")
            if diff:
                override[b["attribute"]] = diff
        include = {"include": BASE}
        if override:
            include["override"] = override
        t["attributes"][i:i + 3] = [include]

    # Write.
    if problems:
        sys.exit("\n".join(["PROBLEMS"] + problems))
    if out.exists():
        shutil.rmtree(out)
    (out / "bases").mkdir(parents=True)
    (out / "attributes.json").write_text(v2json.dump_attributes(2, [attrs[c] for c in order]), encoding="utf8")
    (out / "units.json").write_text(v2json.dump_units(units), encoding="utf8")
    (out / "merges.json").write_text(v2json.dump_list("renamed", [{"from": k, "to": v} for k, v in sorted(renamed.items())])
                                     .replace('"renamed": [', '"note": "old code → code of schema 2 (README, section 4); the first source of future synonyms",\n  "renamed": ['), encoding="utf8")
    (out / "bases" / f"{BASE}.json").write_text(v2json.dump_template(base), encoding="utf8")
    for name, t in templates.items():
        t["schema"] = 2
        (out / name).write_text(v2json.dump_template(t), encoding="utf8")
    decisions.apply_files(out)  # the customer's decisions of stage 8
    print(f"OK: {len(templates)} templates, {len(order)} attributes, merged {len(renamed)} codes, multi_enum {len(multi)}, "
          f"base {BASE} in {len(users)} templates ({sum('override' in f for t in users for f in t['attributes'] if 'include' in f)} with overrides)")
    for n in notes:
        print("note:", n)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
