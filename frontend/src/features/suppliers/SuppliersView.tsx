"use client";

import { usePathname, useSearchParams } from "next/navigation";
import { useRef, useState, type FormEvent } from "react";
import { api } from "@/lib/api";
import { format, pick } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { readSupplierQuery, supplierQueryString, type SupplierQuery } from "@/lib/suppliers";
import { useApiQuery } from "@/hooks/useApiQuery";
import { SUPPLIER_SORTS, type CatalogBrand, type CategoryNode, type SupplierFacets, type SupplierSort } from "@/types/api";
import { Button } from "@/components/ui/Button";
import { Icon } from "@/components/ui/Icon";
import { EmptyState, ErrorState } from "@/components/ui/StateMessage";
import { CatalogIcon, type CatalogIconName } from "@/features/catalog/icons";
import { Pagination } from "@/features/catalog/Pagination";
import { SupplierBanner } from "./SupplierBanner";
import { SupplierCard, SupplierGrid, SupplierSkeletons, type SupplierLayout } from "./SupplierCard";
import { SoonMark, SupplierFilters } from "./SupplierFilters";

// Types and the "top" criterion do not exist yet (A13): shown disabled.
const TABS: { key: "all" | "manufacturers" | "distributors" | "top" | "new"; icon: CatalogIconName; soon?: boolean }[] = [
  { key: "all", icon: "box" },
  { key: "manufacturers", icon: "factory", soon: true },
  { key: "distributors", icon: "truck", soon: true },
  { key: "top", icon: "trophy", soon: true },
  { key: "new", icon: "sparkle" },
];
const LAYOUTS: { key: SupplierLayout; icon: CatalogIconName }[] = [
  { key: "grid", icon: "columns" },
  { key: "list", icon: "list" },
];

function categoryNames(nodes: CategoryNode[], out = new Map<string, CategoryNode>()) {
  for (const n of nodes) {
    out.set(n.slug, n);
    categoryNames(n.children, out);
  }
  return out;
}

