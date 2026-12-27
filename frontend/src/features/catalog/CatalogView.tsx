"use client";

import { usePathname, useSearchParams } from "next/navigation";
import { useMemo, useState } from "react";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import { api, ApiError, productQueryString, type ProductQuery } from "@/lib/api";
import { isNew } from "@/lib/catalog";
import { supplierName as displayName } from "@/lib/suppliers";
import { formatMoney } from "@/lib/format";
import { useApiQuery } from "@/hooks/useApiQuery";
import { PRODUCT_SORTS, type CategoryNode, type ProductSort } from "@/types/api";
import { EmptyState, ErrorState } from "@/components/ui/StateMessage";
import { ButtonLink } from "@/components/ui/Button";
import { Icon } from "@/components/ui/Icon";
import { BrandStrip } from "./BrandStrip";
import { CatalogCard, CatalogGrid, CatalogGridSkeleton } from "./CatalogCard";
import { CategoryFilter } from "./CategoryFilter";
import { CatalogIcon, categoryIcons, type CatalogIconName } from "./icons";
import { Pagination } from "./Pagination";
import { ProductFilters, ProductSearch } from "./ProductFilters";
import { CharacteristicFilters } from "./CharacteristicFilters";
import { attrChips, clearAttr, readAttrs } from "@/lib/facets";

/** Four full rows of five cards on a wide screen. */
const PAGE_SIZE = 20;

const TABS: { sort: "newest" | "offers"; icon: CatalogIconName }[] = [
  { sort: "newest", icon: "sparkle" },
  { sort: "offers", icon: "trophy" },
];

function positive(raw: string | null): number | undefined {
  const n = Number(raw);
  return Number.isSafeInteger(n) && n > 0 ? n : undefined;
}

function readQuery(sp: URLSearchParams): ProductQuery {
  const sort = sp.get("sort");
  const gtin = sp.get("gtin") ?? "";
  const priceMin = positive(sp.get("price_min"));
  const priceMax = positive(sp.get("price_max"));
  return {
    q: sp.get("q")?.trim() || undefined,
    category: sp.get("category") || undefined,
    brand: positive(sp.get("brand")),
    supplier: positive(sp.get("supplier")),
    gtin: /^(\d{8}|\d{12,14})$/.test(gtin) ? gtin : undefined,
    priceMin,
    priceMax: priceMin && priceMax && priceMax < priceMin ? undefined : priceMax,
    inStock: sp.get("in_stock") === "true" || undefined,
    sort: PRODUCT_SORTS.includes(sort as ProductSort) ? (sort as ProductSort) : undefined,
    page: positive(sp.get("page")) ?? 1,
    pageSize: PAGE_SIZE,
    // Characteristic filters belong to the category's template.
    attrs: sp.get("category") ? readAttrs(sp) : undefined,
  };
}

function findCategory(nodes: CategoryNode[], slug: string): CategoryNode | undefined {
  for (const n of nodes) {
    if (n.slug === slug) return n;
    const found = findCategory(n.children, slug);
    if (found) return found;
  }
  return undefined;
}

/**
 * The URL is the single source of truth for search, category, sort and page,
 * so results are shareable and the back button works.
 */
