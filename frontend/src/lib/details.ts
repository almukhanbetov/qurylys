import type { ProductDetails } from "@/types/api";

// Weights are whole grams and sides whole millimetres in the API
// (backend/internal/details); people enter kilograms. Integers only, no floats.

export const DETAIL_NUMBERS = ["net_weight_g", "gross_weight_g", "package_length_mm", "package_width_mm", "package_height_mm"] as const;
export type DetailNumber = (typeof DETAIL_NUMBERS)[number];

/** The same fields as typed in the form. */
export type DetailsText = Record<keyof ProductDetails, string>;

const isWeight = (k: DetailNumber) => k.endsWith("_g");

/** 750 g -> "0,75" kg. */
export function kilograms(g: number): string {
  const s = String(g).padStart(4, "0");
  const frac = s.slice(-3).replace(/0+$/, "");
  return s.slice(0, -3) + (frac ? `,${frac}` : "");
}

/** "0,75" kg -> 750 g; null when it is not exact or out of range. */
export function grams(raw: string): number | null {
  const m = /^(\d{1,6})(?:[.,](\d{1,3}))?$/.exec(raw.replace(/[\s\u00a0\u202f]/g, ""));
  if (!m) return null;
  const g = Number(m[1]) * 1000 + Number((m[2] ?? "").padEnd(3, "0"));
  return g > 0 && g <= 100_000_000 ? g : null;
}

function millimetres(raw: string): number | null {
  const v = raw.replace(/[\s\u00a0\u202f]/g, "");
  return /^\d{1,6}$/.test(v) && Number(v) > 0 && Number(v) <= 100_000 ? Number(v) : null;
}

export function detailsText(d?: ProductDetails): DetailsText {
  const n = (k: DetailNumber) => {
    const v = d?.[k] ?? null;
    return v === null ? "" : isWeight(k) ? kilograms(v) : String(v);
  };
  return {
    manufacturer: d?.manufacturer ?? "", country_code: d?.country_code ?? "", mpn: d?.mpn ?? "",
    net_weight_g: n("net_weight_g"), gross_weight_g: n("gross_weight_g"),
    package_length_mm: n("package_length_mm"), package_width_mm: n("package_width_mm"), package_height_mm: n("package_height_mm"),
    model: d?.model ?? "",
  };
}

/** The value for the API, or the first field that is not a number. */
export function parseDetails(t: DetailsText): { value: ProductDetails; wrong: DetailNumber | null } {
  let wrong: DetailNumber | null = null;
  const n = (k: DetailNumber): number | null => {
    if (t[k].trim() === "") return null;
    const v = isWeight(k) ? grams(t[k]) : millimetres(t[k]);
    if (v === null) wrong ??= k;
    return v;
  };
  const value: ProductDetails = {
    manufacturer: t.manufacturer, country_code: t.country_code || null, mpn: t.mpn,
    net_weight_g: n("net_weight_g"), gross_weight_g: n("gross_weight_g"),
    package_length_mm: n("package_length_mm"), package_width_mm: n("package_width_mm"), package_height_mm: n("package_height_mm"),
    model: t.model,
  };
  return { value, wrong };
}

/** Texts used to show the details, in the order of the form. */
export type DetailLabels = {
  manufacturer: string; country: string; mpn: string; model: string; netWeight: string; grossWeight: string; size: string; kg: string; mm: string;
};

/** Filled-in details as people read them. */
export function detailRows(d: ProductDetails, country: string, l: DetailLabels): [string, string][] {
  const weight = (g: number | null) => (g === null ? "" : `${kilograms(g)} ${l.kg}`);
  const sides = [d.package_length_mm, d.package_width_mm, d.package_height_mm];
  const rows: [string, string][] = [
    [l.manufacturer, d.manufacturer],
    [l.country, country],
    [l.mpn, d.mpn],
    [l.model, d.model ?? ""],
    [l.netWeight, weight(d.net_weight_g)],
    [l.grossWeight, weight(d.gross_weight_g)],
    [l.size, sides.some((s) => s !== null) ? `${sides.map((s) => s ?? "—").join(" × ")} ${l.mm}` : ""],
  ];
  return rows.filter(([, v]) => v !== "");
}