/** The address holds the search, filters, sorting, page and layout: links can be shared and "back" works. */
export function SuppliersView({ facets, categories, brands }: { facets: SupplierFacets | null; categories: CategoryNode[]; brands: CatalogBrand[] }) {
  const { t, locale } = useI18n();
  const p = t.suppliersPage;
  const pathname = usePathname();
  const url = useSearchParams().toString();
  // The router reports a new address a moment later; controls must not jump back meanwhile.
  const [current, setCurrent] = useState({ url, qs: url });
  if (current.url !== url) setCurrent({ url, qs: url });
  const sp = new URLSearchParams(current.qs);
  const query = readSupplierQuery(sp);
  const layout: SupplierLayout = sp.get("view") === "list" ? "list" : "grid";
  const sort = query.sort ?? "newest";
  const request = { ...query, sort };
  const result = useApiQuery(supplierQueryString(request), (signal) => api.suppliers(request, signal));
  const list = useRef<HTMLDivElement>(null);

  function navigate(next: SupplierQuery, view: SupplierLayout) {
    const params = new URLSearchParams(supplierQueryString(next));
    if (view === "list") params.set("view", view);
    const qs = params.toString();
    setCurrent((prev) => ({ ...prev, qs }));
    window.history.pushState(null, "", pathname + (qs ? `?${qs}` : ""));
  }

  function update(patch: Partial<SupplierQuery>) {
    // Changing filters returns to the first page.
    navigate({ ...query, page: undefined, ...patch }, layout);
    if ("page" in patch) list.current?.scrollIntoView();
  }

  function search(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    update({ q: String(new FormData(e.currentTarget).get("q") ?? "").trim() || undefined });
  }

  const names = categoryNames(categories);
  const chips: { key: string; label: string; clear: Partial<SupplierQuery> }[] = [];
  if (query.q) chips.push({ key: "q", label: `«${query.q}»`, clear: { q: undefined } });
  if (query.isNew) chips.push({ key: "new", label: p.tabs.new, clear: { isNew: undefined } });
  if (query.brand) {
    const name = brands.find((b) => b.id === query.brand)?.name ?? `#${query.brand}`;
    chips.push({ key: "brand", label: format(p.brandFilter, { name }), clear: { brand: undefined } });
  }
  for (const slug of query.categories ?? []) {
    const n = names.get(slug);
    chips.push({ key: `c${slug}`, label: n ? pick(locale, n.name_kk, n.name_ru) : slug, clear: { categories: query.categories?.filter((x) => x !== slug) } });
  }
  for (const code of query.regions ?? []) {
    const r = facets?.regions.find((x) => x.code === code);
    chips.push({ key: `r${code}`, label: r ? pick(locale, r.name_kk, r.name_ru) : code, clear: { regions: query.regions?.filter((x) => x !== code) } });
  }
  for (const city of query.cities ?? []) {
    chips.push({ key: `t${city}`, label: city, clear: { cities: query.cities?.filter((x) => x !== city) } });
  }
  const clear = chips.length > 0 ? () => navigate({ sort: query.sort }, layout) : undefined;
  const data = result.data;
  const field = "rounded-xl border border-ink-200 bg-white text-base text-ink-900 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-200 md:text-sm";

  return (
    <div className="grid gap-5 lg:grid-cols-[290px_minmax(0,1fr)]">
      <aside aria-label={p.filters} className="lg:self-start max-lg:order-2">
        <SupplierFilters query={query} facets={facets} categories={categories} update={update} clear={clear} />
      </aside>

      <div className="min-w-0 max-lg:contents lg:space-y-4">
        <div className="max-lg:order-1"><SupplierBanner t={t} /></div>

        <div ref={list} className="min-w-0 scroll-mt-32 space-y-4 max-lg:order-3">
          <div className="space-y-3 rounded-2xl border border-ink-200 bg-white p-3 sm:p-4">
            <div role="group" aria-label={p.tabsLabel} className="flex gap-2 overflow-x-auto pb-1 md:flex-wrap md:overflow-visible md:pb-0">
              {TABS.map((tab) => {
                const active = !tab.soon && (tab.key === "new") === !!query.isNew;
                return (
                  <button
                    key={tab.key}
                    type="button"
                    disabled={tab.soon}
                    aria-pressed={tab.soon ? undefined : active}
                    title={tab.key === "new" ? p.newHint : tab.key === "top" ? p.topHint : tab.soon ? p.typeHint : undefined}
                    onClick={() => update({ isNew: tab.key === "new" || undefined })}
                    className={`flex h-10 shrink-0 items-center gap-1.5 rounded-xl px-3 text-sm font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-brand-600 ${
                      tab.soon
                        ? "cursor-not-allowed bg-ink-50 text-ink-500"
                        : active
                          ? "cursor-pointer bg-brand-700 text-white"
                          : "cursor-pointer bg-ink-50 text-ink-700 hover:bg-brand-50 hover:text-brand-800"
                    }`}
                  >
                    <CatalogIcon name={tab.icon} className="h-4 w-4" />
                    {p.tabs[tab.key]}
                    {tab.soon ? <SoonMark /> : null}
                  </button>
                );
              })}
            </div>

            <div className="flex flex-wrap items-center gap-3">
              <form key={query.q ?? ""} role="search" onSubmit={search} className="flex w-full gap-2 md:w-auto md:min-w-72 md:flex-1">
                <label className="relative min-w-0 flex-1">
                  <span className="sr-only">{p.searchLabel}</span>
                  <Icon name="search" className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-ink-500" />
                  <input type="search" name="q" maxLength={100} defaultValue={query.q} placeholder={p.searchLabel} className={`${field} h-11 w-full text-ellipsis pl-9 pr-3 placeholder:text-ink-500`} />
                </label>
                <Button type="submit" className="h-11 cursor-pointer">{p.search}</Button>
              </form>
              <label className="flex min-w-0 flex-1 items-center gap-2 text-sm md:flex-none">
                <span className="text-ink-500 max-xl:sr-only">{p.sortLabel}</span>
                <select value={sort} onChange={(e) => update({ sort: e.target.value as SupplierSort })} className={`${field} h-11 min-w-0 flex-1 px-3`}>
                  {SUPPLIER_SORTS.map((s) => <option key={s} value={s}>{p.sort[s]}</option>)}
                </select>
              </label>
              <div role="group" aria-label={p.viewLabel} className="flex gap-1 rounded-xl bg-ink-50 p-1">
                {LAYOUTS.map((l) => {
                  const name = l.key === "grid" ? p.viewGrid : p.viewList;
                  return (
                    <button
                      key={l.key}
                      type="button"
                      aria-pressed={layout === l.key}
                      aria-label={name}
                      title={name}
                      onClick={() => navigate(query, l.key)}
                      className={`grid h-9 w-9 cursor-pointer place-items-center rounded-lg focus-visible:outline-2 focus-visible:outline-brand-600 ${
                        layout === l.key ? "bg-brand-700 text-white" : "text-ink-600 hover:bg-brand-50 hover:text-brand-800"
                      }`}
                    >
                      <CatalogIcon name={l.icon} />
                    </button>
                  );
                })}
              </div>
            </div>

            {chips.length > 0 ? (
              <div className="flex flex-wrap items-center gap-2">
                <ul aria-label={t.catalog.activeFilters} className="contents">
                  {chips.map((chip) => (
                    <li key={chip.key} className="max-w-full">
                      <button
                        type="button"
                        onClick={() => update(chip.clear)}
                        aria-label={format(t.catalog.removeFilter, { name: chip.label })}
                        className="flex max-w-full cursor-pointer items-center gap-1.5 rounded-full bg-brand-100 py-1 pl-3 pr-2 text-xs font-semibold text-brand-800 hover:bg-brand-200 focus-visible:outline-2 focus-visible:outline-brand-600"
                      >
                        <span className="truncate">{chip.label}</span>
                        <Icon name="close" className="h-3.5 w-3.5 shrink-0" />
                      </button>
                    </li>
                  ))}
                </ul>
                <button type="button" onClick={clear} className="cursor-pointer text-sm font-semibold text-brand-700 hover:underline">{t.catalog.clearAll}</button>
              </div>
            ) : null}
          </div>

          <p id="suppliers-found" aria-live="polite" className="text-sm text-ink-500">{data ? format(p.found, { count: data.total }) : t.common.loading}</p>

          {result.status === "error" ? (
            <ErrorState onRetry={result.retry} />
          ) : !data ? (
            <SupplierSkeletons layout={layout} label={t.common.loading} />
          ) : data.items.length === 0 ? (
            <EmptyState
              title={p.empty}
              text={clear ? p.emptyText : p.emptyAll}
              action={clear ? <Button variant="secondary" onClick={clear} className="cursor-pointer">{t.catalog.resetFilters}</Button> : undefined}
            />
          ) : (
            <div className={result.status === "loading" ? "opacity-60 transition-opacity" : ""} aria-busy={result.status === "loading"}>
              <SupplierGrid layout={layout}>
                {data.items.map((s) => (
                  <li key={s.id}><SupplierCard supplier={s} layout={layout} t={t} locale={locale} /></li>
                ))}
              </SupplierGrid>
              <Pagination page={data.page} totalPages={data.total_pages} onChange={(page) => update({ page })} />
              <p className="mt-4 text-xs text-ink-500">{p.verifiedNote}</p>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
