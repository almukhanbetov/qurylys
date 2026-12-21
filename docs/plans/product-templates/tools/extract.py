#!/usr/bin/env python3
"""PDF "Создание товара" -> draft characteristic templates, one JSON per section.

    extract.py FILE.pdf        (needs pdftotext; writes ../draft/*.json)

The PDF gives names, units and a few value lists. Data types, filter, search and
variant flags are NOT in the PDF: they are proposals made by the rules below, so
every attribute keeps its exact source text and says what is unresolved.
"""
import csv, json, re, subprocess, sys
from collections import Counter, OrderedDict
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CYR = dict(zip("абвгдежзийклмнопрстуфхцчшщъыьэюя",
    "a b v g d e zh z i y k l m n o p r s t u f kh ts ch sh shch _ y _ e yu ya".split()))
CYR["ё"] = "e"
UNITS = {"шт.": "piece", "кг": "kg", "т": "tonne", "мешок": "bag", "м": "m", "м²": "m2", "м³": "m3",
    "л": "litre", "упаковка": "pack", "рулон": "roll", "лист": "sheet", "паллета": "pallet"}
MEASURES = ["мм²", "мм/м", "мм", "см", "мкм", "г/м²", "кг/м²", "л/м²", "Вт/м²", "Вт/(м·К)", "м³/ч", "л/мин", "м/мин",
    "об/мин", "Н·м", "А·ч", "Дж", "кВт", "Вт/ВА", "Вт", "мА", "Па", "бар", "лм", "°C", "%", "градусы",
    "мл", "кг", "м", "л", "г", "А", "В", "К"]
UNIT_RE = re.compile(r",\s*(" + "|".join(map(re.escape, sorted(MEASURES, key=len, reverse=True))) + r")$")
# Same category, but name_ru in the database holds Kazakh text (a data defect).
ALIASES = {20: "83", 69: "111"}
PAIRS = ["сухое/мокрое", "строганый/обрезной", "готовая/сухая", "нормальная/быстрая", "телескопический/обычный",
    "многоразовые/одноразовые", "гидрозатвор/сухой затвор", "резьба/сварка"]
BOOL = re.compile(r"^(наличие |самовыравнивание|плавный пуск|магнитн|фиксатор|цифровой дисплей|память|индикация|самоклеящ|"
    r"щёлочестойк|безободк|микролифт|антивибрац|маятниковый|протяжка|ударный режим|быстросъём|перелив$|выдвижной|"
    r"моющиеся|ректификация|центровочное|сменное полотно|выборка четверти|защитная плёнка|люверсы|заземление|"
    r"термостат$|компенсатор|кейс|переключатель душа|кабель-канал$|утепление$|фартук|армирование$|инструмент в комплекте|"
    r"тарифность$|защитный упор|отверстия пылеотвода|подключение пылесоса|хранение настроек)")
NUM = re.compile(r"^(число |количество|длина|ширина|высота|толщина|глубина|диаметр|масса|вес|объём|площадь|мощность|"
    r"напряжение|обороты|частота|давление|рабочее давление|производительность|расход|плотность|насыпная плотность|"
    r"пропускная|напор|температура|скорость|нагрузка|допустимая нагрузка|грузоподъёмность|ёмкость|увеличение|"
    r"межосевое|шаг|радиус|шум|теплопроводность|рабочая длина|рабочая высота|рабочая температура|вместимость|"
    r"тонкость|раппорт|время|жизнеспособность|срок|шт\.|теплоотдача|пустотность|монтажная|установочная|уклон|"
    r"энергия|ход |выход |угол|общая|наружный|посадочный|номинальн|грузопод|крутящий|световой|цветовая)")
