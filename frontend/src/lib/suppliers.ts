import type { SupplierSort } from "@/types/api";

/** Values of one group are alternatives; the groups narrow each other. */
export type SupplierQuery = {
  q?: string;
  /** Category slugs; subcategories are included. */
  categories?: string[];
  /** КАТО codes of regions. */
  regions?: string[];
  cities?: string[];
  brand?: number;
  isNew?: boolean;
  sort?: SupplierSort;
  page?: number;
};

const SORTS: readonly SupplierSort[] = ["newest", "name", "products"];

function positive(raw: string | null): number | undefined {
  const n = Number(raw);
  return Number.isSafeInteger(n) && n > 0 ? n : undefined;
}

/** Repeated values without duplicates and without those the API would refuse. */
function list(sp: URLSearchParams, name: string, valid: RegExp): string[] {
  return [...new Set(sp.getAll(name).map((v) => v.trim()))].filter((v) => valid.test(v)).slice(0, 50);
}

export function readSupplierQuery(sp: URLSearchParams): SupplierQuery {
  return {
    q: sp.get("q")?.trim().slice(0, 100) || undefined,
    categories: list(sp, "category", /^[a-z0-9]+(-[a-z0-9]+)*$/),
    regions: list(sp, "region", /^\d{9}$/),
    cities: list(sp, "city", /^.{1,100}$/u),
    brand: positive(sp.get("brand")),
    isNew: sp.get("new") === "true" || undefined,
    sort: SORTS.find((s) => s === sp.get("sort")),
    page: positive(sp.get("page")),
  };
}

/** The same parameters in the page address and in the API request. */
export function supplierQueryString(q: SupplierQuery): string {
  const p = new URLSearchParams();
  if (q.q) p.set("q", q.q);
  for (const v of q.categories ?? []) p.append("category", v);
  for (const v of q.regions ?? []) p.append("region", v);
  for (const v of q.cities ?? []) p.append("city", v);
  if (q.brand) p.set("brand", String(q.brand));
  if (q.isNew) p.set("new", "true");
  if (q.sort) p.set("sort", q.sort);
  if (q.page && q.page > 1) p.set("page", String(q.page));
  const s = p.toString();
  return s ? `?${s}` : "";
}

/** The name buyers see: the commercial one, or the registered one without it. */
export function supplierName(s: { name: string; commercial_name: string | null }): string {
  return s.commercial_name || s.name;
}
