"use client";

import { attributeText } from "@/lib/characteristics";
import { changedRows, pairRows, samePhotos, type ChangeRow } from "@/lib/changes";
import { detailRows } from "@/lib/details";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import type { CatalogRequest, ChangeTarget } from "@/types/api";
import { countryName, useCountries } from "@/features/product-form/DetailFields";
import { Photos } from "./parts";

/** «Было / Стало» of a change request: only what it changes in the card (K2A.3). */
export function ChangeTable({ request: r, target: c }: { request: CatalogRequest; target: ChangeTarget }) {
  const { t, locale } = useI18n();
  const l = t.catalogRequests;
  const countries = useCountries();
  const country = (code: string | null) => countryName(countries.data, code, locale);
  const unit = (u: string) => (u ? t.units[u as keyof typeof t.units] : "");
  const photos = !samePhotos(c.image_ids, r.image_ids);
  const rows: ChangeRow[] = [
    ...changedRows([
      [l.category, pick(locale, c.category_kk, c.category_ru), pick(locale, r.category_kk, r.category_ru)],
      [l.unit, unit(c.unit), unit(r.unit)],
      [l.nameKk, c.name_kk, r.name_kk],
      [l.nameRu, c.name_ru, r.name_ru],
      [l.brand, c.brand ?? "", r.brand],
    ]),
    ...pairRows(detailRows(c.details, country(c.details.country_code), t.productForm), detailRows(r.details, country(r.details.country_code), t.productForm)),
    ...pairRows(
      c.attributes.map((a) => [pick(locale, a.name_kk, a.name_ru), attributeText(locale, a)]),
      (r.attributes ?? []).map((a) => [pick(locale, a.name_kk, a.name_ru), attributeText(locale, a)]),
    ),
    ...changedRows([
      [l.descriptionKk, c.description_kk, r.description_kk],
      [l.descriptionRu, c.description_ru, r.description_ru],
    ]),
    ...(photos ? [[t.productForm.sections.photos, format(l.changePhotos, { count: c.image_ids.length }), format(l.changePhotos, { count: r.image_ids.length })] as ChangeRow] : []),
  ];
  if (rows.length === 0) return <p className="text-sm text-ink-500">{l.changeNone}</p>;
  return (
    <>
      <div className="-mx-4 overflow-x-auto px-4 sm:mx-0 sm:px-0">
        <table className="w-full text-left text-sm">
          <thead className="text-ink-500">
            <tr>
              <th className="py-2 pr-3 font-medium">{l.changeField}</th>
              <th className="py-2 pr-3 font-medium">{l.changeBefore}</th>
              <th className="py-2 font-medium">{l.changeAfter}</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-ink-100">
            {rows.map(([label, before, after]) => (
              <tr key={label} className="align-top">
                <td className="py-2 pr-3 text-ink-500">{label}</td>
                <td className="py-2 pr-3 whitespace-pre-line wrap-anywhere">{before || "—"}</td>
                <td className="py-2 font-medium whitespace-pre-line wrap-anywhere">{after || "—"}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {photos ? <div className="mt-4"><Photos ids={r.image_ids} /></div> : null}
    </>
  );
}