ENUM = re.compile(r"^(тип|вид|материал|назначение|цвет|форма|марка|класс|способ|основа|основание|покрытие|питание|"
    r"монтаж$|крепление|подключение|привод|порода|сорт|блеск|степень|фактура|профиль|обработка|поверхность|декор|"
    r"направление|сторона|конструкция|управление|зернистость|стандарт|металл|кромка|среда|связь|"
    r"сезонность|дизайн|состояние|метод|изоляция|соединение|регулировка|рукоятка|IP|морозостойкость|влагостойкость|"
    r"огнестойкость|прочность|подвижность|фаска|остекление|запуск|корпус|рисунок|тара|топливо|охлаждение)")
DIM = re.compile(r"^(размер|габарит|сечение|установочные размеры)")
VARIANT = re.compile(r"^(размер|длина|ширина|высота|толщина|диаметр|наружный диаметр|сечение|цвет|объём|масса|напряжение|"
    r"питание, В|мощность|фракция|зернистость|декор|высота профиля)")


def parse(pdf):
    text = subprocess.run(["pdftotext", "-layout", pdf, "-"], check=True, capture_output=True, text=True).stdout
    out, names, sec, group, cur, field = [], OrderedDict(), None, None, None, None
    blank = head = False
    for line in text.replace("\f", "\n").split("\n"):
        s = line.strip()
        if not s:
            blank = True
            continue
        if m := re.match(r"РАЗДЕЛ (\d+) ИЗ 20", s):
            sec, head, cur = int(m[1]), True, None
            first = sec not in names
            if first:
                names[sec] = ""
            continue
        if re.match(r"QURYLYS B2B", s) or sec is None:
            continue
        if re.match(r"Шаблонов:", s):
            head, blank = False, True
            continue
        if head:  # the section name, possibly in two lines, up to a gap
            if names[sec] and blank and not first:
                head = False
            else:
                if first:
                    names[sec] = (names[sec] + " " + s).strip()
                    blank = False
                    continue
                if s in names[sec]:
                    blank = False
                    continue
                head = False
        if m := re.match(r"(\d{3})\. (.+)", s):
            cur = {"no": int(m[1]), "section": sec, "group": re.sub(r"\s*/?\s*продолжение$", "", group).rstrip(" /"), "name": m[2]}
            out.append(cur)
            field = "name"
        elif cur and (m := re.match(r"(Ед\. изм\.|Обязательные|Дополнительные):\s*(.*)", s)):
            field = {"Е": "units", "О": "required", "Д": "optional"}[m[1][0]]
            cur[field] = m[2]
        elif blank and (not cur or "optional" in cur) or not cur:
            group = s if blank or not group else group + " " + s
            cur = None
        else:
            cur[field] += " " + s
        blank = False
    return names, out


def code(s):
    s = "".join(CYR.get(c, c) for c in s.lower().replace("²", "2").replace("³", "3"))
    return re.sub(r"_+", "_", re.sub(r"[^a-z0-9]+", "_", s)).strip("_")


