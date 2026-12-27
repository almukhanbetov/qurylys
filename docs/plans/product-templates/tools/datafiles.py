"""Reading and writing the template files of backend/internal/templates/data.

Schema 2 (Catalog 2.0): attributes name a unit of units.json instead of the unit
text; a template may include a base set of bases/*.json. load() expands both, so
the checks see what the import writes: every field with its unit text.
The same expansion is done by the Go loader (templates.Parse); the tests compare them.
"""
import json
from pathlib import Path

USAGE = ("required", "filter", "searchable", "variant")
# What an include may change in a field of the base set.
OVERRIDE = USAGE + ("source", "source_also", "proposal", "decision")


def read(path):
    return json.loads(Path(path).read_text(encoding="utf8"))


def one(x):
    return json.dumps(x, ensure_ascii=False)


def dump_attributes(schema, attributes):
    out = ["{", f'  "schema": {schema},', '  "attributes": [']
    for i, a in enumerate(attributes):
        end = "," if i < len(attributes) - 1 else ""
        options = a.get("options")
        if options:
            head = one({k: v for k, v in a.items() if k != "options"})[:-1] + ', "options": ['
            out.append("    " + head)
            out += ["      " + one(o) + ("," if j < len(options) - 1 else "") for j, o in enumerate(options)]
            out.append("    ]}" + end)
        else:
            out.append("    " + one(a) + end)
    return "\n".join(out + ["  ]", "}"]) + "\n"


def dump_template(t):
    out = ["{"]
    keys = list(t)
    for i, k in enumerate(keys):
        end = "," if i < len(keys) - 1 else ""
        v = t[k]
        if k in ("attributes", "omitted") and v:
            out.append(f'  "{k}": [')
            out += ["    " + one(x) + ("," if j < len(v) - 1 else "") for j, x in enumerate(v)]
            out.append("  ]" + end)
        else:
            out.append(f'  "{k}": {one(v)}{end}')
    return "\n".join(out + ["}"]) + "\n"


def dump_units(units):
    return dump_list("units", units)


def dump_list(key, items, schema=2):
    out = ["{", f'  "schema": {schema},', f'  "{key}": [']
    out += ["    " + one(x) + ("," if i < len(items) - 1 else "") for i, x in enumerate(items)]
    return "\n".join(out + ["  ]", "}"]) + "\n"


def expand(t, bases):
    """The fields of a template with its includes unrolled, in order."""
    fields = []
    for f in t["attributes"]:
        if "include" not in f:
            fields.append(f)
            continue
        base = bases[f["include"]]
        override, exclude = f.get("override", {}), set(f.get("exclude", []))
        for b in base["attributes"]:
            if b["attribute"] in exclude:
                continue
            x = dict(b)
            for k, v in override.get(b["attribute"], {}).items():
                x[k] = v
            # Keys in the order of a plain field, so the expanded file reads the same.
            fields.append({k: x[k] for k in ("attribute", *USAGE, "show_if", "source", "source_also", "proposal", "decision") if k in x})
    return fields


def load(data):
    """Dictionary (code → attribute with unit text) and expanded templates of a data directory, schema 1 or 2."""
    data = Path(data)
    d = read(data / "attributes.json")
    attrs = {a["code"]: dict(a) for a in d["attributes"]}
    if d["schema"] >= 2:
        units = {u["code"]: u for u in read(data / "units.json")["units"]}
        for a in attrs.values():
            if "unit" in a:
                u = units[a["unit"]]
                a["unit_kk"], a["unit_ru"] = u["symbol_kk"], u["symbol_ru"]
    bases = {b["code"]: b for b in (read(p) for p in sorted((data / "bases").glob("*.json")))} if (data / "bases").is_dir() else {}
    templates = []
    for p in sorted(data.glob("[0-9]*.json")):
        t = read(p)
        t["bases"] = [f["include"] for f in t["attributes"] if "include" in f]
        t["attributes"] = expand(t, bases)
        templates.append(t)
    return attrs, templates, bases
