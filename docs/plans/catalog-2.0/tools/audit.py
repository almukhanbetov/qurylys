#!/usr/bin/env python3
"""Stage 8 of Catalog 2.0: the content check of the 310 templates (README, section 9).

  audit.py              check; exit 1 on an error or an outdated report (make check-templates)
  audit.py --write      also rewrite ../templates-audit.md, the findings for the customer (make templates-review)

Errors are broken rules: the count of templates and PDF positions, merged codes
left behind, base sets expanded twice differently, conditions on hidden or
missing fields, units outside units.json, multi_enum as a variant or condition.
Findings are content the customer decides on: differences from the PDF draft
not explained by a decision or proposal, Russian and Kazakh names, possible
duplicates, flags. Nothing here changes a template.
"""
import collections
import csv
import json
import os
import re
import sys
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT / "docs/plans/product-templates/tools"))
import datafiles  # noqa: E402

DATA = Path(os.environ.get("AUDIT_DATA") or ROOT / "backend/internal/templates/data")  # AUDIT_DATA: a copy, for the self-test
DRAFT = ROOT / "docs/plans/product-templates/draft"
OUT = HERE.parent / "templates-audit.md"


def read(p):
    return json.loads(Path(p).read_text(encoding="utf8"))


attrs, templates, bases = datafiles.load(DATA)
attrs2, templates2, _ = datafiles.load(DATA)
units = {u["code"]: u for u in read(DATA / "units.json")["units"]}
renamed = read(DATA / "merges.json")["renamed"]
pdf = {t["no"]: t for p in sorted(DRAFT.glob("*.json")) for t in read(p)["templates"]}
multi = {r["код"] for r in csv.DictReader(open(HERE.parent / "multi-enum.tsv", encoding="utf8"), delimiter="\t") if r["решение"] == "multi_enum"}
# Codes the conversion (stage 2) left apart on purpose, with the reason: not a finding.
kept_apart = [({r["код после"]} | {c.strip() for c in r["заменяемые коды"].split(",")}, r["причина отказа"])
              for r in csv.DictReader(open(HERE.parent / "merges.tsv", encoding="utf8"), delimiter="\t") if r["решение"] == "не объединять"]
# The customer's decisions of stage 8 (../stage-8-decisions.json): decided, not findings again.
DECISIONS = read(HERE.parent / "stage-8-decisions.json")
kept_apart += [(set(k["codes"]), k["reason"]) for k in DECISIONS["kept_apart"]]
accepted = {(x["template"], x["attribute"]): x["reason"] for x in DECISIONS["accepted"]}

errors = []
findings = collections.defaultdict(list)  # group → [(template, field, text)]


def find(group, template, field, text):
    findings[group].append((template, field, text))


# ---- errors ------------------------------------------------------------------

if len(templates) != 310:
    errors.append(f"templates: {len(templates)}, must be 310")
if len(pdf) != 311:
    errors.append(f"PDF positions: {len(pdf)}, must be 311")
missing = sorted(set(pdf) - {t["pdf_no"] for t in templates})
if len(missing) != 1:
    errors.append(f"PDF positions without a template: {missing}, must be one (the general template)")
if json.dumps(templates, ensure_ascii=False, sort_keys=True) != json.dumps(templates2, ensure_ascii=False, sort_keys=True):
    errors.append("base sets: two expansions differ")
old = {r["from"] for r in renamed}
for t in templates:
    for f in t["attributes"]:
        if f["attribute"] in old:
            errors.append(f"{t['code']}: {f['attribute']} is renamed in merges.json, the old code is still used")
for t in templates:
    for f in [f for f in t["attributes"] if f["attribute"] not in attrs]:
        errors.append(f"{t['code']}: {f['attribute']} is not in attributes.json")
        t["attributes"].remove(f)
for code in old & attrs.keys():
    errors.append(f"attributes.json: the renamed code {code} is still in the dictionary")
targets = collections.defaultdict(set)
for r in renamed:
    targets[r["to"]].add(r["from"])
