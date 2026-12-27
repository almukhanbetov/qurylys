"""The customer's decisions of stage 8 (../stage-8-decisions.json) on the template files.

apply_files(data) writes them into a data directory of schema 2: convert.py
calls it after the conversion, so `make catalog-v2-convert` gives the same
files. apply_loaded(attrs, templates) does the same on loaded (expanded)
templates: compare.py applies it to the schema-1 side, so exactly these
differences are allowed. Applying twice changes nothing.
"""
import copy
import json
from pathlib import Path

import datafiles

FILE = Path(__file__).resolve().parent.parent / "stage-8-decisions.json"


def load():
    return json.loads(FILE.read_text(encoding="utf8"))


def _attributes(attrs, d):
    """attrs: list of dictionary entries in file order; changed in place."""
    by = {a["code"]: a for a in attrs}
    for n in d["new_attributes"]:
        if n["code"] in by:
            continue
        if "attribute" in n:  # a new attribute in full, after the last one
            a = copy.deepcopy(n["attribute"])
            attrs.append(a)
        else:  # the same as another one but for its names, right after it
            a = copy.deepcopy(by[n["like"]])
            a["code"], a["name_ru"], a["name_kk"] = n["code"], n["name_ru"], n["name_kk"]
            attrs.insert(attrs.index(by[n["like"]]) + 1, a)
        by[n["code"]] = a
    for c in d["names"]:
        a = by[c["attribute"]]
        target = next(o for o in a["options"] if o["code"] == c["option"]) if "option" in c else a
        key = "name_" + c["lang"]
        if target[key] not in (c["from"], c["to"]):
            raise SystemExit(f"stage-8 decision {c}: the text is {target[key]!r}")
        target[key] = c["to"]


def _fields(code, fields, d):
    for x in d.get("add_fields", []):
        if x["template"] == code and not any(f.get("attribute") == x["field"]["attribute"] for f in fields):
            at = next(i for i, f in enumerate(fields) if f.get("attribute") == x["after"])
            fields.insert(at + 1, copy.deepcopy(x["field"]))
    for r in d["replace"]:
        if r["template"] != code:
            continue
        for f in fields:
            if f["attribute"] == r["from"]:
                f["attribute"] = r["to"]
            if f.get("show_if", {}).get("attribute") == r["from"]:
                f["show_if"]["attribute"] = r["to"]


def apply_files(data):
    data, d = Path(data), load()
    doc = datafiles.read(data / "attributes.json")
    _attributes(doc["attributes"], d)
    (data / "attributes.json").write_text(datafiles.dump_attributes(doc["schema"], doc["attributes"]), encoding="utf8")
    for p in sorted(data.glob("[0-9]*.json")):
        t = datafiles.read(p)
        before = json.dumps(t, ensure_ascii=False)
        _fields(t["code"], t["attributes"], d)
        if json.dumps(t, ensure_ascii=False) != before:
            p.write_text(datafiles.dump_template(t), encoding="utf8")


def apply_loaded(attrs, templates, renamed=None):
    """attrs: code → attribute (as datafiles.load gives); both changed in place.
    renamed (old → new code, merges.json): the decisions name codes of schema 2;
    on schema 1 they apply to every old code that became that code."""
    d = load()
    renamed = renamed or {}
    old = {}
    for c in attrs:
        old.setdefault(renamed.get(c, c), []).append(c)
    spread = dict(d, names=[dict(n, attribute=c) for n in d["names"] for c in old.get(n["attribute"], [n["attribute"]])],
                  new_attributes=[n if "attribute" in n else dict(n, like=old.get(n["like"], [n["like"]])[0]) for n in d["new_attributes"]],
                  replace=[dict(r, **{"from": c}) for r in d["replace"] for c in old.get(r["from"], [r["from"]])],
                  add_fields=[dict(x, after=c) for x in d.get("add_fields", []) for c in old.get(x["after"], [x["after"]])])
    order = list(attrs.values())
    _attributes(order, spread)
    attrs.clear()
    attrs.update({a["code"]: a for a in order})
    for t in templates:
        _fields(t["code"], t["attributes"], spread)
    return d
