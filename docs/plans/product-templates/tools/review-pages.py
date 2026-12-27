#!/usr/bin/env python3
"""Pages for the customer's approval of the templates, built from the JSON in
backend/internal/templates/data (make templates-review). Do not edit the
output by hand.

review/kk-names.md   every Russian name with the proposed Kazakh one
review/values.md     every list, one row each: allowed values in Russian and Kazakh
review/gtin.md       categories where a product may have no GTIN, with the reason
review/units.md      units of sale changed from the PDF, units proposed for numbers
review/index.html    the same on one page with a search, opens without a network
"""
import csv
import sys
import html
import json
from collections import defaultdict
from pathlib import Path

sys.dont_write_bytecode = True  # no __pycache__ in the repository
sys.path.insert(0, str(Path(__file__).resolve().parent))
import datafiles  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT.parents[2] / "backend/internal/templates/data"
OUT = ROOT / "review"


def read(path):
    return json.loads(path.read_text(encoding="utf8"))


attrs, templates, _ = datafiles.load(DATA)  # schema 2: units by code, base sets expanded
templates = sorted(templates, key=lambda t: t["pdf_no"])
gtin = {int(r["pdf_no"]): r["reason_ru"] for r in csv.DictReader(open(ROOT / "gtin-exceptions.tsv", encoding="utf8"), delimiter="\t")}
TYPES = {"text": "текст", "integer": "целое число", "number": "число", "boolean": "да/нет", "enum": "список", "multi_enum": "список, несколько значений", "groups": "группы: число × значение"}
UNITS = {"piece": "шт.", "set": "комплект", "kg": "кг", "tonne": "т", "bag": "мешок", "m": "м", "m2": "м²", "m3": "м³", "litre": "л",
         "pack": "упаковка", "roll": "рулон", "sheet": "лист", "pallet": "паллета"}

used = defaultdict(list)  # attribute → templates
for t in templates:
    for f in t["attributes"]:
        used[f["attribute"]].append(t)


def where(ts):
    return ", ".join(f"{t['pdf_no']:03d}" for t in ts)


def cell(s):
    return str(s).replace("|", "/").replace("\n", " ")


# --- the four tables: (title, intro, columns, rows) ---------------------------------
names = sorted({(a["name_ru"], a["name_kk"], a.get("unit_ru", ""), a.get("unit_kk", "")) for c, a in attrs.items() if c in used})
kk_rows = []
for ru, kk, unit_ru, unit_kk in names:
    ts = [t for c, a in attrs.items() if c in used and (a["name_ru"], a["name_kk"]) == (ru, kk) for t in used[c]]
    kk_rows.append([ru, kk, f"{unit_ru} / {unit_kk}" if unit_ru else "", len({t["code"] for t in ts}), where(sorted({t["pdf_no"]: t for t in ts}.values(), key=lambda t: t["pdf_no"]))])

value_rows = []
for c, a in sorted(attrs.items(), key=lambda x: (x[1]["name_ru"], x[0])):
    if c in used and a["type"] in ("enum", "multi_enum"):
        value_rows.append([a["name_ru"], "; ".join(o["name_ru"] if o["name_ru"] == o["name_kk"] else f"{o['name_ru']} → {o['name_kk']}" for o in a["options"]),
                           len(a["options"]), where(used[c]), c])

num_rows = []
gtin_rows = [[f"{t['pdf_no']:03d}", t["name_ru"], t["name_kk"], ", ".join(f"`{s}`" for s in t["categories"]), gtin.get(t["pdf_no"], "— причина не записана")]
             for t in templates if t.get("gtin_optional")]

unit_rows = []
for t in templates:
    for q in t.get("questions", []):
        if q.startswith("Единица PDF"):
            unit_rows.append([f"{t['pdf_no']:03d}", t["name_ru"], "единица продажи", q.replace(" Подходит?", ""), ", ".join(UNITS[u] for u in t["units"])])
    for f in t["attributes"]:
        if "единица" in f.get("proposal", "") and "предложена" in f.get("proposal", ""):
            a = attrs[f["attribute"]]
            num_rows.append([f"{t['pdf_no']:03d}", t["name_ru"], "единица характеристики", f"{a['name_ru']}: {a['unit_ru']} / {a['unit_kk']}", ""])

unit_rows += num_rows
TABLES = [
    ("kk-names", "Казахские названия характеристик",
     "Каждое русское название с предложенным казахским; одно название может стоять в нескольких шаблонах.",
     ["Название (RU)", "Атауы (KK)", "Единица RU / KK", "Шаблонов", "PDF №"], kk_rows),
    ("values", "Допустимые значения списков",
     "В PDF списков нет, все значения предложены. Одна строка — один список; значение без стрелки одинаково на двух языках (марка, код).",
     ["Характеристика", "Значения: RU → KK", "Значений", "PDF №", "Код списка"], value_rows),
    ("gtin", "Исключения GTIN",
     "Товар без GTIN разрешён только здесь, с причиной и подтверждением модератора (T1). Если GTIN есть, его вводят как обычно.",
     ["PDF", "Шаблон (RU)", "Шаблон (KK)", "Категории", "Почему штрихкода обычно нет"], gtin_rows),
    ("units", "Изменения единиц измерения",
     "Единицы продажи, которых нет в списке сайта, и единицы, предложенные для чисел, где PDF их не указывает. Не утверждены.",
     ["PDF", "Шаблон", "Что", "Предложение", "Единицы шаблона"], unit_rows),
]