for a in attrs.values():
    if a.get("unit") and a["unit"] not in units:
        errors.append(f"attribute {a['code']}: unit {a['unit']} is not in units.json")
    if a["type"] == "multi_enum" and a["code"] not in multi and not (targets[a["code"]] & multi):
        errors.append(f"attribute {a['code']}: multi_enum not approved in multi-enum.tsv")
for t in templates:
    fields = {f["attribute"]: f for f in t["attributes"]}
    for f in t["attributes"]:
        a = attrs[f["attribute"]]
        if a["type"] == "multi_enum" and f.get("variant"):
            errors.append(f"{t['code']}: {a['code']} multi_enum is a variant")
        c = f.get("show_if")
        if not c:
            continue
        by = fields.get(c["attribute"])
        if by is None:
            errors.append(f"{t['code']}: {a['code']} shown by {c['attribute']}, not in the template")
            continue
        if attrs[c["attribute"]]["type"] != "enum":
            errors.append(f"{t['code']}: {a['code']} shown by {c['attribute']} of type {attrs[c['attribute']]['type']}")
        # A chain: the controlling field is itself conditional; the field is
        # shown only when both conditions hold, so they must be satisfiable.
        if by.get("show_if"):
            find("Условия показа: цепочки", t["code"], a["code"],
                 f"показывается при {c['attribute']} ∈ {c['in']}, а {c['attribute']} сам показывается при {by['show_if']['attribute']} ∈ {by['show_if']['in']}")
        if f["required"] and not by["required"]:
            find("Условия показа: обязательное поле зависит от необязательного", t["code"], a["code"],
                 f"обязательно, когда показано; {c['attribute']} необязательно — если его не заполнить, поле скрыто и не требуется")

# ---- findings: the PDF draft ---------------------------------------------------

TYPES = {"enum": {"enum", "multi_enum", "boolean"}, "number": {"number", "integer", "groups"}, "text": {"text"}, "bool": {"boolean"}}
norm = lambda s: re.sub(r"\s+", " ", (s or "").lower().replace("ё", "е")).strip(" .")
SAME_UNIT = {"градусы": "°", "градус": "°"}
for t in templates:
    src = pdf.get(t["pdf_no"])
    if not src:
        continue
    by_source = collections.defaultdict(list)
    for f in t["attributes"]:
        for s in [f["source"], *f.get("source_also", [])]:
            by_source[s].append(f)
    for p in src["attributes"]:
        fs = by_source.get(p["source"], [])
        explained = [f for f in fs if f.get("decision") or f.get("proposal")]
        for f in fs:
            a = attrs[f["attribute"]]
            why = " (есть пояснение: " + (f.get("decision") or f.get("proposal")) + ")" if (f.get("decision") or f.get("proposal")) else ""
            if (t["code"], a["code"]) in accepted:
                why = " (" + accepted[(t["code"], a["code"])] + ")"
                find("Справочно: отличия, принятые решением заказчика", t["code"], a["code"], f"в PDF «{p['source']}» — {p['type']}, в шаблоне — {a['type']}{why}")
                continue
            if p["type"] in TYPES and a["type"] not in TYPES[p["type"]] and not why and len(fs) == 1:
                find("PDF: тип отличается без пояснения", t["code"], a["code"], f"в PDF «{p['source']}» — {p['type']}, в шаблоне — {a['type']}")
            if p["unit"] and a.get("unit_ru") and norm(SAME_UNIT.get(p["unit"], p["unit"])) != norm(a["unit_ru"]) and len(fs) == 1:
                find("PDF: единица отличается", t["code"], a["code"], f"в PDF «{p['source']}» — {p['unit']}, в шаблоне — {a['unit_ru']}{why}")
            if p["unit"] and a["type"] in ("number", "integer", "groups") and not a.get("unit") and len(fs) == 1:
                find("PDF: единица потеряна", t["code"], a["code"], f"в PDF «{p['source']}» — {p['unit']}, у характеристики единицы нет{why}")
        if p.get("options") and fs:
            have = {norm(o["name_ru"]) for f in fs for o in attrs[f["attribute"]].get("options", [])}
            # «холодная/горячая вода» is split by the draft into «холодная», «горячая вода».
            lost = [o for o in p["options"] if not any(h == norm(o) or h.startswith(norm(o) + " ") for h in have)]
            if lost and not explained:
                find("PDF: значения списка не перенесены", t["code"], ", ".join(f["attribute"] for f in fs), f"«{p['source']}»: нет {', '.join(lost)}")