def attribute(src, required):
    a = OrderedDict(code="", name_ru=src, name_kk=None, required=required, type="text", unit=None)
    issues, options, cond, name = [], [], None, src
    for p in re.findall(r"\(([^)]*)\)", src):
        if "м·К" in p:
            continue
        if re.match(r"(если|для) ", p) or "/" not in p:
            cond = (cond + "; " if cond else "") + p
        else:
            options = [re.sub(r"\s+и др\.?$", "", x).strip() for x in p.split("/")]
            if p.startswith("ЦЕМ "):
                options = [x if x.startswith("ЦЕМ") else "ЦЕМ " + x for x in options]
            if "и др" in p:
                issues.append("options_open")
        name = name.replace(f"({p})", "").strip()
    name = re.sub(r"\s+", " ", name)
    if any(p in name for p in PAIRS):
        options = [x.strip() for x in next(p for p in PAIRS if p in name).split("/")]
    unit = m[1] if (m := UNIT_RE.search(name)) else None
    base = UNIT_RE.sub("", name) if unit else name
    alt = " или " in name or ("/" in base and not options)
    if options:
        a["type"] = "enum"
    elif alt:
        a["type"] = "composite"
        issues.append("split_or_choose")
    elif re.match(r"диапазон|температурный диапазон", base):
        a["type"] = "range"
    elif DIM.match(base):
        a["type"] = "dimensions"
        issues.append("split_dimensions")
    elif re.search(r", | и ", base) and unit:
        a["type"] = "dimensions" if re.search(r"длина|ширина|высота|глубина", base) else "composite"
        issues.append("split_dimensions" if a["type"] == "dimensions" else "split_or_choose")
    elif BOOL.match(base):
        a["type"] = "bool"
    elif unit:
        a["type"] = "number"
    elif "по документу" in base or "по паспорту" in base:
        a["type"] = "text"
        issues.append("document_value")
    elif ENUM.match(base):
        a["type"] = "enum"
        issues.append("options_missing")
    elif NUM.match(base):
        a["type"] = "number"
    if a["type"] in ("number", "range", "dimensions") and not unit and not re.match(r"(число|количество|шт\.) ?", base):
        issues.append("unit_missing")
    a.update(name_ru=re.sub(r"\s+([,;])", r"\1", base), unit=unit, code=code(name if not options else base))
    if options:
        a["options"] = options
    if cond:
        a["condition_ru"] = cond
        issues.append("condition_to_formalize")
    structured = a["type"] in ("enum", "bool", "number", "range")
    a["filter"] = "primary" if structured and required else "secondary" if structured else "after_split" if a["type"] in ("dimensions", "composite") else "no"
    a["search"] = bool(re.match(r"марка|артикул|стандарт|тип|вид|материал|класс|серия|размер резьбы|порода", base))
    a["variant_axis"] = bool(VARIANT.match(base))
    a["source"] = src
    a["issues"] = issues
    return a


def norm(s):
    return re.sub(r"[^a-zа-я0-9]+", " ", s.lower().replace("ё", "е")).strip()


def main():
    names, items = parse(sys.argv[1])
    cats = list(csv.DictReader(open(ROOT / "categories.tsv", encoding="utf8"), delimiter="\t"))
    by_id = {c["id"]: c for c in cats}
    formwork = next(c for c in cats if c["slug"] == "formwork-scaffolding")
    for old in (ROOT / "draft").glob("*.json"):
        old.unlink()
    for sec, sec_name in names.items():
        templates = []
        for t in (x for x in items if x["section"] == sec):
            hit = [c for c in cats if c["leaf"] == "t" and norm(c["name_ru"]) == norm(t["name"])
                   and norm(c["path"].split(" > ")[0]) == norm(sec_name)]
            c = by_id[ALIASES[t["no"]]] if t["no"] in ALIASES else hit[0] if len(hit) == 1 else None
            units = [u.strip() for u in t["units"].split(",")]
            attrs = [attribute(re.sub(r"\s+", " ", x).strip().rstrip("."), req)
                     for key, req in (("required", True), ("optional", False)) for x in t[key].split(";") if x.strip()]
            templates.append(OrderedDict(no=t["no"], name_ru=t["name"], group_ru=t["group"],
                category=dict(id=int(c["id"]), slug=c["slug"], path_ru=c["path"], name_kk=c["name_kk"]) if c else None,
                category_status="existing" if c else "proposed_not_approved",
                parent_category_id=None if c else int(formwork["id"]),
                units_pdf=units, units=[UNITS[u] for u in units if u in UNITS],
                units_not_supported=[u for u in units if u not in UNITS], attributes=attrs))
        path = ROOT / "draft" / f"{sec:02d}-{code(sec_name).replace('_', '-')}.json"
        path.write_text(json.dumps(OrderedDict(schema=1, status="draft", section=sec, name_ru=sec_name, templates=templates),
            ensure_ascii=False, indent=2) + "\n", encoding="utf8")


main()
