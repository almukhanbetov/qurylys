"use client";

import { useState, type FormEvent } from "react";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import { activeCount, chosenValues, decimal, setBool, setRange, toggleValue, type Attrs } from "@/lib/facets";
import type { Facet, Facets } from "@/types/api";
import type { QueryResult } from "@/hooks/useApiQuery";
import { Icon } from "@/components/ui/Icon";
import { CatalogIcon } from "./icons";

type Change = (attrs: Attrs) => void;

/** Values shown before "show more" (KASPIGOODS shows 6 too). */
const SHOWN = 6;

// The same fields and buttons as ProductFilters; 16px on phones (iOS zoom).
const field =
  "h-10 w-full min-w-0 rounded-xl border border-ink-200 bg-white px-3 text-base text-ink-900 placeholder:text-ink-500 focus:border-brand-500 focus:outline-none focus:ring-2 focus:ring-brand-200 md:text-sm";
const submit =
  "inline-flex h-10 shrink-0 cursor-pointer items-center justify-center gap-1.5 rounded-xl px-3 text-sm font-semibold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600";
const legend = "mb-1 text-xs font-medium text-ink-600";
const check = "flex min-h-9 cursor-pointer items-center gap-2 text-sm text-ink-800";
const box = "h-5 w-5 shrink-0 cursor-pointer accent-brand-700";
const link = "cursor-pointer text-xs font-semibold text-brand-700 hover:underline";

function facetName(f: Facet, locale: "kk" | "ru") {
  const unit = pick(locale, f.unit_kk ?? "", f.unit_ru ?? "");
  const name = pick(locale, f.name_kk, f.name_ru);
  return unit ? `${name}, ${unit}` : name;
}

/** Check boxes with the number of cards; values no card has are left out. */
function ListFacet({ facet, attrs, onChange }: { facet: Facet; attrs: Attrs; onChange: Change }) {
  const { t, locale } = useI18n();
  const c = t.catalog;
  const [all, setAll] = useState(false);
  const chosen = new Set(chosenValues(attrs, facet.code));
  const items =
    facet.kind === "options"
      ? (facet.options ?? []).map((o) => ({ value: o.code, label: pick(locale, o.name_kk, o.name_ru), count: o.count }))
      : (facet.values ?? []).map((v) => ({ value: v.value, label: v.value.replaceAll(".", ","), count: v.count }));
  const shown = items.filter((i) => i.count > 0 || chosen.has(i.value));
  const visible = all ? shown : shown.slice(0, SHOWN);
  return (
    <fieldset data-facet={facet.code}>
      <legend className={legend}>{facetName(facet, locale)}</legend>
      <ul>
        {visible.map((i) => (
          <li key={i.value}>
            <label className={check}>
              <input
                type="checkbox"
                className={box}
                checked={chosen.has(i.value)}
                onChange={(e) => onChange(toggleValue(attrs, facet, i.value, e.target.checked))}
              />
              <span className="min-w-0 flex-1 wrap-anywhere">{i.label}</span>
              <span className="text-xs tabular-nums text-ink-500">{i.count}</span>
            </label>
          </li>
        ))}
      </ul>
      {shown.length > SHOWN ? (
        <button type="button" className={link} onClick={() => setAll((v) => !v)}>
          {all ? c.valuesLess : format(c.valuesMore, { count: shown.length - SHOWN })}
        </button>
      ) : null}
    </fieldset>
  );
}

function YesNoFacet({ facet, attrs, onChange }: { facet: Facet; attrs: Attrs; onChange: Change }) {
  const { t, locale } = useI18n();
  const c = t.catalog;
  const current = attrs[`b.${facet.code}`] ?? "";
  const items = [
    { value: "true" as const, label: c.yes, count: facet.true_count ?? 0 },
    { value: "false" as const, label: c.no, count: facet.false_count ?? 0 },
  ];
  return (
    <fieldset data-facet={facet.code}>
      <legend className={legend}>{facetName(facet, locale)}</legend>
      {items.map((i) => (
        <label key={i.value} className={check}>
          <input
            type="checkbox"
            className={box}
            checked={current === i.value}
            onChange={(e) => onChange(setBool(attrs, facet.code, e.target.checked ? i.value : ""))}
          />
          <span className="flex-1">{i.label}</span>
          <span className="text-xs tabular-nums text-ink-500">{i.count}</span>
        </label>
      ))}
    </fieldset>
  );
}

