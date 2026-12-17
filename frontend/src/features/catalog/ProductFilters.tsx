"use client";

import { useRouter } from "next/navigation";
import { useRef, useState, type FormEvent } from "react";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { api, type ProductQuery } from "@/lib/api";
import { parseCode, parseTenge } from "@/lib/catalog";
import { useApiQuery } from "@/hooks/useApiQuery";
import type { CatalogBrand } from "@/types/api";
import { supplierName } from "@/lib/suppliers";
import { Icon } from "@/components/ui/Icon";
import { CatalogIcon } from "./icons";

type Update = (patch: Partial<ProductQuery>) => void;

// 16px on phones: iOS zooms the page into smaller inputs.
const field =
  "h-10 w-full min-w-0 rounded-xl border border-ink-200 bg-white px-3 text-base text-ink-900 placeholder:text-ink-500 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-200 md:text-sm";
const submit =
  "inline-flex h-10 shrink-0 cursor-pointer items-center justify-center gap-1.5 rounded-xl px-3 text-sm font-semibold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600";

const text = (e: FormEvent<HTMLFormElement>, name: string) => String(new FormData(e.currentTarget).get(name) ?? "");

/** Search by words and, separately, by a typed or scanned code. Uncontrolled: the URL is the state. */
export function ProductSearch({ query, update }: { query: ProductQuery; update: Update }) {
  const { t } = useI18n();
  const c = t.catalog;
  const router = useRouter();
  const [badCode, setBadCode] = useState(false);

  function findCode(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const raw = text(e, "code");
    const code = raw.trim() ? parseCode(raw, window.location.host) : { gtin: undefined };
    setBadCode(code === null);
    if (!code) return;
    if ("productId" in code) router.push(`/products/${code.productId}`);
    else update({ gtin: code.gtin });
  }

  return (
    <div className="grid gap-3 md:grid-cols-2">
      <form
        key={`q:${query.q ?? ""}`}
        role="search"
        className="flex gap-2"
        onSubmit={(e) => {
          e.preventDefault();
          update({ q: text(e, "q").trim() || undefined });
        }}
      >
        <label className="min-w-0 flex-1">
          <span className="sr-only">{c.search}</span>
          <input type="search" name="q" maxLength={100} defaultValue={query.q} placeholder={c.search} className={field} />
        </label>
        <button type="submit" className={`${submit} bg-brand-700 text-white hover:bg-brand-800`}>
          <Icon name="search" className="h-4 w-4" />
          <span className="sr-only sm:not-sr-only">{c.searchButton}</span>
        </button>
      </form>
      <form key={`code:${query.gtin ?? ""}`} onSubmit={findCode}>
        <div className="flex gap-2">
          <label className="min-w-0 flex-1">
            <span className="sr-only">{c.codeSearch}</span>
            <input
              name="code"
              maxLength={500}
              defaultValue={query.gtin}
              placeholder={c.codeSearch}
              title={c.codeHint}
              autoComplete="off"
              aria-invalid={badCode}
              aria-describedby={badCode ? "catalog-code-error" : undefined}
              className={field}
            />
          </label>
          <button type="submit" title={c.codeHint} className={`${submit} bg-brand-50 text-brand-800 ring-1 ring-brand-200 hover:bg-brand-100`}>
            <CatalogIcon name="barcode" />
            <span className="sr-only">{c.searchButton}</span>
          </button>
        </div>
        {badCode ? <p id="catalog-code-error" role="alert" className="mt-1 text-xs text-red-700">{c.codeInvalid}</p> : null}
      </form>
    </div>
  );
}

function PriceFilter({ query, update }: { query: ProductQuery; update: Update }) {
  const { t } = useI18n();
  const c = t.catalog;
  const [invalid, setInvalid] = useState(false);
  const tenge = (tiyn?: number) => (tiyn ? String(Math.trunc(tiyn / 100)) : "");

  function apply(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const min = parseTenge(text(e, "min"));
    const max = parseTenge(text(e, "max"));
    const bad = min === null || max === null || (min !== undefined && max !== undefined && min > max);
    setInvalid(bad);
    if (!bad) update({ priceMin: min, priceMax: max });
  }

  return (
    <form key={`${query.priceMin}-${query.priceMax}`} onSubmit={apply}>
      <fieldset>
        <legend className="mb-1 text-xs font-medium text-ink-600">{c.price}</legend>
        <div className="flex gap-2">
          <input name="min" inputMode="numeric" aria-label={`${c.price}: ${c.priceFrom}`} placeholder={c.priceFrom} defaultValue={tenge(query.priceMin)} aria-invalid={invalid} className={field} />
          <input name="max" inputMode="numeric" aria-label={`${c.price}: ${c.priceTo}`} placeholder={c.priceTo} defaultValue={tenge(query.priceMax)} aria-invalid={invalid} className={field} />
          <button type="submit" aria-label={c.priceApply} title={c.priceApply} className={`${submit} bg-brand-50 text-brand-800 ring-1 ring-brand-200 hover:bg-brand-100`}>
            <Icon name="check" className="h-4 w-4" />
          </button>
        </div>
        {invalid ? <p role="alert" className="mt-1 text-xs text-red-700">{c.priceInvalid}</p> : null}
      </fieldset>
    </form>
  );
}

