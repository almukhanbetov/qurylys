import Link from "next/link";

export type FilterOption = { value: string; label: string; count?: number };

/**
 * Filter of a cabinet list kept in the address (?param=value), so menu items
 * and dashboard cards can link to it and the back button works.
 */
export function FilterTabs({
  label,
  base,
  param,
  current,
  options,
  keep = {},
}: {
  label: string;
  base: string;
  param: string;
  current: string;
  options: FilterOption[];
  /** Other parameters to keep, e.g. the search text. */
  keep?: Record<string, string>;
}) {
  return (
    <nav aria-label={label} className="-mx-1 overflow-x-auto pb-1">
      <ul className="flex min-w-max gap-1 px-1">
        {options.map((o) => {
          const q = new URLSearchParams({ ...keep, ...(o.value ? { [param]: o.value } : {}) });
          for (const [k, v] of [...q.entries()]) if (!v) q.delete(k);
          const href = q.size ? `${base}?${q}` : base;
          const active = o.value === current;
          return (
            <li key={o.value || "all"}>
              <Link
                href={href}
                aria-current={active ? "page" : undefined}
                className={`inline-flex min-h-10 items-center gap-2 rounded-xl px-3 text-sm font-semibold transition-colors ${
                  active ? "bg-brand-700 text-white" : "bg-white text-ink-700 ring-1 ring-ink-200 hover:bg-ink-50"
                }`}
              >
                {o.label}
                {o.count === undefined ? null : (
                  <span className={`rounded-full px-2 text-xs ${active ? "bg-white/20" : "bg-ink-100 text-ink-600"}`}>{o.count}</span>
                )}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}
