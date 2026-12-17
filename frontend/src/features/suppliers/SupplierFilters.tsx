"use client";

import { useState, type ReactNode } from "react";
import { format, pick } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import type { SupplierQuery } from "@/lib/suppliers";
import type { CategoryNode, SupplierFacets } from "@/types/api";
import { Icon } from "@/components/ui/Icon";
import { CatalogIcon } from "@/features/catalog/icons";

/** Categories shown before "show all". */
const SHORT = 6;

const toggled = (values: string[], v: string) => (values.includes(v) ? values.filter((x) => x !== v) : [...values, v]);

function Group({ title, children }: { title: string; children: ReactNode }) {
  return (
    <details open className="group border-t border-ink-100 py-3">
      <summary className="flex cursor-pointer list-none items-center justify-between rounded-lg px-1 py-1 text-sm font-bold text-ink-900 focus-visible:outline-2 focus-visible:outline-brand-600 [&::-webkit-details-marker]:hidden">
        {title}
        <Icon name="chevronDown" className="h-4 w-4 text-ink-500 transition-transform group-open:rotate-180 motion-reduce:transition-none" />
      </summary>
      <div className="mt-1.5">{children}</div>
    </details>
  );
}

function Check({ label, count, checked, onChange, children }: { label: string; count: number; checked: boolean; onChange: () => void; children?: ReactNode }) {
  return (
    <div className="flex items-center">
      <label className="flex min-w-0 flex-1 cursor-pointer items-center gap-2.5 rounded-lg px-1 py-1.5 text-sm text-ink-800 hover:bg-brand-50">
        <input type="checkbox" checked={checked} onChange={onChange} className="h-4 w-4 shrink-0 cursor-pointer accent-brand-700" />
        <span className="min-w-0 flex-1 wrap-anywhere">{label}</span>
        <span className="text-xs text-ink-500">{count}</span>
      </label>
      {children}
    </div>
  );
}

function Categories({ nodes, counts, chosen, onToggle }: { nodes: CategoryNode[]; counts: Map<string, number>; chosen: string[]; onToggle: (slug: string) => void }) {
  const { t, locale } = useI18n();
  const p = t.suppliersPage;
  const [all, setAll] = useState(false);
  const [opened, setOpened] = useState<string[]>([]);

  const holdsChosen = (n: CategoryNode): boolean => chosen.includes(n.slug) || n.children.some(holdsChosen);
  // Categories that have suppliers come first; the order is otherwise the catalogue's.
  const sorted = [...nodes].sort((a, b) => Number(counts.has(b.slug)) - Number(counts.has(a.slug)));
  const shown = all ? sorted : sorted.filter((n, i) => i < SHORT || holdsChosen(n));

  const item = (n: CategoryNode): ReactNode => {
    const name = pick(locale, n.name_kk, n.name_ru);
    const open = opened.includes(n.slug) || n.children.some(holdsChosen);
    return (
      <li key={n.id}>
        <Check label={name} count={counts.get(n.slug) ?? 0} checked={chosen.includes(n.slug)} onChange={() => onToggle(n.slug)}>
          {n.children.length > 0 ? (
            <button
              type="button"
              aria-expanded={open}
              aria-label={format(p.subcategories, { name })}
              onClick={() => setOpened((v) => toggled(v, n.slug))}
              className="grid h-8 w-8 shrink-0 cursor-pointer place-items-center rounded-lg text-ink-500 hover:bg-brand-50 focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              <Icon name="chevronDown" className={`h-4 w-4 ${open ? "rotate-180" : ""}`} />
            </button>
          ) : null}
        </Check>
        {open ? <ul className="pl-5">{n.children.map(item)}</ul> : null}
      </li>
    );
  };

  return (
    <>
      <ul className={all ? "max-h-96 overflow-y-auto" : ""}>{shown.map(item)}</ul>
      {nodes.length > SHORT ? (
        <button type="button" aria-expanded={all} onClick={() => setAll((v) => !v)} className="mt-1 cursor-pointer px-1 text-sm font-semibold text-brand-700 hover:underline">
          {all ? p.showLess : format(p.showAll, { count: nodes.length })}
        </button>
      ) : null}
    </>
  );
}

