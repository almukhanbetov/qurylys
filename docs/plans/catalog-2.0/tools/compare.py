#!/usr/bin/env python3
"""Compares the templates of schema 1 and schema 2 field by field (check 1 of README, section 9).

  compare.py V1_DIR V2_DIR [REPORT.md]

Both sides are expanded (units, base sets). A difference is allowed only when
the customer approved it: a code renamed by merges.json, a list that became
multi_enum, the unit text «градусы» → «°», the split of «Мощность, Вт/ВА» and the
decisions of stage 8 (../stage-8-decisions.json).
Anything else is an error. The report lists every template and what changed in it.
"""
import sys
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ in the repository
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "product-templates/tools"))
import datafiles as v2json  # noqa: E402
sys.path.insert(0, str(Path(__file__).resolve().parent))
import decisions  # noqa: E402

TEMPLATE_KEYS = ("code", "pdf_no", "status", "name_kk", "name_ru", "categories", "units", "packages", "gtin_optional", "omitted", "questions")
FIELD_KEYS = ("required", "filter", "searchable", "variant", "source", "source_also", "proposal", "decision")
ATTR_KEYS = ("name_kk", "name_ru", "min", "max", "options")
UNIT_TEXT = {"градусы": "°"}  # README, section 5
SPLIT = {"moschnost_vt_va": ("active_power_w", "apparent_power_va")}
SPLIT_SHOW_BY = "power_supplies_transformers_tip"


