import type { Facet } from "../types/api";
import type { Locale } from "./i18n";

/**
 * Characteristic filters of the catalogue (Catalog 2.0, docs/catalog.md): the
 * URL keeps them as the API takes them, f.<code>=a,b, b.<code>=true,
 * min.<code>=6, max.<code>=10. The server checks them against the category
 * template (products.ParseAttrFilters); here only the form is kept.
 */
export type Attrs = Record<string, string>;

const KEY = /^(f|b|min|max)\.([a-z][a-z0-9_]{1,59})$/;
const DECIMAL = /^-?\d{1,12}(?:[.,]\d{1,6})?$/;
/** As products.MaxAttrFilters. */
const MAX_CODES = 20;

/** The characteristic filters of a query string; anything else is left out. */
export function readAttrs(sp: URLSearchParams): Attrs {
  const out: Attrs = {};
  const codes = new Set<string>();
  for (const [k, raw] of sp) {
    const m = KEY.exec(k);
    const v = raw.trim();
    if (!m || !v || k in out) continue;
    if (!codes.has(m[2]!) && codes.size === MAX_CODES) continue;
    if ((m[1] === "min" || m[1] === "max") && !DECIMAL.test(v)) continue;
    if (m[1] === "b" && v !== "true" && v !== "false") continue;
    codes.add(m[2]!);
    out[k] = m[1] === "min" || m[1] === "max" ? v.replace(",", ".") : v;
  }
  return out;
}

/** Adds the filters to a query string, in a stable order (one URL per filter set). */
export function appendAttrs(p: URLSearchParams, attrs: Attrs | undefined): void {
  for (const k of Object.keys(attrs ?? {}).sort()) p.set(k, attrs![k]!);
}

/** A typed number as the API takes it: a dot, or null when it is not a number; "" is no limit. */
export function decimal(raw: string): string | null | "" {
  const v = raw.trim().replace(/\s/g, "");
  if (!v) return "";
  return DECIMAL.test(v) ? v.replace(",", ".") : null;
}

/** The chosen values of a list filter. */
export function chosenValues(attrs: Attrs, code: string): string[] {
  return (attrs[`f.${code}`] ?? "").split(",").filter(Boolean);
}

function set(attrs: Attrs, key: string, value: string): Attrs {
  const next = { ...attrs };
  if (value) next[key] = value;
  else delete next[key];
  return next;
}

/** One value checked or unchecked; the values keep the order of the facet. */
export function toggleValue(attrs: Attrs, facet: Facet, value: string, on: boolean): Attrs {
  const now = new Set(chosenValues(attrs, facet.code));
  if (on) now.add(value);
  else now.delete(value);
  const order = facet.kind === "options" ? (facet.options ?? []).map((o) => o.code) : (facet.values ?? []).map((v) => v.value);
  const sorted = [...order.filter((v) => now.has(v)), ...[...now].filter((v) => !order.includes(v))];
  return set(attrs, `f.${facet.code}`, sorted.join(","));
}

export function setRange(attrs: Attrs, code: string, min: string, max: string): Attrs {
  return set(set(attrs, `min.${code}`, min), `max.${code}`, max);
}

export function setBool(attrs: Attrs, code: string, value: "true" | "false" | ""): Attrs {
  return set(attrs, `b.${code}`, value);
}

/** All filters of one characteristic removed. */
export function clearAttr(attrs: Attrs, code: string): Attrs {
  return Object.fromEntries(Object.entries(attrs).filter(([k]) => k.slice(k.indexOf(".") + 1) !== code));
}

/** How many characteristics are filtered. */
export function activeCount(attrs: Attrs): number {
  return new Set(Object.keys(attrs).map((k) => k.slice(k.indexOf(".") + 1))).size;
}

/** The text of a number with a decimal comma, as in the form. */
const shown = (v: string) => v.replace(".", ",");

/** The chips of the active filters: "Назначение: металл, дерево", "Диаметр, мм: 6–10". */
export function attrChips(
  facets: Facet[],
  attrs: Attrs,
  locale: Locale,
  /** from and to: "от {value}" / "{value} бастап". */
  words: { from: string; to: string; yes: string; no: string },
): { code: string; label: string }[] {
  const out: { code: string; label: string }[] = [];
  for (const f of facets) {
    const name = locale === "kk" ? f.name_kk : f.name_ru;
    const unit = (locale === "kk" ? f.unit_kk : f.unit_ru) ?? "";
    let text = "";
    if (f.kind === "options") {
      const names = new Map((f.options ?? []).map((o) => [o.code, locale === "kk" ? o.name_kk : o.name_ru]));
      text = chosenValues(attrs, f.code).map((c) => names.get(c) ?? c).join(", ");
    } else if (f.kind === "values") {
      text = chosenValues(attrs, f.code).map((v) => v.replaceAll(".", ",")).join(", ");
    } else if (f.kind === "boolean") {
      const b = attrs[`b.${f.code}`];
      text = b === "true" ? words.yes : b === "false" ? words.no : "";
    } else {
      const lo = attrs[`min.${f.code}`];
      const hi = attrs[`max.${f.code}`];
      const range = lo && hi ? `${shown(lo)}–${shown(hi)}` : lo ? words.from.replace("{value}", shown(lo)) : hi ? words.to.replace("{value}", shown(hi)) : "";
      text = range && unit ? `${range} ${unit}` : range;
    }
    if (text) out.push({ code: f.code, label: `${name}: ${text}` });
  }
  return out;
}
