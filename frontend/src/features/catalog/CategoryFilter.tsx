"use client";

import { useLayoutEffect, useRef, useState, type CSSProperties, type ReactNode } from "react";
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

/** Below the sticky header and above the bottom edge of the window. */
const FLYOUT_TOP = 120;
const FLYOUT_GAP = 8;

const scrollbar = "[scrollbar-color:var(--color-brand-300)_transparent] [scrollbar-width:thin]";

/**
 * Subcategories of one category. Inline it is a plain nested list. As a flyout
 * it is fixed to the window, because the scrolling list would cut it off, and
 * is kept beside its category while anything scrolls.
 */
function Subcategories({ flyout, className, children }: { flyout: boolean; className: string; children: ReactNode }) {
  const ref = useRef<HTMLUListElement>(null);

  useLayoutEffect(() => {
    const ul = ref.current;
    const row = ul?.parentElement;
    const list = row?.parentElement;
    if (!flyout || !ul || !row || !list) return;
    const place = () => {
      const lowest = window.innerHeight - FLYOUT_GAP - ul.offsetHeight;
      ul.style.top = `${Math.max(FLYOUT_TOP, Math.min(row.getBoundingClientRect().top, lowest))}px`;
      // Beside the whole list, so that its scrollbar stays free.
      ul.style.left = `${list.getBoundingClientRect().right}px`;
    };
    place();
    window.addEventListener("scroll", place, { capture: true, passive: true });
    window.addEventListener("resize", place);
    return () => {
      window.removeEventListener("scroll", place, { capture: true });
      window.removeEventListener("resize", place);
    };
  }, [flyout]);

  return <ul ref={ref} className={className}>{children}</ul>;
}

/**
 * Category tree filter. Selecting a parent also includes all its subcategories (server-side).
 * The title, the search and "all categories" stay in place; only the tree scrolls, and on
 * desktop the panel is never taller than the window.
 * Desktop with a mouse: subcategories fly out on hover or keyboard focus, no delay.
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
  // Slugs from the root to the category whose flyout is open.
  const [flyout, setFlyout] = useState<string[]>([]);
  const found = needle ? matching(categories, needle) : categories;

  function select(n: CategoryNode) {
    const next = new Set(opened);
    // A second tap on the selected category collapses it.
    if (active === n.slug && next.has(n.slug)) next.delete(n.slug);
    else next.add(n.slug);
    setOpened(next);
    onSelect(n.slug);
  }

  const item = (n: CategoryNode, parents: string[]) => {
    const own = [...parents, n.slug];
    const flown = !needle && flyout[n.depth] === n.slug;
    // The innermost category under the cursor decides.
    const show = () => flyout.join() !== own.join() && setFlyout(own);
    return (
      <li
        key={n.id}
        onMouseMove={(e) => {
          e.stopPropagation();
          show();
        }}
        onFocus={(e) => {
          e.stopPropagation();
          if (e.target.matches(":focus-visible")) show();
        }}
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
          <Subcategories
            flyout={flown}
            className={needle ? "mt-0.5 space-y-0.5" : `mt-0.5 space-y-0.5 lg:any-pointer-fine:fixed lg:any-pointer-fine:z-10 lg:any-pointer-fine:mt-0 lg:any-pointer-fine:max-h-[calc(100dvh-8rem)] lg:any-pointer-fine:w-64 lg:any-pointer-fine:overflow-y-auto lg:any-pointer-fine:overscroll-contain lg:any-pointer-fine:rounded-2xl lg:any-pointer-fine:bg-white lg:any-pointer-fine:p-3 lg:any-pointer-fine:shadow-lg lg:any-pointer-fine:ring-1 lg:any-pointer-fine:ring-ink-100 ${scrollbar} ${
              opened.has(n.slug) ? "" : "hidden"
            } ${flown ? "lg:any-pointer-fine:block" : "lg:any-pointer-fine:hidden"}`}
          >
            {n.children.map((c) => item(c, own))}
          </Subcategories>
        ) : null}
      </li>
    );
  };

  return (
    <div className="flex flex-col rounded-2xl bg-white p-3 ring-1 ring-ink-100 lg:max-h-[calc(100dvh-9rem)] lg:min-h-64">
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
      <button
        type="button"
        onClick={() => onSelect(undefined)}
        aria-current={!active ? "true" : undefined}
        className={`mb-0.5 w-full shrink-0 cursor-pointer rounded-lg px-3 py-1.5 text-left text-sm font-medium ${
          !active ? "bg-brand-100 font-semibold text-brand-900" : "text-ink-700 hover:bg-brand-50"
        }`}
      >
        {t.catalog.allCategories}
      </button>
      <ul
        onMouseLeave={() => setFlyout([])}
        onBlur={(e) => !e.currentTarget.contains(e.relatedTarget) && setFlyout([])}
        className={`max-h-[50vh] min-h-0 space-y-0.5 overflow-x-hidden overflow-y-auto lg:max-h-none lg:overscroll-contain ${scrollbar}`}
      >
        {found.map((n) => item(n, []))}
        {found.length === 0 ? <li className="px-3 py-2 text-sm text-ink-500">{t.catalog.categoryNotFound}</li> : null}
      </ul>
    </div>
  );
}
