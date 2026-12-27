#!/usr/bin/env python3
"""From the PDF drafts (../draft) to the templates of the backend, in checked steps.

  prepare-templates.py plan [--write]     what each of the 311 templates still needs; --write: ../templates-plan.md
  prepare-templates.py scaffold NO...     ../prepare/NNN.json: everything known is filled in, the rest is in "todo"
  prepare-templates.py accept NO...       a finished file → backend/internal/templates/data, status draft
  prepare-templates.py approve CODE...    status approved: only after the customer has agreed to templates-review.md

Nothing here touches a database. The PDF is not read again: its text is in ../draft.
Files in ../prepare are not built into the backend, so they may be unfinished.
"""
import csv, json, re, sys
from collections import Counter, defaultdict
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ in the repository
sys.path.insert(0, str(Path(__file__).resolve().parent))
import datafiles  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT.parents[2] / "backend/internal/templates/data"
PREPARE, PLAN = ROOT / "prepare", ROOT / "templates-plan.md"
# Units of the PDF that are kinds of a pack (T13); the rest of the unknown ones are for the customer.
SETS, PACKS = {"набор", "комплект"}, {"баллон": "balloon", "бухта": "coil", "катушка": "reel", "ведро": "bucket", "канистра": "canister"}
DIMENSIONS = [("длин", "length_mm"), ("ширин", "width_mm"), ("высот", "height_mm"), ("толщин", "thickness_mm")]
TYPES = {"enum": "enum", "number": "number", "bool": "boolean", "text": "text"}
# Lists that mean the same in every category; any other list belongs to its own category.
SHARED_LISTS = {"color"}
# One template for several categories: the PDF proposes it, the customer decided on insulation (T12).
SHARED = {297: 273}
PILOT = {1, 60, 62, 94, 96, 101, 170, 191}


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


def line(v):
    return json.dumps(v, ensure_ascii=False)


def dump(d, key):
    """The layout of the files in data/: one attribute (and one option) per line."""
    out = []
    for k, v in d.items():
        if k == key:
            rows = []
            for a in v:
                if key == "attributes" and "options" in a and "name_ru" in a:
                    head = line({x: y for x, y in a.items() if x != "options"})[:-1]
                    rows.append(f'    {head}, "options": [\n' + ",\n".join("      " + line(o) for o in a["options"]) + "\n    ]}")
                else:
                    rows.append("    " + line(a))
            out.append(f'  "{k}": [\n' + ",\n".join(rows) + "\n  ]")
        else:
            out.append(f'  "{k}": {line(v)}')
    return "{\n" + ",\n".join(out) + "\n}\n"


pdf = {t["no"]: t for p in sorted((ROOT / "draft").glob("*.json")) for t in read(p)["templates"]}
section = {t["no"]: p.stem[:2] for p in sorted((ROOT / "draft").glob("*.json")) for t in read(p)["templates"]}
cats = {c["slug"]: c for c in csv.DictReader(open(ROOT / "categories.tsv", encoding="utf8"), delimiter="\t")}

# Categories approved by the customer but not on the site yet (T11): the
# templates of these PDF numbers are built and checked against them; they are
# created on the site before the import (docs/plans/product-templates/README.md).
NEW_CATEGORIES = list(csv.DictReader(open(ROOT / "new-categories.tsv", encoding="utf8"), delimiter="\t"))
for c in NEW_CATEGORIES:
    cats[c["slug"]] = {**c, "leaf": "t", "is_active": "t", "planned": "t"}
    pdf[int(c["pdf_no"])]["category"] = {"id": None, "slug": c["slug"], "name_kk": c["name_kk"],
                                         "path_ru": cats[c["parent_slug"]]["name_ru"] + " > " + c["name_ru"]}
dictionary = read(DATA / "attributes.json")  # as written: schema 2, units by code
written = {a["code"]: a for a in dictionary["attributes"]}
attrs, expanded, _ = datafiles.load(DATA)  # with unit symbols, base sets expanded
ready = {t["pdf_no"]: (DATA / f"{t['pdf_no']:03d}-{t['code']}.json", t) for t in expanded}
unit_codes = {u["symbol_ru"].lower(): u["code"] for u in read(DATA / "units.json")["units"]}
# The same wording as in a finished template: numbers and yes/no keep their meaning, lists do not.
known = defaultdict(set)
for _, t in ready.values():
    for f in t["attributes"]:
        for s in [f["source"], *f.get("source_also", [])]:
            known[s].add(f["attribute"])