def markdown(name, title, intro, cols, rows):
    out = [f"# {title}", "", f"Создаёт `tools/review-pages.py` (`make templates-review`) из JSON шаблонов; вручную не править. Строк: {len(rows)}.", "", intro, "",
           "| " + " | ".join(cols) + " |", "|" + "---|" * len(cols)]
    out += ["| " + " | ".join(cell(x) for x in r) + " |" for r in rows]
    return "\n".join(out) + "\n"


def page():
    tpl_rows = []
    for t in templates:
        for f in t["attributes"]:
            a = attrs[f["attribute"]]
            cond = f.get("show_if")
            if cond:
                by = attrs[cond["attribute"]]
                cond = f"{by['name_ru']}: " + ", ".join(o["name_ru"] for o in by["options"] if o["code"] in cond["in"])
            tpl_rows.append([f"{t['pdf_no']:03d}", t["name_ru"], a["name_ru"], a["name_kk"], TYPES[a["type"]] + (f", {a['unit_ru']}" if a.get("unit_ru") else ""),
                             "да" if f["required"] else "", "; ".join(f"{o['name_ru']} / {o['name_kk']}" for o in a.get("options", [])),
                             f.get("decision") or f.get("proposal", ""), cond or ""])
    tabs = [("templates", "Шаблоны", "Все шаблоны и их характеристики.",
             ["PDF", "Шаблон", "Характеристика (RU)", "Атауы (KK)", "Тип", "Обяз.", "Значения RU / KK", "Предложение или решение", "Условие показа"], tpl_rows)] + TABLES
    nav = "".join(f'<button data-tab="{k}">{html.escape(title)} <small>{len(rows)}</small></button>' for k, title, _, _, rows in tabs)
    body = ""
    for k, title, intro, cols, rows in tabs:
        head = "".join(f"<th>{html.escape(c)}</th>" for c in cols)
        trs = "".join("<tr>" + "".join(f"<td>{html.escape(str(x))}</td>" for x in r) + "</tr>" for r in rows)
        body += f'<section id="{k}"><p>{html.escape(intro)}</p><table><thead><tr>{head}</tr></thead><tbody>{trs}</tbody></table></section>'
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>QURYLYS: шаблоны на утверждение</title>
<style>
body{{font:14px/1.45 system-ui,sans-serif;margin:0;color:#1d2b26;background:#f6f7f5}}
header{{position:sticky;top:0;background:#123c2f;color:#fff;padding:12px 20px;z-index:1}}
h1{{font-size:18px;margin:0 0 8px}} nav{{display:flex;gap:6px;flex-wrap:wrap}}
nav button{{border:0;border-radius:6px;padding:6px 10px;background:#e7efe9;color:#123c2f;cursor:pointer}}
nav button.on{{background:#f2b632}} input{{margin-top:8px;width:min(480px,100%);padding:6px 8px;border-radius:6px;border:0}}
main{{padding:12px 20px}} section{{display:none}} section.on{{display:block}}
table{{border-collapse:collapse;width:100%;background:#fff}} th,td{{border:1px solid #dfe5e1;padding:4px 6px;text-align:left;vertical-align:top}}
th{{background:#eef3ef;position:sticky;top:118px}} tr:hover td{{background:#fbf6e6}} small{{opacity:.7}}
</style></head><body>
<header><h1>Шаблоны характеристик: на утверждение — {len(templates)} шаблонов</h1><nav>{nav}</nav>
<input type="search" placeholder="Поиск по таблице: слово, номер PDF, код" aria-label="Поиск"></header>
<main>{body}</main>
<script>
const tabs=[...document.querySelectorAll('nav button')], q=document.querySelector('input');
function show(k){{tabs.forEach(b=>b.classList.toggle('on',b.dataset.tab===k));document.querySelectorAll('section').forEach(s=>s.classList.toggle('on',s.id===k));filter();}}
function filter(){{const w=q.value.trim().toLowerCase();document.querySelectorAll('section.on tbody tr').forEach(r=>r.hidden=w&&!r.textContent.toLowerCase().includes(w));}}
tabs.forEach(b=>b.onclick=()=>show(b.dataset.tab));q.oninput=filter;show('templates');
</script></body></html>
"""


def main():
    OUT.mkdir(exist_ok=True)
    for name, title, intro, cols, rows in TABLES:
        (OUT / f"{name}.md").write_text(markdown(name, title, intro, cols, rows), encoding="utf8")
    (OUT / "index.html").write_text(page(), encoding="utf8")  # large, not in git: review/.gitignore
    missing = [r[0] for r in gtin_rows if r[4].startswith("—")]
    extra = sorted(set(gtin) - {t["pdf_no"] for t in templates if t.get("gtin_optional")})
    if missing or extra:
        raise SystemExit(f"gtin-exceptions.tsv: no reason for {missing}, not optional {extra}")
    print(f"OK: review/ — названий {len(kk_rows)}, списков {len(value_rows)}, исключений GTIN {len(gtin_rows)}, единиц {len(unit_rows)}")


main()
