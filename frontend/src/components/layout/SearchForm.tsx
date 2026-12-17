"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { api } from "@/lib/api";
import { parseCode } from "@/lib/catalog";
import { supplierName } from "@/lib/suppliers";
import { format, pick } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { useApiQuery } from "@/hooks/useApiQuery";
import { Icon } from "@/components/ui/Icon";

const MIN_QUERY = 2;
const PER_GROUP = 4;

/**
 * Site search. A plain GET form to /catalog?q=…, so it works even before
 * JavaScript loads. With JavaScript it suggests products, brands and suppliers,
 * and reads a typed or scanned barcode or QR code like the catalogue does.
 */
export function SearchForm() {
  const { t } = useI18n();
  const h = t.header;
  const router = useRouter();
  const box = useRef<HTMLDivElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const [code, setCode] = useState(false);
  const [badCode, setBadCode] = useState(false);
  const [open, setOpen] = useState(false);
  const [value, setValue] = useState("");
  const [query, setQuery] = useState("");

  useEffect(() => {
    const id = setTimeout(() => setQuery(value.trim()), 250);
    return () => clearTimeout(id);
  }, [value]);

  const close = () => setOpen(false);

  function toggleCode(next: boolean) {
    setCode(next);
    setBadCode(false);
    setValue("");
    close();
    input.current?.focus();
  }

  function submit(e: FormEvent) {
    e.preventDefault();
    const raw = value.trim();
    if (!code) {
      close();
      router.push(raw ? `/catalog?${new URLSearchParams({ q: raw })}` : "/catalog");
      return;
    }
    if (!raw) return;
    const found = parseCode(raw, window.location.host);
    setBadCode(found === null);
    if (!found) return;
    router.push("productId" in found ? `/products/${found.productId}` : `/catalog?gtin=${found.gtin}`);
    setValue("");
    setCode(false);
  }

  const placeholder = code ? h.codePlaceholder : h.searchPlaceholder;
  const tool = (pressed: boolean) =>
    `grid h-9 w-9 shrink-0 cursor-pointer place-items-center rounded-lg focus-visible:outline-2 focus-visible:outline-brand-600 ${
      pressed ? "bg-brand-100 text-brand-800" : "text-ink-500 hover:bg-ink-50 hover:text-brand-800"
    }`;

  return (
    <div
      ref={box}
      className="relative"
      onKeyDown={(e) => {
        if (e.key === "Escape") close();
      }}
      onBlur={(e) => {
        if (!e.currentTarget.contains(e.relatedTarget)) close();
      }}
    >
      <form
        action="/catalog"
        method="get"
        role="search"
        onSubmit={submit}
        className="flex h-11 w-full items-center rounded-xl bg-white p-1 focus-within:ring-2 focus-within:ring-accent-400"
      >
        <label className="h-full min-w-0 flex-1">
          <span className="sr-only">{placeholder}</span>
          {/* 16px on phones: iOS zooms the page into smaller inputs. */}
          <input
            ref={input}
            type="search"
            name="q"
            maxLength={code ? 300 : 100}
            autoComplete="off"
            placeholder={placeholder}
            value={value}
            aria-invalid={badCode}
            aria-describedby={badCode ? "header-code-error" : undefined}
            onChange={(e) => {
              setValue(e.target.value);
              setBadCode(false);
              setOpen(true);
            }}
            onFocus={() => setOpen(true)}
            className="h-full w-full text-ellipsis bg-transparent px-3 text-base text-ink-900 placeholder:text-ink-500 focus:outline-none md:text-sm"
          />
        </label>
        {/* Both read the same field: a USB scanner types the code and presses Enter. */}
        <button type="button" aria-pressed={code} title={code ? h.textSearch : h.barcode} aria-label={h.barcode} onClick={() => toggleCode(!code)} className={tool(code)}>
          <Icon name="barcode" className="h-5 w-5" />
        </button>
        <button type="button" aria-pressed={code} title={code ? h.textSearch : h.qr} aria-label={h.qr} onClick={() => toggleCode(!code)} className={`${tool(code)} mr-1 max-lg:hidden`}>
          <Icon name="qr" className="h-5 w-5" />
        </button>
        <button
          type="submit"
          className="flex h-full shrink-0 cursor-pointer items-center gap-2 rounded-lg bg-brand-700 px-3 text-sm font-semibold text-white hover:bg-brand-800 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 lg:px-4"
        >
          <Icon name="search" className="h-5 w-5 lg:h-4 lg:w-4" />
          <span className="sr-only lg:not-sr-only">{h.searchButton}</span>
        </button>
      </form>
      {badCode ? (
        <p id="header-code-error" role="alert" className="absolute inset-x-0 top-full z-40 mt-1 rounded-xl border border-red-100 bg-white px-4 py-3 text-sm text-red-700 shadow-lg">
          {t.catalog.codeInvalid}
        </p>
      ) : null}
      {open && !code && query.length >= MIN_QUERY && value.trim().length >= MIN_QUERY ? <Suggestions query={query} onPick={close} /> : null}
    </div>
  );
}

