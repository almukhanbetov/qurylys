"use client";

import { api } from "@/lib/api";
import { DETAIL_NUMBERS, type DetailsText } from "@/lib/details";
import { useI18n } from "@/lib/i18n/client";
import { pick, type Locale } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import type { Country, ProductDetails } from "@/types/api";
import { Field } from "@/components/ui/Field";
import { controlClass } from "@/features/catalog-requests/parts";

export function useCountries() {
  return useApiQuery("countries", (signal) => api.countries(signal));
}

/** The name of a country, its code while the list loads. */
export function countryName(list: Country[] | null | undefined, code: string | null, locale: Locale): string {
  const c = list?.find((x) => x.code === code);
  return c ? pick(locale, c.name_kk, c.name_ru) : code ?? "";
}

type Props = {
  value: DetailsText;
  /** Filled-in fields of a card with supplier offers (N3). */
  locked: (keyof ProductDetails)[];
  onChange: (v: DetailsText) => void;
};

export function OriginFields({ value: d, locked, branded, onChange }: Props & { branded: boolean }) {
  const { t, locale } = useI18n();
  const p = t.productForm;
  const countries = useCountries();
  // Kazakhstan first, then by the name in the interface language.
  const items = [...(countries.data ?? [])].sort((a, b) =>
    Number(b.code === "KZ") - Number(a.code === "KZ") || pick(locale, a.name_kk, a.name_ru).localeCompare(pick(locale, b.name_kk, b.name_ru), locale));
  return (
    <>
      <Field label={p.manufacturer + (branded ? " *" : "")} hint={p.manufacturerHint} name="manufacturer" value={d.manufacturer} maxLength={200} aria-required={branded} disabled={locked.includes("manufacturer")} onChange={(e) => onChange({ ...d, manufacturer: e.target.value })} />
      <label className="block min-w-0 text-sm font-medium text-ink-900">
        {p.country}
        <select name="country_code" value={d.country_code} disabled={locked.includes("country_code") || countries.status === "loading"} onChange={(e) => onChange({ ...d, country_code: e.target.value })} className={controlClass}>
          <option value="">{p.notSet}</option>
          {d.country_code && !items.some((c) => c.code === d.country_code) ? <option value={d.country_code}>{d.country_code}</option> : null}
          {items.map((c) => (
            <option key={c.code} value={c.code}>{pick(locale, c.name_kk, c.name_ru)}</option>
          ))}
        </select>
        {countries.status === "error" ? (
          <span className="mt-1 flex flex-wrap items-center gap-2 text-xs font-normal text-red-700">
            {t.common.errorText}
            <button type="button" onClick={countries.retry} className="cursor-pointer font-semibold underline">{t.common.retry}</button>
          </span>
        ) : null}
      </label>
      <Field label={p.mpn} hint={p.mpnHint} name="mpn" value={d.mpn} maxLength={64} disabled={locked.includes("mpn")} onChange={(e) => onChange({ ...d, mpn: e.target.value })} />
      <Field label={p.model} hint={p.modelHint} name="model" value={d.model} maxLength={100} disabled={locked.includes("model")} onChange={(e) => onChange({ ...d, model: e.target.value })} />
    </>
  );
}

export function SizeFields({ value: d, locked, onChange }: Props) {
  const { t } = useI18n();
  const p = t.productForm;
  const labels = {
    net_weight_g: `${p.netWeight}, ${p.kg}`, gross_weight_g: `${p.grossWeight}, ${p.kg}`,
    package_length_mm: `${p.length}, ${p.mm}`, package_width_mm: `${p.width}, ${p.mm}`, package_height_mm: `${p.height}, ${p.mm}`,
  };
  return (
    <div className="space-y-3">
      <p className="text-sm text-ink-500">{p.sizeHint}</p>
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-5">
        {DETAIL_NUMBERS.map((k) => (
          <Field key={k} label={labels[k]} name={k} inputMode={k.endsWith("_g") ? "decimal" : "numeric"} maxLength={12} value={d[k]} disabled={locked.includes(k)} onChange={(e) => onChange({ ...d, [k]: e.target.value })} />
        ))}
      </div>
    </div>
  );
}