# Kazakh words already used: proposed again for the same Russian text, still to be approved.
words = {}
for a in attrs.values():
    for x in [a, *a.get("options", [])]:
        words.setdefault(x["name_ru"].lower(), x["name_kk"])
    words.setdefault(a.get("unit_ru", "").lower(), a.get("unit_kk", ""))


def reusable(source):
    codes = sorted(known.get(source, ()))
    # A text or a list of another category is not the same characteristic.
    return codes if codes and all(attrs[c]["type"] in ("number", "integer", "boolean") or c in SHARED_LISTS for c in codes) else []


def split(source):
    """«длина, ширина и толщина, мм» → separate numbers, only when every word is known."""
    m = re.fullmatch(r"([а-яё ,/×и-]+), мм", source.lower())
    words = [w for w in re.split(r"[,/×]| и ", m[1]) if w.strip()] if m else []
    codes = [next((c for stem, c in DIMENSIONS if w.strip().startswith(stem) and " " not in w.strip()), None) for w in words]
    return codes if len(codes) > 1 and all(codes) and len(set(codes)) == len(codes) else []


def needs(t):
    """Open points of a template, by kind."""
    n = Counter()
    for a in t["attributes"]:
        if reusable(a["source"]):
            continue
        if split(a["source"]):
            continue
        n["kk"] += 1
        n["lists"] += "options_missing" in a["issues"]
        n["units"] += "unit_missing" in a["issues"]
        n["split"] += any(i in a["issues"] for i in ("split_dimensions", "split_or_choose"))
        n["rules"] += "condition_to_formalize" in a["issues"]
    n["tare"] = sum(u not in SETS and u not in PACKS for u in t["units_not_supported"])
    n["category"] = t["category"] is None
    return n


def state(t):
    if t["no"] in ready:
        return "утверждён" if ready[t["no"]][1]["status"] == "approved" else "ждёт утверждения"
    if (PREPARE / f"{t['no']:03d}.json").exists():
        return "готовится"
    if t["no"] in SHARED:
        return f"общий с {SHARED[t['no']]:03d}"
    return "нужна категория (T11)" if t["category"] is None else "не начат"


def batches():
    """At most 25 templates for one review: a PDF section, large ones by their groups."""
    out = []
    for s in sorted(set(section.values())):
        cur = []
        rest = [t for no, t in pdf.items() if section[no] == s and no not in PILOT]
        groups = list(dict.fromkeys(t["group_ru"] for t in rest))
        for g in groups:
            part = [t for t in rest if t["group_ru"] == g]
            while part:
                room = 25 - len(cur)
                if len(part) > room and cur:
                    out.append((s, cur)); cur = []
                    continue
                cur, part = cur + part[:25], part[25:]
        if cur:
            out.append((s, cur))
    return out