export function CatalogView({ categories }: { categories: CategoryNode[] }) {
  const { t, locale } = useI18n();
  const c = t.catalog;
  const pathname = usePathname();
  const searchParams = useSearchParams();
  const urlQuery = searchParams.toString();
  // The router reports a new URL a moment later; controls must not jump back meanwhile.
  const [current, setCurrent] = useState({ url: urlQuery, qs: urlQuery });
  if (current.url !== urlQuery) setCurrent({ url: urlQuery, qs: urlQuery });
  const query = readQuery(new URLSearchParams(current.qs));
  const key = productQueryString(query);

  const result = useApiQuery(key, (signal) => api.products(query, signal));
  // The counts depend on the filters, not on the page or the sort.
  const facets = useApiQuery(`facets:${productQueryString({ ...query, page: undefined, sort: undefined })}`, (signal) =>
    query.category ? api.facets({ ...query, category: query.category }, signal) : Promise.resolve(null),
  );
  const brands = useApiQuery("catalog-brands", (signal) => api.catalogBrands(signal));
  // The supplier's name for the filter; a supplier that is not public has none.
  const supplier = useApiQuery(`catalog-supplier:${query.supplier ?? ""}`, (signal) =>
    query.supplier ? api.supplier(query.supplier, signal).catch(() => null) : Promise.resolve(null),
  );
  const icons = useMemo(() => categoryIcons(categories), [categories]);
  const brandById = useMemo(() => new Map(brands.data?.map((b) => [b.id, b])), [brands.data]);
  const [now] = useState(() => Date.now());

  // Only the products depend on the query, and the browser loads them: the URL
  // and history change without rendering the whole page on the server again.
  function navigate(qs: string) {
    setCurrent((prev) => ({ ...prev, qs }));
    window.history.pushState(null, "", pathname + qs);
  }

  function update(patch: Partial<ProductQuery>) {
    const next = { ...query, ...patch };
    // Another category has another template: its filters do not apply.
    if ("category" in patch && patch.category !== query.category) next.attrs = undefined;
    // Changing filters returns to the first page.
    if (!("page" in patch)) next.page = 1;
    const qs = productQueryString({ ...next, pageSize: undefined });
    navigate(qs);
    if ("page" in patch) window.scrollTo({ top: 0 });
  }

  const activeCategory = query.category ? findCategory(categories, query.category) : undefined;
  const supplierName = supplier.data && supplier.data.id === query.supplier ? displayName(supplier.data) : undefined;
  const sort = query.sort ?? "newest";
  const data = result.data;
  const gone =
    result.status === "error" &&
    result.error instanceof ApiError &&
    (result.error.code === "category_not_found" || result.error.code === "supplier_not_found" || result.error.code === "invalid_filter");

  const money = (tiyn: number) => formatMoney({ amount_tiyn: tiyn, currency: "KZT" });
  const chips: { label: string; clear: Partial<ProductQuery> }[] = [];
  if (query.q) chips.push({ label: `«${query.q}»`, clear: { q: undefined } });
  if (query.gtin) chips.push({ label: format(c.codeFilter, { code: query.gtin }), clear: { gtin: undefined } });
  if (query.category) {
    chips.push({ label: activeCategory ? pick(locale, activeCategory.name_kk, activeCategory.name_ru) : query.category, clear: { category: undefined } });
  }
  if (query.brand) chips.push({ label: format(c.brandFilter, { name: brandById.get(query.brand)?.name ?? `#${query.brand}` }), clear: { brand: undefined } });
  if (query.supplier) chips.push({ label: format(c.supplierFilter, { name: supplierName ?? `#${query.supplier}` }), clear: { supplier: undefined } });
  if (query.priceMin) chips.push({ label: format(c.priceFilterFrom, { price: money(query.priceMin) }), clear: { priceMin: undefined } });
  if (query.priceMax) chips.push({ label: format(c.priceFilterTo, { price: money(query.priceMax) }), clear: { priceMax: undefined } });
  if (query.inStock) chips.push({ label: c.inStock, clear: { inStock: undefined } });
  if (query.attrs && facets.data) {
    const words = { from: c.rangeFrom, to: c.rangeTo, yes: c.yes, no: c.no };
    for (const chip of attrChips(facets.data.facets, query.attrs, locale, words)) {
      chips.push({ label: chip.label, clear: { attrs: clearAttr(query.attrs, chip.code) } });
    }
  }

  return (
    <div className="grid gap-6 lg:grid-cols-[270px_minmax(0,1fr)]">
      <h1 className="sr-only">{activeCategory ? `${c.title}: ${pick(locale, activeCategory.name_kk, activeCategory.name_ru)}` : c.title}</h1>
      <aside className="lg:sticky lg:top-32 lg:z-10 lg:self-start">
        <CategoryFilter categories={categories} icons={icons} active={query.category} onSelect={(slug) => update({ category: slug })} />
      </aside>

      <div className="min-w-0 space-y-5">
        <BrandStrip brands={brands} active={query.brand} onSelect={(brand) => update({ brand })} />

        <section aria-labelledby="catalog-products" className="rounded-2xl border border-ink-200 bg-white p-4">
          <div className="flex flex-wrap items-center gap-x-4 gap-y-3">
            <h2 id="catalog-products" className="text-lg font-bold">{c.productsTitle}</h2>
            <p className="text-sm text-ink-500" aria-live="polite">
              {data ? format(c.found, { count: data.total }) : t.common.loading}
            </p>
            <label className="flex w-full items-center gap-2 text-sm sm:ml-auto sm:w-auto">
              <span className="text-ink-500">{c.sortLabel}</span>
              <select
                value={sort}
                onChange={(e) => update({ sort: e.target.value as ProductSort })}
                className="h-10 min-w-0 flex-1 rounded-xl border border-ink-200 bg-white px-3 text-base text-ink-900 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-200 md:text-sm"
              >
                {PRODUCT_SORTS.map((s) => (
                  <option key={s} value={s}>{c.sort[s]}</option>
                ))}
              </select>
            </label>
          </div>

          <div className="mt-4 space-y-3">
            <ProductSearch query={query} update={update} />
            <ProductFilters query={query} brands={brands.data ?? []} supplierName={supplierName} update={update} />
            {query.category ? <CharacteristicFilters facets={facets} attrs={query.attrs ?? {}} onChange={(attrs) => update({ attrs })} /> : null}
            {query.priceMin || query.priceMax || query.inStock ? <p className="text-xs text-ink-500">{c.realOnly}</p> : null}
          </div>

          <div role="group" aria-label={c.tabsLabel} className="mt-4 flex gap-2 overflow-x-auto border-b border-ink-100 pb-3">
            {TABS.map((tab) => (
              <button
                key={tab.sort}
                type="button"
                aria-pressed={sort === tab.sort}
                title={tab.sort === "offers" ? c.offersHint : undefined}
                onClick={() => update({ sort: tab.sort })}
                className={`flex h-10 shrink-0 cursor-pointer items-center gap-2 rounded-xl px-4 text-sm font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-brand-600 ${
                  sort === tab.sort ? "bg-brand-700 text-white" : "bg-ink-50 text-ink-700 hover:bg-brand-50 hover:text-brand-800"
                }`}
              >
                <CatalogIcon name={tab.icon} className="h-4 w-4" />
                {c.tabs[tab.sort]}
              </button>
            ))}
          </div>

          {chips.length > 0 ? (
            <div className="mt-3 flex flex-wrap items-center gap-2">
              <ul aria-label={c.activeFilters} className="contents">
                {chips.map((chip) => (
                  <li key={chip.label} className="max-w-full">
                    <button
                      type="button"
                      onClick={() => update(chip.clear)}
                      aria-label={format(c.removeFilter, { name: chip.label })}
                      className="flex max-w-full cursor-pointer items-center gap-1.5 rounded-full bg-brand-100 py-1 pl-3 pr-2 text-xs font-semibold text-brand-800 hover:bg-brand-200 focus-visible:outline-2 focus-visible:outline-brand-600"
                    >
                      <span className="truncate">{chip.label}</span>
                      <Icon name="close" className="h-3.5 w-3.5 shrink-0" />
                    </button>
                  </li>
                ))}
              </ul>
              <button
                type="button"
                onClick={() => navigate(productQueryString({ sort: query.sort }))}
                className="cursor-pointer text-sm font-semibold text-brand-700 hover:underline"
              >
                {c.clearAll}
              </button>
            </div>
          ) : null}

          <p className="mt-3 rounded-xl bg-amber-50 px-4 py-2.5 text-xs text-amber-900 ring-1 ring-amber-100">{t.common.demoNotice}</p>

          <div className="mt-4">
            {gone ? (
              <EmptyState
                title={t.common.notFoundTitle}
                action={<ButtonLink href="/catalog" variant="secondary">{c.resetFilters}</ButtonLink>}
              />
            ) : result.status === "error" ? (
              <ErrorState onRetry={result.retry} />
            ) : !data ? (
              <CatalogGridSkeleton label={t.common.loading} />
            ) : data.items.length === 0 ? (
              <EmptyState
                title={c.emptyTitle}
                text={c.emptyText}
                action={<ButtonLink href="/catalog" variant="secondary">{c.resetFilters}</ButtonLink>}
              />
            ) : (
              <div className={result.status === "loading" ? "opacity-60 transition-opacity" : ""} aria-busy={result.status === "loading"}>
                <CatalogGrid>
                  {data.items.map((p) => (
                    <li key={p.id}>
                      <CatalogCard
                        product={p}
                        brand={p.brand_id ? brandById.get(p.brand_id) : undefined}
                        icon={icons.get(p.category.slug) ?? "box"}
                        isNew={isNew(p.created_at, now)}
                        locale={locale}
                        t={t}
                      />
                    </li>
                  ))}
                </CatalogGrid>
                <Pagination page={data.page} totalPages={data.total_pages} onChange={(page) => update({ page })} />
              </div>
            )}
          </div>
        </section>
      </div>
    </div>
  );
}