export function SupplierFilters({
  query,
  facets,
  categories,
  update,
  clear,
}: {
  query: SupplierQuery;
  facets: SupplierFacets | null;
  categories: CategoryNode[];
  update: (patch: Partial<SupplierQuery>) => void;
  /** Absent when nothing is chosen. */
  clear?: () => void;
}) {
  const { t, locale } = useI18n();
  const p = t.suppliersPage;
  const [open, setOpen] = useState(false);
  const chosenRegions = query.regions ?? [];
  const chosenCities = query.cities ?? [];
  const regions = facets?.regions ?? [];

  // One line per city, whatever regions its name occurs in.
  const citiesIn = (codes: string[]) => {
    const out = new Map<string, number>();
    for (const c of facets?.cities ?? []) {
      if (codes.length === 0 || codes.includes(c.region)) out.set(c.city, (out.get(c.city) ?? 0) + c.count);
    }
    return out;
  };
  const cities = citiesIn(chosenRegions);

  function toggleRegion(code: string) {
    const next = toggled(chosenRegions, code);
    const left = citiesIn(next);
    // A city outside the chosen regions would give an empty list.
    update({ regions: next, cities: chosenCities.filter((c) => left.has(c)) });
  }

  return (
    <div className="rounded-2xl border border-ink-200 bg-white px-4 py-3">
      <div className="flex items-center justify-between gap-2 lg:pb-3">
        <h2 className="text-base font-bold max-lg:hidden">
          <span className="flex items-center gap-2"><CatalogIcon name="filter" className="h-5 w-5 text-brand-700" />{p.filters}</span>
        </h2>
        <button
          type="button"
          aria-expanded={open}
          aria-controls="supplier-filters"
          onClick={() => setOpen((v) => !v)}
          className="flex h-10 flex-1 cursor-pointer items-center gap-2 text-base font-bold lg:hidden"
        >
          <CatalogIcon name="filter" className="h-5 w-5 text-brand-700" />
          {p.filters}
          <Icon name="chevronDown" className={`h-4 w-4 text-ink-500 ${open ? "rotate-180" : ""}`} />
        </button>
        {clear ? (
          <button type="button" onClick={clear} className="cursor-pointer text-sm font-semibold text-brand-700 hover:underline">{t.catalog.clearAll}</button>
        ) : null}
      </div>
      <div id="supplier-filters" className={open ? "" : "max-lg:hidden"}>
        <Group title={p.type}>
          {/* Nobody states or confirms the type of a company yet (A13): visibly disabled. */}
          <ul title={p.typeHint} className="space-y-0.5">
            {p.types.map((name) => (
              <li key={name}>
                <label className="flex cursor-not-allowed items-center gap-2.5 px-1 py-1.5 text-sm text-ink-500">
                  <input type="checkbox" disabled className="h-4 w-4 shrink-0" />
                  <span className="flex-1">{name}</span>
                  <SoonMark />
                </label>
              </li>
            ))}
          </ul>
        </Group>
        {categories.length > 0 ? (
          <Group title={p.category}>
            <Categories
              nodes={categories}
              counts={new Map(facets?.categories.map((c) => [c.slug, c.count]))}
              chosen={query.categories ?? []}
              onToggle={(slug) => update({ categories: toggled(query.categories ?? [], slug) })}
            />
          </Group>
        ) : null}
        <Group title={p.location}>
          {regions.length > 0 ? (
            <fieldset className="mb-2">
              <legend className="px-1 pb-1 text-xs font-medium text-ink-500">{p.region}</legend>
              <div className="max-h-56 overflow-y-auto">
                {regions.map((r) => (
                  <Check key={r.code} label={pick(locale, r.name_kk, r.name_ru)} count={r.count} checked={chosenRegions.includes(r.code)} onChange={() => toggleRegion(r.code)} />
                ))}
              </div>
            </fieldset>
          ) : null}
          {cities.size > 0 ? (
            <fieldset>
              <legend className="px-1 pb-1 text-xs font-medium text-ink-500">{p.city}</legend>
              <div className="max-h-56 overflow-y-auto">
                {[...cities].map(([city, count]) => (
                  <Check key={city} label={city} count={count} checked={chosenCities.includes(city)} onChange={() => update({ cities: toggled(chosenCities, city) })} />
                ))}
              </div>
            </fieldset>
          ) : regions.length === 0 ? <p className="px-1 text-sm text-ink-500">{p.noLocations}</p> : null}
        </Group>
      </div>
    </div>
  );
}

export function SoonMark() {
  const { t } = useI18n();
  return <span className="rounded-full bg-ink-100 px-1.5 py-0.5 text-[10px] font-bold uppercase text-ink-600">{t.common.soon}</span>;
}