def plan():
    total, b = Counter(), batches()
    texts = {a["source"] for t in pdf.values() if t["no"] not in ready for a in t["attributes"] if not reusable(a["source"]) and not split(a["source"])}
    for t in pdf.values():
        if t["no"] not in ready:
            total.update(needs(t))
    st = Counter("общий" if state(t).startswith("общий") else state(t) for t in pdf.values())
    titles = {p.stem[:2]: read(p)["name_ru"] for p in (ROOT / "draft").glob("*.json")}
    out = ["# Шаблоны PDF: план подготовки и импорта", "",
           "Файл создаёт `make templates-plan`, вручную не править. Порядок работы — [README.md](README.md).", "",
           f"Шаблонов {len(pdf)}: " + ", ".join(f"{k} — {v}" for k, v in st.most_common()) + ".", "",
           "Осталось решить во всех неготовых шаблонах:", "",
           "| Что | Характеристик |", "|---|---|",
           f"| Дать казахское название | {total['kk']}, разных формулировок {len(texts)} |", f"| Составить список значений | {total['lists']} |",
           f"| Назначить единицу числа | {total['units']} |", f"| Разделить составное поле | {total['split']} |",
           f"| Записать условие показа правилом | {total['rules']} |", f"| Решить, чем считать тару или секцию (шаблонов) | {total['tare']} |",
           f"| Создать категорию (шаблонов) | {total['category']} |", "",
           "## Партии", "", "Партия — это один список на утверждение и один импорт. Пилот идёт первым.", "",
           "| Партия | Раздел PDF | Шаблоны | Казахские названия | Списки | Единицы | Составные |", "|---|---|---|---|---|---|---|",
           f"| 0 | Пилот | {', '.join(f'{n:03d}' for n in sorted(PILOT))} | готово | готово | готово | готово |"]
    for i, (s, ts) in enumerate(b, 1):
        c = Counter()
        for t in ts:
            c.update(needs(t))
        nos = [t["no"] for t in ts]
        gap = [p for p in sorted(PILOT) if nos[0] < p < nos[-1]]
        out.append(f"| {i} | {titles[s]} | {nos[0]:03d}–{nos[-1]:03d}, {len(nos)} шт.{' (без пилотных)' if gap else ''} | {c['kk']} | {c['lists']} | {c['units']} | {c['split']} |")
    out += ["", "## Все шаблоны", "", "«Осталось» — число характеристик: KK — казахское название, С — список значений, Е — единица, Р — разделить, У — условие.", "",
            "| № | Шаблон | Категория | Полей (обяз.) | Состояние | Осталось |", "|---|---|---|---|---|---|"]
    for t in pdf.values():
        n = needs(t)
        left = "" if t["no"] in ready else ", ".join(f"{k} {n[x]}" for k, x in (("KK", "kk"), ("С", "lists"), ("Е", "units"), ("Р", "split"), ("У", "rules"), ("тара", "tare")) if n[x])
        slug = f"`{t['category']['slug']}`" if t["category"] else "—"
        out.append(f"| {t['no']:03d} | {t['name_ru']} | {slug} | {len(t['attributes'])} ({sum(a['required'] for a in t['attributes'])}) | {state(t)} | {left} |")
    return "\n".join(out) + "\n"


def scaffold(no):
    t, path = pdf[no], PREPARE / f"{no:03d}.json"
    if no in ready:
        sys.exit(f"{no:03d} is already in the backend: edit {ready[no][0].name}")
    if no in SHARED:
        sys.exit(f"{no:03d} is the second category of {SHARED[no]:03d}")
    if path.exists():
        sys.exit(f"{path.name} exists: finish or delete it first")
    if not t["category"]:
        sys.exit(f"{no:03d}: the category does not exist yet (T11)")
    slug, todo, new, fields = t["category"]["slug"], [], [], []
    units = [u for u in t["units"]] + (["set"] if SETS & set(t["units_not_supported"]) else [])
    packages = [PACKS[u] for u in t["units_not_supported"] if u in PACKS]
    todo += [f"единица PDF «{u}»: решить, единица это или упаковка" for u in t["units_not_supported"] if u not in SETS and u not in PACKS]
    if not units:
        todo.append("нет ни одной единицы")
    if packages:
        todo.append("проверить вид упаковки: " + ", ".join(packages))
    for a in t["attributes"]:
        use = {"required": a["required"], "filter": {"no": "none", "after_split": "secondary"}.get(a["filter"], a["filter"]),
               "searchable": a["search"], "variant": a["variant_axis"], "source": a["source"]}
        codes = reusable(a["source"]) or split(a["source"])
        if codes:
            fields += [{"attribute": c, **use} for c in codes]
            continue
        code = a["code"] if a["type"] == "number" and a["unit"] else f"{slug.replace('-', '_')}_{a['code']}"
        code = code[:60].rstrip("_")
        n = {"code": code, "type": TYPES.get(a["type"], ""), "name_kk": words.get(a["name_ru"].lower(), ""), "name_ru": a["name_ru"][:1].upper() + a["name_ru"][1:]}
        if a["unit"]:
            n["unit"] = unit_codes.get(a["unit"].lower(), "")
            if not n["unit"]:
                todo.append(f"«{a['source']}»: единицы «{a['unit']}» нет в units.json")
        if n["type"] == "number":
            n["min"] = "0.001"
        if n["type"] == "enum":
            n["options"] = [{"code": "", "name_kk": words.get(o.lower(), ""), "name_ru": o} for o in a.get("options", [])]
            if not n["options"]:
                todo.append(f"«{a['source']}»: список значений")
        if not n["type"]:
            todo.append(f"«{a['source']}»: разделить на поля")
        if n["type"] == "number" and not a["unit"]:
            todo.append(f"«{a['source']}»: единица или целое число")
        if "condition_to_formalize" in a["issues"]:
            todo.append(f"«{a['source']}»: условие показа (show_if)")
        new.append(n)
        fields.append({"attribute": code, **use})
    clash = [c for c, k in Counter(f["attribute"] for f in fields).items() if k > 1]
    todo += [f"характеристика {c} повторяется" for c in clash]
    doc = {"todo": todo, "new_attributes": new, "template": {
        "schema": 2, "code": slug, "pdf_no": no, "status": "draft", "name_kk": t["category"]["name_kk"], "name_ru": t["name_ru"],
        "categories": [slug] + [pdf[x]["category"]["slug"] for x, y in SHARED.items() if y == no], "units": units,
        **({"packages": packages} if packages else {}), "attributes": fields}}
    PREPARE.mkdir(exist_ok=True)
    path.write_text(json.dumps(doc, ensure_ascii=False, indent=1) + "\n", encoding="utf8")
    print(f"{path.relative_to(ROOT)}: {len(fields)} fields, {len(new)} new attributes, {len(todo)} open points")