# ---- findings: names -----------------------------------------------------------

UNIT_SYMBOLS = {u["symbol_ru"] for u in units.values()} | {u["symbol_kk"] for u in units.values()}
CYR, LAT = re.compile(r"[А-Яа-яЁёӘәҒғҚқҢңӨөҰұҮүҺһІі]"), re.compile(r"[A-Za-z]")
KAZ = re.compile(r"[ӘәҒғҚқҢңӨөҰұҮүҺһІі]")


def mixed(s):
    return [w for w in re.findall(r"[\wА-Яа-яЁё]+", s) if CYR.search(w) and LAT.search(w)]


def names(where_t, where_f, kk, ru, kind):
    for lang, s in (("kk", kk), ("ru", ru)):
        if m := mixed(s):
            find("Названия: латиница внутри кириллического слова", where_t, where_f, f"{kind} {lang} «{s}»: {', '.join(m)}")
        if "  " in s or re.search(r"\s[,.;:]", s):
            find("Названия: лишние пробелы", where_t, where_f, f"{kind} {lang} «{s}»")
    for lang, a, b in (("kk", kk, ru), ("ru", ru, kk)):
        # A unit or a note in one language only: «Өлшемі, мм» against «Размер».
        # Glosses in brackets («қалақша (шпатель)», «(паспорт бойынша)») are translations, not differences.
        extra = [x for x in re.findall(r",\s*[^,]+$|\((?:мәтін|текст)\)", a)
                 if (x.startswith("(") or any(re.search(r"(^|\s)" + re.escape(u) + r"(\s|$|/)", x.strip(", ")) for u in UNIT_SYMBOLS))
                 and not re.search(r",\s*[^,]+$|\((?:мәтін|текст)\)", b)]
        if extra:
            find("Названия: казахское и русское различаются по смыслу", where_t, where_f, f"{kind}: kk «{kk}», ru «{ru}» — только в {lang}: {extra[0].strip(', ')}")
    if kk == ru and re.search(r"[а-я](ая|ый|ой|ое|ые|ого|ую)$", ru):
        find("Названия: русская форма в казахском тексте (вероятно, не переведено)", where_t, where_f, f"{kind} «{ru}»")
        return None
    if kk == ru and CYR.search(ru) and len(ru) > 3 and not KAZ.search(ru) and not re.fullmatch(r"[\d\W]+", ru):
        return ru  # the same text in both languages: maybe not translated
    return None


same_ru = collections.defaultdict(set)
same_kk = collections.defaultdict(set)
untranslated = collections.Counter()
for a in attrs.values():
    if names("словарь", a["code"], a["name_kk"], a["name_ru"], "название"):
        untranslated[("название", a["name_ru"])] += 1
    same_ru[norm(a["name_ru"])].add(a["name_kk"])
    for o in a.get("options", []):
        if names("словарь", a["code"], o["name_kk"], o["name_ru"], f"значение {o['code']}"):
            untranslated[("значение", o["name_ru"])] += 1
        same_kk[norm(o["name_ru"])].add(o["name_kk"])
for (kind, text), n in sorted(untranslated.items()):
    find("Справочно: одинаковые на казахском и русском (заимствованные слова, марки)", "словарь", kind, f"«{text}» — {n}")
for ru, kks in sorted(same_ru.items()):
    if len(kks) > 1:
        find("Названия: одно русское название характеристики — разные казахские", "словарь", ru, " / ".join(sorted(kks)))
for ru, kks in sorted(same_kk.items()):
    if len(kks) > 1:
        find("Названия: одно русское значение — разные казахские переводы", "словарь", ru, " / ".join(sorted(kks)))