def main(v1, v2, report=None):
    a1, t1, _ = v2json.load(v1)
    a2, t2, bases = v2json.load(v2)
    renamed = {r["from"]: r["to"] for r in v2json.read(Path(v2) / "merges.json")["renamed"]}
    # Stage 8: the customer's decisions are applied to the schema-1 side, so
    # exactly they may differ; each is listed in the report.
    dec = decisions.apply_loaded(a1, t1, renamed)
    stage8 = {}
    for c in dec["names"]:
        stage8.setdefault(c["attribute"], []).append(f"{c['attribute']}{'.' + c['option'] if 'option' in c else ''}: {c['lang']} «{c['from']}» → «{c['to']}»")
    errors, rows, totals = [], [], {"renamed": 0, "multi_enum": 0, "unit": 0, "split": 0, "base": 0, "stage8": 0}
    by_code = {t["code"]: t for t in t2}
    if len(t1) != len(t2) or {t["code"] for t in t1} != set(by_code):
        errors.append("the sets of templates differ")
    raw = {v2json.read(p)["code"]: v2json.read(p) for p in sorted(Path(v2).glob("[0-9]*.json"))}
    for old in t1:
        new = by_code.get(old["code"])
        if not new:
            continue
        w, changes = f"{old['pdf_no']:03d} {old['code']}", []
        bad = lambda msg: errors.append(f"{w}: {msg}")
        for k in TEMPLATE_KEYS:
            if old.get(k) != new.get(k):
                bad(f"{k} differs")
        includes = [f["include"] for f in raw[old["code"]]["attributes"] if "include" in f]
        if includes:
            changes.append("базовый набор " + ", ".join(includes))
            totals["base"] += 1
        fields = list(new["attributes"])
        j = 0
        for f in old["attributes"]:
            code = f["attribute"]
            if code in SPLIT:
                parts, j = fields[j:j + len(SPLIT[code])], j + len(SPLIT[code])
                if [p["attribute"] for p in parts] != list(SPLIT[code]) or any(
                        p[k] != f[k] for p in parts for k in ("required", "filter", "searchable", "variant", "source")) \
                        or any(p.get("show_if", {}).get("attribute") != SPLIT_SHOW_BY for p in parts):
                    bad(f"the split of {code} is not as decided")
                covered = sorted(o for p in parts for o in p["show_if"]["in"])
                if covered != sorted(o["code"] for o in a1[SPLIT_SHOW_BY]["options"]):
                    bad(f"the split of {code} does not cover every {SPLIT_SHOW_BY} exactly once")
                changes.append(f"{code} → {', '.join(SPLIT[code])}")
                totals["split"] += 1
                continue
            if j >= len(fields):
                bad(f"{code} is missing")
                break
            g = fields[j]
            j += 1
            want = renamed.get(code, code)
            if g["attribute"] != want:
                bad(f"position {j}: {g['attribute']} instead of {want}")
                continue
            if want != code:
                changes.append(f"{code} → {want}")
                totals["renamed"] += 1
            for x in dec.get("add_fields", []):
                if x["template"] == old["code"] and x["field"]["attribute"] == want:
                    changes.append(f"этап 8: добавлено поле {want}")
                    totals["stage8"] += 1
            for r in dec["replace"]:
                if r["template"] == old["code"] and r["to"] == want:
                    changes.append(f"этап 8: {r['from']} → {want}")
                    totals["stage8"] += 1
            if stage8.get(want):
                changes += ["этап 8: " + x for x in stage8[want]]
                totals["stage8"] += len(stage8[want])
            for k in FIELD_KEYS:
                if f.get(k) != g.get(k):
                    bad(f"{code}: {k} differs")
            c1, c2 = f.get("show_if"), g.get("show_if")
            if (c1 is None) != (c2 is None) or c1 and (renamed.get(c1["attribute"], c1["attribute"]) != c2["attribute"] or c1["in"] != c2["in"]):
                bad(f"{code}: show_if differs")
            x, y = a1[code], a2[want]
            for k in ATTR_KEYS:
                if x.get(k) != y.get(k):
                    bad(f"{code}: {k} of the attribute differs")
            if x["type"] != y["type"]:
                if (x["type"], y["type"]) == ("enum", "multi_enum"):
                    changes.append(f"{want}: список → несколько значений")
                    totals["multi_enum"] += 1
                else:
                    bad(f"{code}: type {x['type']} → {y['type']}")
            if y["type"] == "multi_enum" and (g["variant"] or any(h.get("show_if", {}).get("attribute") == want for h in fields)):
                bad(f"{want}: multi_enum is a variant or a condition")
            u1 = (x.get("unit_ru"), x.get("unit_kk"))
            u1 = tuple(UNIT_TEXT.get(u, u) for u in u1)
            if u1 != (y.get("unit_ru"), y.get("unit_kk")):
                bad(f"{code}: unit {x.get('unit_ru')} → {y.get('unit_ru')}")
            elif x.get("unit_ru") in UNIT_TEXT:
                changes.append(f"{want}: единица {x['unit_ru']} → {y['unit_ru']}")
                totals["unit"] += 1
            if ("unit_ru" in y) != ("unit" in a2[want]):
                bad(f"{want}: the unit is not from units.json")
        if j != len(fields):
            bad("extra fields: " + ", ".join(f["attribute"] for f in fields[j:]))
        rows.append((w, old["name_ru"], changes))
    for code, b in bases.items():
        if not b["attributes"]:
            errors.append(f"base {code}: empty")
    lines = ["# Шаблоны: формат 1 → формат 2", "",
             "Файл создаёт `make catalog-v2-compare`. Сравнение поле в поле: порядок, обязательность, фильтр, поиск, вариант, условие показа, источник PDF, названия kk/ru, значения списков (код, kk, ru, порядок), пределы, единицы продажи, упаковка, GTIN.",
             "", f"Шаблонов: {len(rows)}. Без изменений: {sum(not c for _, _, c in rows)}. Замен кода (объединение): {totals['renamed']}. "
                 f"Списков с несколькими значениями: {totals['multi_enum']}. Нормализация единицы: {totals['unit']}. Разделение поля: {totals['split']}. "
                 f"С базовым набором: {totals['base']}. Решений этапа 8 (по использованиям): {totals['stage8']}. Неутверждённых различий: {len(errors)}.", "",
             "| Шаблон | Название | Изменения |", "|---|---|---|"]
    lines += [f"| {w} | {n} | {'; '.join(c) if c else 'без изменений'} |" for w, n, c in rows]
    if errors:
        lines += ["", "## Неутверждённые различия", ""] + [f"- {e}" for e in errors]
    if report:
        Path(report).write_text("\n".join(lines) + "\n", encoding="utf8")
    if errors:
        print("\n".join(["ERRORS"] + errors[:50]))
        sys.exit(1)
    print(f"OK: {len(rows)} templates; renamed {totals['renamed']}, multi_enum {totals['multi_enum']}, unit {totals['unit']}, "
          f"split {totals['split']}, with a base set {totals['base']}, stage 8 decisions {totals['stage8']}; no unapproved difference")


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    main(*sys.argv[1:])