def empty(v, where=""):
    if isinstance(v, dict):
        return [e for k, x in v.items() for e in empty(x, f"{where}.{k}")]
    if isinstance(v, list):
        return ([where] if not v else []) + [e for i, x in enumerate(v) for e in empty(x, f"{where}[{i}]")]
    return [where] if v == "" else []


def accept(no):
    path = PREPARE / f"{no:03d}.json"
    doc = read(path)
    new, t = doc["new_attributes"], doc["template"]
    bad = [f"todo: {x}" for x in doc["todo"]] + ["empty " + e for e in empty({"new_attributes": [a for a in new if a], "template": t}) if e != ".new_attributes"]
    bad += [f"{a['code']} already exists with another content" for a in new if a["code"] in written and written[a["code"]] != a]
    codes = attrs.keys() | {a["code"] for a in new}
    bad += [f"{f['attribute']} is not in the dictionary" for f in t["attributes"] if f["attribute"] not in codes]
    if bad:
        sys.exit("\n".join([f"{path.name} is not finished:"] + bad))
    for a in new:
        if a["code"] not in written:
            written[a["code"]] = a
            dictionary["attributes"].append(a)
    (DATA / "attributes.json").write_text(dump(dictionary, "attributes"), encoding="utf8")
    (DATA / f"{no:03d}-{t['code']}.json").write_text(dump(t, "attributes"), encoding="utf8")
    path.unlink()
    print(f"{no:03d}-{t['code']}.json: draft. Next: make templates-review check-templates")


def approve(code):
    p, t = next(((p, t) for p, t in ready.values() if t["code"] == code), (None, None))
    if not p:
        sys.exit(f"no template {code}")
    s = p.read_text(encoding="utf8")
    p.write_text(s.replace('"status": "draft"', '"status": "approved"', 1), encoding="utf8")
    print(f"{p.name}: approved")


cmd, args = (sys.argv[1:2] or ["plan"])[0], sys.argv[2:]
if cmd == "plan":
    text = plan()
    if "--write" in args:
        PLAN.write_text(text, encoding="utf8")
    elif not PLAN.exists() or PLAN.read_text(encoding="utf8") != text:
        sys.exit(f"{PLAN.name} is out of date: run make templates-plan")
    print("OK:", text.split("\n")[4])
elif cmd in ("scaffold", "accept", "approve") and args:
    for a in args:
        {"scaffold": scaffold, "accept": accept}[cmd](int(a)) if cmd != "approve" else approve(a)
else:
    sys.exit(__doc__)