for t in templates:
    names(t["code"], "шаблон", t["name_kk"], t["name_ru"], "название шаблона")

# ---- findings: duplicates ------------------------------------------------------

for t in templates:
    seen = collections.defaultdict(list)
    for f in t["attributes"]:
        a = attrs[f["attribute"]]
        seen[("ru", norm(a["name_ru"]))].append(a["code"])
        seen[("kk", norm(a["name_kk"]))].append(a["code"])
    for (lang, name), codes in seen.items():
        if len(codes) > 1:
            find("Дубли: одинаковое название в одном шаблоне", t["code"], ", ".join(codes), f"{lang} «{name}»")
shape = collections.defaultdict(list)
for a in attrs.values():
    shape[(norm(a["name_ru"]), a["type"], a.get("unit"), tuple(o["code"] for o in a.get("options", [])))].append(a["code"])
for (name, typ, unit, _), codes in sorted(shape.items()):
    why = next((r for k, r in kept_apart if set(codes) <= k), None)
    if len(codes) > 1 and why:
        find("Справочно: одинаковые характеристики, оставленные раздельными по решениям (этапы 2 и 8)", "словарь", ", ".join(codes), why)
    elif len(codes) > 1:
        find("Дубли: одинаковые характеристики под разными кодами", "словарь", ", ".join(codes), f"«{name}», {typ}" + (f", {unit}" if unit else ""))
loose = collections.defaultdict(list)
for a in attrs.values():
    if a["type"] in ("number", "integer"):
        loose[(norm(a["name_ru"]), a.get("unit"))].append(a["code"])
for (name, unit), codes in sorted(loose.items()):
    if len(codes) > 1 and not any(set(codes) <= k for k, _ in kept_apart) and \
            len({(attrs[c].get("min"), attrs[c].get("max"), attrs[c]["type"]) for c in codes}) > 1:
        find("Дубли: одно название и единица, разные границы или тип", "словарь", ", ".join(codes),
             "; ".join(f"{c}: {attrs[c]['type']} {attrs[c].get('min', '…')}–{attrs[c].get('max', '…')}" for c in codes) + f", {unit or 'без единицы'}")
for a in attrs.values():
    seen = collections.Counter(norm(o["name_ru"]) for o in a.get("options", []))
    for n, k in seen.items():
        if k > 1:
            find("Дубли: значение списка повторяется (без учёта регистра и ё)", "словарь", a["code"], f"«{n}» × {k}")

# ---- findings: units and numbers -----------------------------------------------

UNIT_WORDS = {u["symbol_ru"] for u in units.values()}
for a in attrs.values():
    if a.get("unit"):
        for s in UNIT_WORDS:
            if re.search(r"(,|\()\s*" + re.escape(s) + r"\s*\)?$", a["name_ru"]):
                find("Единицы: единица повторена в названии", "словарь", a["code"], f"«{a['name_ru']}», единица {a['unit_ru']}")
    if a["type"] in ("number", "integer") and "min" not in a:
        find("Единицы: число без нижней границы (допускает отрицательные)", "словарь", a["code"], f"«{a['name_ru']}»" + (f", {a['unit_ru']}" if a.get("unit") else ""))
    if a["type"] in ("number", "integer", "groups") and not a.get("unit") and re.search(r"(мм|см|кг|Вт|мощност|длин|ширин|высот|толщин|диаметр|масс|вес|объ[её]м|площад|напряжени|давлени|температур)", a["name_ru"], re.I):
        why = next((r for (_, c), r in accepted.items() if c == a["code"]), None)
        if why:
            find("Справочно: отличия, принятые решением заказчика", "словарь", a["code"], f"«{a['name_ru']}» без единицы ({why})")
        else:
            find("Единицы: величина без единицы измерения", "словарь", a["code"], f"«{a['name_ru']}»")
