import type { CategoryTemplate, ProductAttribute, TemplateField, Unit } from "../types/api";
import type { Locale } from "./i18n";

/**
 * Pure logic of the product form (docs/decisions/catalog-templates.md). The
 * same rules as backend/internal/templates/check.go, for hints before sending;
 * the server decides.
 */
export type Values = Record<string, string>;
export type Reason =
  | "unknown_attribute" | "required" | "not_applicable" | "not_a_number" | "not_an_integer" | "out_of_range"
  | "not_a_boolean" | "unknown_option" | "invalid_text" | "invalid_groups";
export type Problems = Record<string, Reason>;

const NUMBER = /^-?\d{1,12}(?:[.,]\d{1,6})?$/;
const GROUP = /^(\d{1,5})\s*[×xXхХ*]\s*(\d{1,12}(?:[.,]\d{1,6})?)$/;
const num = (s: string) => Number(s.replace(",", "."));

/** Fields whose condition is met, in the order of the template. */
export function visibleFields(t: CategoryTemplate, values: Values): TemplateField[] {
  const shown = new Set<string>();
  return t.attributes.filter((f) => {
    // The controlling field always stands earlier in the template.
    const on = !f.show_if || (shown.has(f.show_if.attribute) && f.show_if.in.includes(values[f.show_if.attribute] ?? ""));
    if (on) shown.add(f.code);
    return on;
  });
}

/**
 * What is sent: filled-in visible fields. The form keeps everything that was
 * typed, so returning to a category or an option brings the values back.
 */
export function applicable(t: CategoryTemplate | null, values: Values): Values {
  if (!t) return {};
  const out: Values = {};
  for (const f of visibleFields(t, values)) {
    let v = (values[f.code] ?? "").trim();
    if (f.type === "groups") v = v.split("+").filter((part) => part !== "×").join("+");
    if (f.type === "enum" && !f.options?.some((o) => o.code === v)) v = "";
    if (f.type === "multi_enum") v = chosen(f, v).join(",");
    if (v) out[f.code] = v;
  }
  return out;
}

/**
 * The counter of the form (as in KASPIGOODS): visible fields, the required
 * ones among them and those of them filled in as they would be sent. Fields
 * hidden by their condition are not counted, so they are never missing.
 */
export function fieldCounts(t: CategoryTemplate | null, values: Values): { total: number; required: number; filled: number } {
  if (!t) return { total: 0, required: 0, filled: 0 };
  const shown = visibleFields(t, values);
  const sent = applicable(t, values);
  const required = shown.filter((f) => f.required);
  return { total: shown.length, required: required.length, filled: required.filter((f) => f.code in sent).length };
}

/** Filled-in values that belong to another category and will not be saved. */
export function leftOver(t: CategoryTemplate | null, values: Values): number {
  return leftOverCodes(t, values).length;
}

/** The codes of those values, in the order they were filled in (K2A.6). */
export function leftOverCodes(t: CategoryTemplate | null, values: Values): string[] {
  const known = new Set(t?.attributes.map((f) => f.code));
  return Object.entries(values).filter(([code, v]) => v.trim() !== "" && !known.has(code)).map(([code]) => code);
}

export function problems(t: CategoryTemplate | null, values: Values): Problems {
  if (!t) return {};
  const sent = applicable(t, values);
  const out: Problems = {};
  for (const f of visibleFields(t, values)) {
    const v = sent[f.code];
    const reason = v === undefined ? (f.required ? "required" : null) : problem(f, v);
    if (reason) out[f.code] = reason;
  }
  return out;
}

function problem(f: TemplateField, v: string): Reason | null {
  const outside = (n: number) => (f.min !== undefined && n < Number(f.min)) || (f.max !== undefined && n > Number(f.max));
  switch (f.type) {
    case "integer":
    case "number":
      if (!NUMBER.test(v)) return "not_a_number";
      if (f.type === "integer" && !Number.isInteger(num(v))) return "not_an_integer";
      return outside(num(v)) ? "out_of_range" : null;
    case "groups": {
      const parts = v.split("+").map((p) => GROUP.exec(p.trim()));
      const sizes = parts.map((m) => num(m?.[2] ?? "0"));
      if (parts.length > 10 || parts.some((m) => !m || Number(m[1]) < 1 || Number(m[1]) > 10000) || sizes.includes(0) || new Set(sizes).size < sizes.length) {
        return "invalid_groups";
      }
      return sizes.some(outside) ? "out_of_range" : null;
    }
    case "text":
      return [...v].length > textLimit(f) ? "invalid_text" : null;
    default:
      return null;
  }
}

/** Most characters of a text field, as templates.Attribute.TextLimit. */
export const textLimit = (f: TemplateField) => f.max_length || 200;

/** The known options of a multi_enum value, in the order of the options (templates.Check). */
export function chosen(f: TemplateField, v: string): string[] {
  const codes = new Set(v.split(",").map((c) => c.trim()));
  return (f.options ?? []).filter((o) => codes.has(o.code)).map((o) => o.code);
}

/** The value with one option checked or unchecked. */
export function toggle(f: TemplateField, v: string, code: string, on: boolean): string {
  const codes = new Set(chosen(f, v));
  if (on) codes.add(code);
  else codes.delete(code);
  return (f.options ?? []).filter((o) => codes.has(o.code)).map((o) => o.code).join(",");
}

/** Rows of a "count × number" field; there is always one to fill in. */
export function groupRows(v: string): { count: string; size: string }[] {
  return v.split("+").map((part) => {
    const [count = "", size = ""] = part.split(/[×xXхХ*]/);
    return { count: count.trim(), size: size.trim() };
  });
}

export function joinRows(rows: { count: string; size: string }[]): string {
  const clean = (s: string) => s.replace(/[^\d.,]/g, "");
  const text = rows.map((r) => `${clean(r.count)}×${clean(r.size)}`).join("+");
  return text === "×" ? "" : text;
}

/** The chosen unit when the category uses it; the only possible unit is chosen at once. */
export function allowedUnit(t: CategoryTemplate | null, unit: Unit | ""): Unit | "" {
  if (!t || (unit !== "" && t.units.includes(unit))) return unit;
  return t.units.length === 1 ? (t.units[0] ?? "") : "";
}

/** Older and demo cards have one text for both languages. */
export function attributeText(locale: Locale, a: ProductAttribute): string {
  return (locale === "kk" ? a.value_kk : a.value_ru) || a.value;
}

/** A value of the form as people read it; the same text as templates.Show. */
export function shownValue(locale: Locale, f: TemplateField, v: string, words: { yes: string; no: string }): string {
  switch (f.type) {
    case "boolean":
      return v === "true" ? words.yes : words.no;
    case "enum": {
      const o = f.options?.find((x) => x.code === v);
      return o ? (locale === "kk" ? o.name_kk : o.name_ru) : v;
    }
    case "multi_enum": {
      const names = (f.options ?? []).filter((o) => chosen(f, v).includes(o.code)).map((o) => (locale === "kk" ? o.name_kk : o.name_ru));
      return names.length ? names.join(", ") : v;
    }
    case "text":
      return v;
    default:
      return `${v.replaceAll(".", ",")} ${(locale === "kk" ? f.unit_kk : f.unit_ru) ?? ""}`.trim();
  }
}
