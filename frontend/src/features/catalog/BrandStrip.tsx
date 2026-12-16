"use client";

import { useEffect, useRef, useState } from "react";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { api } from "@/lib/api";
import type { QueryResult } from "@/hooks/useApiQuery";
import type { CatalogBrand } from "@/types/api";
import { Icon } from "@/components/ui/Icon";
import { Skeleton } from "@/components/ui/Skeleton";
import { ErrorState } from "@/components/ui/StateMessage";

/** The brand's logo, or its name when there is none or the file fails to load. */
export function BrandMark({ brand, className }: { brand: CatalogBrand; className: string }) {
  const [failed, setFailed] = useState(false);
  if (!brand.logo || failed) {
    return <span className="line-clamp-2 text-center text-sm font-bold text-ink-700 wrap-anywhere">{brand.name}</span>;
  }
  return (
    // Served by the API with its own cache headers; next/image would only add a second copy.
    // eslint-disable-next-line @next/next/no-img-element
    <img src={api.brandLogoUrl(brand.id, brand.logo)} alt={brand.name} loading="lazy" onError={() => setFailed(true)} className={`object-contain ${className}`} />
  );
}

/** Published brands above the products: search, scrolling with arrows, full list. */
export function BrandStrip({
  brands,
  active,
  onSelect,
}: {
  brands: QueryResult<CatalogBrand[]>;
  active?: number;
  onSelect: (id: number | undefined) => void;
}) {
  const { t } = useI18n();
  const c = t.catalog;
  const [search, setSearch] = useState("");
  const [expanded, setExpanded] = useState(false);
  const [edges, setEdges] = useState({ left: false, right: false });
  const list = useRef<HTMLUListElement>(null);

  const all = brands.data ?? [];
  const needle = search.trim().toLowerCase();
  const shown = needle ? all.filter((b) => b.name.toLowerCase().includes(needle)) : all;
  const selected = all.find((b) => b.id === active);

  function measure() {
    const el = list.current;
    if (!el) return;
    const left = el.scrollLeft > 1;
    const right = el.scrollLeft + el.clientWidth < el.scrollWidth - 1;
    setEdges((prev) => (prev.left === left && prev.right === right ? prev : { left, right }));
  }
  // The arrows follow the width of the page and the number of found brands.
  useEffect(() => {
    const el = list.current;
    if (!el) return;
    const observer = new ResizeObserver(measure);
    observer.observe(el);
    return () => observer.disconnect();
  }, [shown.length, expanded]);

  const scroll = (direction: 1 | -1) =>
    list.current?.scrollBy({ left: direction * list.current.clientWidth * 0.8, behavior: "smooth" });

  const arrow =
    "hidden h-10 w-10 shrink-0 cursor-pointer place-items-center self-center rounded-full bg-white text-brand-800 ring-1 ring-ink-200 transition-colors hover:bg-brand-50 focus-visible:outline-2 focus-visible:outline-brand-600 disabled:cursor-not-allowed disabled:text-ink-300 disabled:hover:bg-white sm:grid";

  return (
    <section aria-labelledby="catalog-brands" className="rounded-2xl border border-ink-200 bg-white p-4">
      <div className="flex flex-wrap items-center gap-x-4 gap-y-3">
        <h2 id="catalog-brands" className="flex items-center gap-2 text-lg font-bold">
          {c.brandsTitle}
          {brands.data ? (
            <span className="rounded-full bg-brand-100 px-2.5 py-0.5 text-xs font-semibold text-brand-800">{all.length}</span>
          ) : null}
        </h2>
        <label className="relative order-last w-full sm:order-none sm:ml-auto sm:w-60">
          <span className="sr-only">{c.brandSearch}</span>
          <Icon name="search" className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-ink-500" />
          <input
            type="search"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder={c.brandSearch}
            maxLength={100}
            className="h-10 w-full rounded-xl border border-ink-200 bg-white pl-9 pr-3 text-base text-ink-900 placeholder:text-ink-500 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-200 md:text-sm"
          />
        </label>
        {active ? (
          <button type="button" onClick={() => onSelect(undefined)} className="cursor-pointer text-sm font-semibold text-brand-700 hover:underline">
            {c.brandReset}
          </button>
        ) : null}
        {all.length > 0 ? (
          <button
            type="button"
            onClick={() => setExpanded((v) => !v)}
            aria-expanded={expanded}
            aria-controls="catalog-brand-list"
            className="ml-auto flex cursor-pointer items-center gap-1 text-sm font-semibold text-brand-700 hover:underline sm:ml-0"
          >
            {expanded ? c.brandsCollapse : c.brandsAll}
            <Icon name={expanded ? "chevronDown" : "chevronRight"} className={`h-4 w-4 ${expanded ? "rotate-180" : ""}`} />
          </button>
        ) : null}
      </div>

      <div className="mt-3">
        {brands.status === "error" ? (
          <ErrorState onRetry={brands.retry} />
        ) : !brands.data ? (
          <div role="status" className="flex gap-3 overflow-hidden">
            <span className="sr-only">{t.common.loading}</span>
            {Array.from({ length: 8 }, (_, i) => (
              <Skeleton key={i} className="h-28 w-32 shrink-0" />
            ))}
          </div>
        ) : shown.length === 0 ? (
          <p className="py-8 text-center text-sm text-ink-500">{all.length === 0 ? c.brandsEmpty : c.brandNotFound}</p>
        ) : (
          <div className="flex gap-2">
            {expanded ? null : (
              <button type="button" aria-label={c.scrollLeft} disabled={!edges.left} onClick={() => scroll(-1)} className={arrow}>
                <Icon name="chevronLeft" />
              </button>
            )}
            <ul
              id="catalog-brand-list"
              ref={list}
              onScroll={measure}
              className={
                expanded
                  ? "grid max-h-[26rem] flex-1 grid-cols-[repeat(auto-fill,minmax(8rem,1fr))] gap-3 overflow-y-auto p-1"
                  : "flex min-w-0 flex-1 snap-x scroll-px-1 gap-3 overflow-x-auto p-1 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
              }
            >
              {shown.map((b) => (
                <li key={b.id} className={expanded ? "" : "w-32 shrink-0 snap-start"}>
                  <button
                    type="button"
                    // A second press clears the choice.
                    onClick={() => onSelect(b.id === active ? undefined : b.id)}
                    aria-pressed={b.id === active}
                    title={b.name}
                    className={`flex h-28 w-full cursor-pointer flex-col items-center justify-center gap-1.5 rounded-xl border bg-white px-2 py-2 transition-colors focus-visible:outline-2 focus-visible:outline-brand-600 ${
                      b.id === active ? "border-brand-700 ring-2 ring-brand-200" : "border-ink-200 hover:border-brand-500"
                    }`}
                  >
                    <BrandMark brand={b} className="h-12 w-full" />
                    {b.logo ? <span className="w-full truncate text-center text-xs text-ink-600" aria-hidden>{b.name}</span> : null}
                    {b.product_count > 0 ? (
                      <span className="text-[11px] leading-none text-ink-500">{format(c.brandProducts, { count: b.product_count })}</span>
                    ) : null}
                  </button>
                </li>
              ))}
            </ul>
            {expanded ? null : (
              <button type="button" aria-label={c.scrollRight} disabled={!edges.right} onClick={() => scroll(1)} className={arrow}>
                <Icon name="chevronRight" />
              </button>
            )}
          </div>
        )}
      </div>
      {selected ? <p className="sr-only" aria-live="polite">{format(c.brandFilter, { name: selected.name })}</p> : null}
    </section>
  );
}