function Suggestions({ query, onPick }: { query: string; onPick: () => void }) {
  const { t, locale } = useI18n();
  const h = t.header;
  // A failed group is left out; the search itself still works.
  const found = useApiQuery(`header-search:${query}`, async (signal) => {
    const [products, brands, suppliers] = await Promise.allSettled([
      api.products({ q: query, pageSize: PER_GROUP }, signal),
      api.brands(query, 1, signal),
      api.suppliers({ q: query }, signal),
    ]);
    // A cancelled request must not look like "nothing found".
    signal.throwIfAborted();
    return {
      products: products.status === "fulfilled" ? products.value.items : [],
      brands: brands.status === "fulfilled" ? brands.value.items.slice(0, PER_GROUP) : [],
      suppliers: suppliers.status === "fulfilled" ? suppliers.value.items.slice(0, PER_GROUP) : [],
    };
  });
  const d = found.data;
  if (!d) return null;

  const row = (href: string, key: string, children: ReactNode) => (
    <li key={key}>
      <Link href={href} onClick={onPick} className="block truncate rounded-lg px-3 py-2 text-sm text-ink-900 hover:bg-brand-50 focus-visible:outline-2 focus-visible:outline-brand-600">
        {children}
      </Link>
    </li>
  );
  const group = (title: string, rows: ReactNode[]) =>
    rows.length > 0 ? (
      <div>
        <p className="px-3 pt-2 pb-1 text-xs font-semibold text-ink-500">{title}</p>
        <ul>{rows}</ul>
      </div>
    ) : null;
  const empty = d.products.length + d.brands.length + d.suppliers.length === 0;

  return (
    <div className="absolute inset-x-0 top-full z-40 mt-1 max-h-[70vh] overflow-y-auto rounded-xl border border-ink-100 bg-white p-1.5 shadow-lg">
      {empty ? <p className="px-3 py-2 text-sm text-ink-600">{h.suggestEmpty}</p> : null}
      {group(h.suggestProducts, d.products.map((p) => row(`/products/${p.id}`, `p${p.id}`, (
        <>
          {pick(locale, p.name_kk, p.name_ru)}
          {p.is_demo ? <span className="ml-2 text-xs text-amber-900">{t.common.demo}</span> : null}
        </>
      ))))}
      {group(h.suggestBrands, d.brands.map((b) => row(`/brands/${b.id}`, `b${b.id}`, b.name)))}
      {group(h.suggestSuppliers, d.suppliers.map((s) => row(`/suppliers/${s.id}`, `s${s.id}`, s.city ? `${supplierName(s)} · ${s.city}` : supplierName(s))))}
      {empty ? null : (
        <Link
          href={`/catalog?${new URLSearchParams({ q: query })}`}
          onClick={onPick}
          className="mt-1 block truncate rounded-lg border-t border-ink-100 px-3 py-2.5 text-sm font-semibold text-brand-700 hover:bg-brand-50 focus-visible:outline-2 focus-visible:outline-brand-600"
        >
          {format(h.suggestAll, { q: query })}
        </Link>
      )}
    </div>
  );
}