for t in templates:
    by_q = collections.defaultdict(set)
    for f in t["attributes"]:
        a = attrs[f["attribute"]]
        if a.get("unit"):
            by_q[units[a["unit"]]["quantity"]].add(a["unit"])
    for q, us in by_q.items():
        if len(us) > 1:
            find("Справочно: одна величина в разных единицах в одном шаблоне", t["code"], q, ", ".join(sorted(us)))

# ---- findings: flags -----------------------------------------------------------

for t in templates:
    fl = [f for f in t["attributes"] if f["filter"] != "none"]
    if not fl:
        find("Признаки: нет ни одного фильтра", t["code"], "", "")
    if not any(f["filter"] == "primary" for f in t["attributes"]):
        find("Признаки: нет основного фильтра (primary)", t["code"], "", "")
    for f in t["attributes"]:
        a = attrs[f["attribute"]]
        if f["variant"] and not f["required"]:
            find("Справочно: вариант (variant) необязателен", t["code"], a["code"], f"«{a['name_ru']}»")
        if f["searchable"] and a["type"] in ("number", "integer", "boolean", "groups"):
            find("Признаки: searchable у числа или «да/нет»", t["code"], a["code"], f"«{a['name_ru']}», {a['type']}")
        if a["type"] in ("enum", "multi_enum") and len(a.get("options", [])) < 2:
            find("Признаки: список из одного значения", t["code"], a["code"], f"«{a['name_ru']}»")

# ---- GTIN, packages, units of sale ---------------------------------------------

gtin_reasons = {int(r["pdf_no"]) for r in csv.DictReader(open(ROOT / "docs/plans/product-templates/gtin-exceptions.tsv", encoding="utf8"), delimiter="\t") if r["reason_ru"].strip()}
for t in templates:
    if bool(t.get("gtin_optional")) != (t["pdf_no"] in gtin_reasons):
        errors.append(f"{t['code']}: gtin_optional without a reason in gtin-exceptions.tsv, or a reason without gtin_optional")
    src = pdf.get(t["pdf_no"])
    if src and set(src["units"]) - set(t["units"]):
        errors.append(f"{t['code']}: units of sale of the PDF missing: {sorted(set(src['units']) - set(t['units']))}")


# ---- output --------------------------------------------------------------------

def report():
    n_fields = sum(len(t["attributes"]) for t in templates)
    counts = collections.Counter(attrs[f["attribute"]]["type"] for t in templates for f in t["attributes"])
    out = ["# Этап 8: проверка содержания 310 шаблонов — замечания на согласование", "",
           "Файл создаёт `docs/plans/catalog-2.0/tools/audit.py --write` (`make templates-review`), вручную не править. "
           "Замечания — не ошибки: шаблоны ими не меняются, каждое решает заказчик.", "",
           f"Шаблонов: {len(templates)}, полей в шаблонах: {n_fields}, характеристик в словаре: {len(attrs)}, позиций PDF: {len(pdf)}. "
           "Типы полей: " + ", ".join(f"{k} — {v}" for k, v in counts.most_common()) + ".", "",
           f"Ошибок: {len(errors)}.", "", "| Группа | Замечаний |", "|---|---:|"]
    out += [f"| {g} | {len(v)} |" for g, v in sorted(findings.items())]
    for g, v in sorted(findings.items()):
        out += ["", f"## {g}", "", "| Шаблон | Поле | Что |", "|---|---|---|"]
        out += [f"| {t} | `{f}` | {x.replace('|', '/')} |" for t, f, x in v]
    return "\n".join(out) + "\n"


if errors:
    print("\n".join(["ERRORS"] + errors))
    sys.exit(1)
if "--write" in sys.argv:
    OUT.write_text(report(), encoding="utf8")
elif not OUT.exists() or OUT.read_text(encoding="utf8") != report():
    sys.exit(f"{OUT.name} is out of date: run make templates-review")
print(f"OK: {len(templates)} templates, 0 errors; findings for the customer: {sum(len(v) for v in findings.values())} in {len(findings)} groups")
for g, v in sorted(findings.items()):
    print(f"  {len(v):5}  {g}")
