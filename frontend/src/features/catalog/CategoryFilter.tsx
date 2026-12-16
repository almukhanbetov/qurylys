"use client";

import { useState, type CSSProperties } from "react";
import { useI18n } from "@/lib/i18n/client";
import { pick } from "@/lib/i18n";
import type { CategoryNode } from "@/types/api";
import { Icon } from "@/components/ui/Icon";
import { CatalogIcon, type CatalogIconName } from "./icons";

/** Slugs on the path from the root to the active category, inclusive. */
function activePath(nodes: CategoryNode[], active?: string): string[] {
  for (const n of nodes) {
    if (n.slug === active) return [n.slug];
    const rest = activePath(n.children, active);
    if (rest.length > 0) return [n.slug, ...rest];
  }
  return [];
}

/** Categories whose name contains the text, in either language, with the path to them. */
function matching(nodes: CategoryNode[], needle: string): CategoryNode[] {
  return nodes.flatMap((n) => {
    const children = matching(n.children, needle);
    const own = n.name_kk.toLowerCase().includes(needle) || n.name_ru.toLowerCase().includes(needle);
    return own || children.length > 0 ? [{ ...n, children }] : [];
  });
}

/**
 * Category tree filter. Selecting a parent also includes all its subcategories (server-side).
 * Desktop with a mouse: subcategories fly out on hover or keyboard focus (pure CSS, no delay;
 * the flyout is a child of its <li>, so it stays open while the cursor is inside it).
 * Touch and small screens: a tap selects the category and opens its subcategories inline.
 * While searching, the found part of the tree is always shown inline and open.
 */
export function CategoryFilter({
  categories,
  icons,
  active,
  onSelect,
}: {
  categories: CategoryNode[];
  icons: Map<string, CatalogIconName>;
  active?: string;
  onSelect: (slug: string | undefined) => void;
}) {
  const { t, locale } = useI18n();

  const path = activePath(categories, active);
  const [opened, setOpened] = useState(() => new Set(path));
  const [search, setSearch] = useState("");
  const needle = search.trim().toLowerCase();
  const found = needle ? matching(categories, needle) : categories;

  function select(n: CategoryNode) {
    const next = new Set(opened);
    // A second tap on the selected category collapses it.
    if (active === n.slug && next.has(n.slug)) next.delete(n.slug);
    else next.add(n.slug);
    setOpened(next);
    onSelect(n.slug);
  }

  const item = (n: CategoryNode) => (
    <li
      key={n.id}
      className={needle ? "" : "lg:any-pointer-fine:relative lg:any-pointer-fine:[&:has(:focus-visible)>ul]:block lg:any-pointer-fine:[&:hover>ul]:block"}
    >
      <button
        type="button"
        onClick={() => select(n)}
        aria-current={active === n.slug ? "true" : undefined}
        style={{ "--indent": `${0.75 + n.depth * 0.9}rem` } as CSSProperties}
        className={`flex w-full cursor-pointer items-center justify-between gap-2 rounded-lg py-1.5 pl-(--indent) pr-2 text-left text-sm transition-colors ${needle ? "" : "lg:any-pointer-fine:pl-3"} ${
          active === n.slug
            ? "bg-brand-100 font-semibold text-brand-900"
            : // The closed menu still shows which branch is selected.
              path.includes(n.slug)
              ? "bg-brand-50 text-brand-800"
              : "text-ink-700 hover:bg-brand-50 hover:text-brand-800"
        } ${n.depth === 0 ? "font-medium" : ""}`}
      >
        <CatalogIcon name={icons.get(n.slug) ?? "box"} className="h-5 w-5 text-brand-700" />
        <span className="min-w-0 flex-1 wrap-anywhere">{pick(locale, n.name_kk, n.name_ru)}</span>
        <span className={`text-xs ${active === n.slug ? "text-brand-800" : "text-ink-500"}`}>{n.product_count}</span>
      </button>
      {n.children.length > 0 ? (
        <ul
          className={needle ? "mt-0.5 space-y-0.5" : `mt-0.5 space-y-0.5 lg:any-pointer-fine:absolute lg:any-pointer-fine:left-full lg:any-pointer-fine:top-0 lg:any-pointer-fine:z-10 lg:any-pointer-fine:mt-0 lg:any-pointer-fine:hidden lg:any-pointer-fine:w-64 lg:any-pointer-fine:rounded-2xl lg:any-pointer-fine:bg-white lg:any-pointer-fine:p-3 lg:any-pointer-fine:shadow-lg lg:any-pointer-fine:ring-1 lg:any-pointer-fine:ring-ink-100 ${
            opened.has(n.slug) ? "" : "hidden"
          }`}
        >
          {n.children.map(item)}
        </ul>
      ) : null}
    </li>
  );

  return (
    <div className="rounded-2xl bg-white p-3 ring-1 ring-ink-100">
      <p className="px-2 pb-2 pt-1 text-xs font-bold uppercase tracking-wide text-ink-500">{t.catalog.filterCategory}</p>
      <label className="relative mb-2 block">
        <span className="sr-only">{t.catalog.categorySearch}</span>
        <Icon name="search" className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-ink-500" />
        <input
          type="search"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          placeholder={t.catalog.categorySearch}
          maxLength={100}
          className="h-10 w-full rounded-xl border border-ink-200 bg-white pl-9 pr-3 text-base text-ink-900 placeholder:text-ink-500 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-200 md:text-sm"
        />
      </label>
      <ul className={`max-h-[50vh] space-y-0.5 overflow-y-auto ${needle ? "lg:max-h-[60vh]" : "lg:max-h-none lg:any-pointer-fine:overflow-visible"}`}>
        <li>
          <button
            type="button"
            onClick={() => onSelect(undefined)}
            aria-current={!active ? "true" : undefined}
            className={`w-full cursor-pointer rounded-lg px-3 py-1.5 text-left text-sm font-medium ${
              !active ? "bg-brand-100 font-semibold text-brand-900" : "text-ink-700 hover:bg-brand-50"
            }`}
          >
            {t.catalog.allCategories}
          </button>
        </li>
        {found.map(item)}
        {found.length === 0 ? <li className="px-3 py-2 text-sm text-ink-500">{t.catalog.categoryNotFound}</li> : null}
      </ul>
    </div>
  );
}