/** From – to in the unit of the characteristic; the placeholders show the values met. */
function RangeFacet({ facet, attrs, onChange }: { facet: Facet; attrs: Attrs; onChange: Change }) {
  const { t, locale } = useI18n();
  const c = t.catalog;
  const [invalid, setInvalid] = useState(false);
  const lo = attrs[`min.${facet.code}`] ?? "";
  const hi = attrs[`max.${facet.code}`] ?? "";
  const name = facetName(facet, locale);
  const comma = (v?: string) => (v ?? "").replace(".", ",");

  function apply(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const data = new FormData(e.currentTarget);
    const min = decimal(String(data.get("min") ?? ""));
    const max = decimal(String(data.get("max") ?? ""));
    const bad = min === null || max === null || (min !== "" && max !== "" && Number(min) > Number(max));
    setInvalid(bad);
    if (!bad) onChange(setRange(attrs, facet.code, min, max));
  }

  return (
    <form key={`${lo}-${hi}`} onSubmit={apply} data-facet={facet.code}>
      <fieldset>
        <legend className={legend}>{name}</legend>
        <div className="flex gap-2">
          <input
            name="min"
            inputMode="decimal"
            defaultValue={comma(lo)}
            aria-label={`${name}: ${c.priceFrom}`}
            placeholder={facet.min ? format(c.rangeFrom, { value: comma(facet.min) }) : c.priceFrom}
            aria-invalid={invalid}
            className={field}
          />
          <input
            name="max"
            inputMode="decimal"
            defaultValue={comma(hi)}
            aria-label={`${name}: ${c.priceTo}`}
            placeholder={facet.max ? format(c.rangeTo, { value: comma(facet.max) }) : c.priceTo}
            aria-invalid={invalid}
            className={field}
          />
          <button type="submit" aria-label={c.priceApply} title={c.priceApply} className={`${submit} bg-brand-50 text-brand-800 ring-1 ring-brand-200 hover:bg-brand-100`}>
            <Icon name="check" className="h-4 w-4" />
          </button>
        </div>
        {invalid ? <p role="alert" className="mt-1 text-xs text-red-700">{c.rangeInvalid}</p> : null}
      </fieldset>
    </form>
  );
}

function FacetField(props: { facet: Facet; attrs: Attrs; onChange: Change }) {
  switch (props.facet.kind) {
    case "number":
      return <RangeFacet {...props} />;
    case "boolean":
      return <YesNoFacet {...props} />;
    default:
      return <ListFacet {...props} />;
  }
}

/**
 * Filters by the characteristics of the chosen category (Catalog 2.0): the
 * main ones at once, the others under "more". Only for a category with a
 * template; a characteristic no card has is not offered unless it is chosen.
 */
export function CharacteristicFilters({ facets, attrs, onChange }: { facets: QueryResult<Facets | null>; attrs: Attrs; onChange: Change }) {
  const { t } = useI18n();
  const c = t.catalog;
  const [open, setOpen] = useState(false);
  const [more, setMore] = useState(false);

  if (facets.status === "error") {
    return (
      <p className="text-xs text-ink-500" role="alert">
        {c.facetsError}{" "}
        <button type="button" onClick={facets.retry} className={link}>{t.common.retry}</button>
      </p>
    );
  }
  if (facets.data === undefined) return <p className="text-xs text-ink-500" aria-live="polite">{c.facetsLoading}</p>;
  // null: the category has no template yet.
  if (!facets.data) return null;
  const offered = facets.data.facets.filter((f) => f.count > 0 || f.selected);
  if (offered.length === 0) return null;
  const primary = offered.filter((f) => f.filter === "primary");
  const secondary = offered.filter((f) => f.filter === "secondary");
  const active = activeCount(attrs);
  // A chosen secondary filter stays in sight.
  const showSecondary = more || secondary.some((f) => f.selected);

  return (
    <section aria-labelledby="catalog-characteristics" className="border-t border-ink-100 pt-3">
      <button
        type="button"
        aria-expanded={open}
        aria-controls="catalog-characteristics-list"
        onClick={() => setOpen((v) => !v)}
        className={`${submit} w-full bg-brand-50 text-brand-800 ring-1 ring-brand-200 md:hidden`}
      >
        <CatalogIcon name="filter" />
        {c.characteristics}
        {active ? <span className="rounded-full bg-brand-700 px-2 text-xs text-white">{active}</span> : null}
      </button>
      <div id="catalog-characteristics-list" className={`${open ? "mt-3 block" : "hidden"} md:mt-0 md:block`}>
        <h3 id="catalog-characteristics" className="mb-2 hidden text-sm font-semibold text-ink-900 md:block">{c.characteristics}</h3>
        <div className="grid gap-4 md:grid-cols-2 xl:grid-cols-4">
          {primary.map((f) => <FacetField key={f.code} facet={f} attrs={attrs} onChange={onChange} />)}
          {showSecondary ? secondary.map((f) => <FacetField key={f.code} facet={f} attrs={attrs} onChange={onChange} />) : null}
        </div>
        {secondary.length > 0 && !secondary.some((f) => f.selected) ? (
          <button type="button" className={`${link} mt-2`} aria-expanded={more} onClick={() => setMore((v) => !v)}>
            {more ? c.characteristicsLess : format(c.characteristicsMore, { count: secondary.length })}
          </button>
        ) : null}
      </div>
    </section>
  );
}