/** Verified public suppliers, searched on the server. */
function SupplierList({ onPick }: { onPick: (id: number | undefined) => void }) {
  const { t } = useI18n();
  const c = t.catalog;
  const [q, setQ] = useState("");
  const found = useApiQuery(`catalog-suppliers:${q.trim()}`, (signal) => api.suppliers({ q: q.trim(), sort: "name" }, signal));
  const option = "w-full cursor-pointer rounded-lg px-3 py-2 text-left text-sm text-ink-800 hover:bg-brand-50 focus-visible:outline-2 focus-visible:outline-brand-600";

  return (
    <div
      // Safari does not focus a pressed button: keep the focus in the field, or the list closes before the click.
      onMouseDown={(e) => !(e.target instanceof HTMLInputElement) && e.preventDefault()}
      className="absolute inset-x-0 top-full z-20 mt-1 rounded-2xl bg-white p-2 shadow-lg ring-1 ring-ink-200"
    >
      <input
        type="search"
        autoFocus
        value={q}
        maxLength={100}
        onChange={(e) => setQ(e.target.value)}
        aria-label={c.supplierSearch}
        placeholder={c.supplierSearch}
        className={field}
      />
      <ul className="mt-1 max-h-60 overflow-y-auto">
        <li><button type="button" className={option} onClick={() => onPick(undefined)}>{c.anySupplier}</button></li>
        {found.data?.items.map((s) => (
          <li key={s.id}>
            <button type="button" className={option} onClick={() => onPick(s.id)}>
              <span className="font-medium wrap-anywhere">{supplierName(s)}</span>
              {s.city ? <span className="text-ink-500"> · {s.city}</span> : null}
            </button>
          </li>
        ))}
      </ul>
      <div className="px-3 py-1 text-xs text-ink-500" aria-live="polite">
        {found.status === "error" ? (
          <button type="button" onClick={found.retry} className="cursor-pointer font-semibold text-brand-700 hover:underline">
            {t.common.errorTitle} {t.common.retry}
          </button>
        ) : !found.data ? t.common.loading
          : found.data.total === 0 ? c.suppliersEmpty
          : found.data.total_pages > 1 ? format(c.suppliersMore, { count: found.data.items.length }) : null}
      </div>
    </div>
  );
}

function SupplierFilter({ id, name, onPick }: { id?: number; name?: string; onPick: (id: number | undefined) => void }) {
  const { t } = useI18n();
  const c = t.catalog;
  const [open, setOpen] = useState(false);
  const button = useRef<HTMLButtonElement>(null);

  return (
    <div
      className="relative"
      onBlur={(e) => !e.currentTarget.contains(e.relatedTarget) && setOpen(false)}
      onKeyDown={(e) => {
        if (e.key !== "Escape") return;
        setOpen(false);
        button.current?.focus();
      }}
    >
      <p id="catalog-supplier" className="mb-1 text-xs font-medium text-ink-600">{c.supplier}</p>
      <button
        ref={button}
        type="button"
        aria-expanded={open}
        aria-labelledby="catalog-supplier catalog-supplier-value"
        onClick={() => setOpen((v) => !v)}
        className={`${field} flex cursor-pointer items-center justify-between gap-2 text-left`}
      >
        <span id="catalog-supplier-value" className="truncate">{id ? (name ?? `#${id}`) : c.anySupplier}</span>
        <Icon name="chevronDown" className="h-4 w-4 shrink-0 text-ink-500" />
      </button>
      {open ? (
        <SupplierList
          onPick={(next) => {
            setOpen(false);
            button.current?.focus();
            onPick(next);
          }}
        />
      ) : null}
    </div>
  );
}

/** Price, brand, supplier and stock; folded behind a button on small screens. */
export function ProductFilters({
  query,
  brands,
  supplierName,
  update,
}: {
  query: ProductQuery;
  brands: CatalogBrand[];
  supplierName?: string;
  update: Update;
}) {
  const { t } = useI18n();
  const c = t.catalog;
  const [open, setOpen] = useState(false);
  const byName = [...brands].sort((a, b) => a.name.localeCompare(b.name));

  return (
    <div>
      <button
        type="button"
        aria-expanded={open}
        aria-controls="catalog-filters"
        onClick={() => setOpen((v) => !v)}
        className={`${submit} w-full bg-brand-50 text-brand-800 ring-1 ring-brand-200 md:hidden`}
      >
        <CatalogIcon name="filter" />
        {c.filters}
      </button>
      <div id="catalog-filters" className={`${open ? "mt-3 grid" : "hidden"} gap-3 md:mt-0 md:grid md:grid-cols-2 xl:grid-cols-4`}>
        <PriceFilter query={query} update={update} />
        <label className="block">
          <span className="mb-1 block text-xs font-medium text-ink-600">{c.brand}</span>
          <select value={query.brand ?? ""} onChange={(e) => update({ brand: Number(e.target.value) || undefined })} className={field}>
            <option value="">{c.anyBrand}</option>
            {query.brand && !brands.some((b) => b.id === query.brand) ? <option value={query.brand}>#{query.brand}</option> : null}
            {byName.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}
          </select>
        </label>
        <SupplierFilter id={query.supplier} name={supplierName} onPick={(supplier) => update({ supplier })} />
        <label className="flex h-10 cursor-pointer items-center gap-2 self-end text-sm text-ink-800">
          <input
            type="checkbox"
            checked={!!query.inStock}
            onChange={(e) => update({ inStock: e.target.checked || undefined })}
            className="h-5 w-5 cursor-pointer accent-brand-700"
          />
          {c.inStock}
        </label>
      </div>
    </div>
  );
}
