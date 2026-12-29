"use client";

import { useState, type ReactNode } from "react";
import { problems as findProblems, shownValue, visibleFields, type Problems, type Values } from "@/lib/characteristics";
import { categoryPath } from "@/lib/categories";
import { detailRows, parseDetails, type DetailsText } from "@/lib/details";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import { imageApi } from "@/lib/api";
import type { CategoryNode, ProductDetails, Unit } from "@/types/api";
import { Button } from "@/components/ui/Button";
import { Field } from "@/components/ui/Field";
import { controlClass } from "@/features/catalog-requests/parts";
import { countryName, OriginFields, SizeFields, useCountries } from "./DetailFields";
import { PhotoField } from "./PhotoField";
import { AttributeFields, CategorySelect, UnitSelect } from "./ProductFields";
import type { ProductFormState } from "./useProductForm";

/** What a card and a supplier's request have in common. */
export interface ProductFields {
  category_id: number | null;
  name_kk: string;
  name_ru: string;
  description_kk: string;
  description_ru: string;
  unit: Unit | "";
  characteristics: Values;
  details: DetailsText;
  image_ids: number[];
}

/**
 * The sections of the product form, the same for the SA, moderators and
 * suppliers and for any category (docs/decisions/catalog-templates.md, T6).
 * What differs by role — the brand and the GTIN — comes as slots.
 */
export function ProductSections({ value: f, nodes, form, savedUnit, brandName, brand, gtin, gtinText, offer, problems, lockedCodes, lockedDetails = [], locked = false, readOnly = false, required = false, onChange, onBusy }: {
  value: ProductFields;
  nodes: CategoryNode[];
  form: ProductFormState;
  /** The unit of a saved card in its own category. */
  savedUnit?: Unit;
  brandName: string | null;
  brand: ReactNode;
  /** Absent where the GTIN has a form of its own. */
  gtin?: ReactNode;
  /** The GTIN, or the reason why there is none, for the preview. */
  gtinText: string;
  /** The supplier's own offer; moderators have none. */
  offer?: ReactNode;
  problems: Problems;
  lockedCodes?: string[];
  /** Filled-in details of a card with supplier offers. */
  lockedDetails?: (keyof ProductDetails)[];
  /** Suppliers offer the card: category and unit stay (N3). */
  locked?: boolean;
  /** Only the characteristics are left out: the page shows them as text. */
  readOnly?: boolean;
  required?: boolean;
  onChange: (patch: Partial<ProductFields>) => void;
  /** Photos are being uploaded: the form must wait. */
  onBusy: (busy: boolean) => void;
}) {
  const { t } = useI18n();
  const setDetails = (details: DetailsText) => onChange({ details });
  const c = t.catalogRequests;
  const s = t.productForm.sections;
  const sections: [string, ReactNode][] = [
    [s.category, (
      <div key="category" className="grid gap-4 sm:grid-cols-2">
        <CategorySelect nodes={nodes} value={f.category_id} disabled={locked} onChange={(category_id) => onChange({ category_id })} />
        <UnitSelect form={form} saved={savedUnit} disabled={locked} onChange={(unit) => onChange({ unit })} />
      </div>
    )],
    [s.name, (
      <div key="name" className="grid gap-4 sm:grid-cols-2">
        <Field label={c.nameKk} name="name_kk" value={f.name_kk} maxLength={200} required={required} onChange={(e) => onChange({ name_kk: e.target.value })} />
        <Field label={c.nameRu} name="name_ru" value={f.name_ru} maxLength={200} required={required} onChange={(e) => onChange({ name_ru: e.target.value })} />
      </div>
    )],
    [s.brand, (
      <div key="brand" className="grid gap-4 sm:grid-cols-2">
        {brand}
        <OriginFields value={f.details} locked={lockedDetails} branded={!!brandName} onChange={setDetails} />
      </div>
    )],
    ...(readOnly ? [] : [[s.characteristics, (
      <AttributeFields
        key="characteristics"
        form={form}
        chosen={f.category_id !== null}
        values={f.characteristics}
        problems={problems}
        locked={lockedCodes}
        onChange={(characteristics) => onChange({ characteristics })}
      />
    )] as [string, ReactNode]]),
    [s.photos, <PhotoField key="photos" value={f.image_ids} onChange={(image_ids) => onChange({ image_ids })} onBusy={onBusy} />],
    [s.description, (
      <div key="description" className="grid gap-4 sm:grid-cols-2">
        {(["description_kk", "description_ru"] as const).map((k) => (
          <label key={k} className="block min-w-0 text-sm font-medium">
            {k === "description_kk" ? c.descriptionKk : c.descriptionRu}
            <textarea name={k} rows={4} maxLength={2000} value={f[k]} onChange={(e) => onChange({ [k]: e.target.value })} className={`${controlClass} py-2`} />
          </label>
        ))}
      </div>
    )],
    ...(gtin ? [[s.gtin, gtin] as [string, ReactNode]] : []),
    [s.size, <SizeFields key="size" value={f.details} locked={lockedDetails} onChange={setDetails} />],
    ...(offer ? [[s.offer, offer] as [string, ReactNode]] : []),
    ...(readOnly ? [] : [[s.preview, <Preview key="preview" value={f} nodes={nodes} form={form} brandName={brandName} gtinText={gtinText} />] as [string, ReactNode]]),
  ];
  return (
    <div className="divide-y divide-ink-100">
      {sections.map(([title, body], i) => (
        <section key={title} className="py-5 first:pt-0 last:pb-0">
          <h2 className="mb-3 text-lg font-bold">{i + 1}. {title}</h2>
          {body}
        </section>
      ))}
    </div>
  );
}

/** The card as a buyer will read it; nothing is sent. The catalog admin shows it open in its own tab. */
export function Preview({ value: f, nodes, form, brandName, gtinText, defaultOpen = false }: {
  value: ProductFields;
  nodes: CategoryNode[];
  form: ProductFormState;
  brandName: string | null;
  gtinText: string;
  defaultOpen?: boolean;
}) {
  const { t, locale } = useI18n();
  const p = t.productForm;
  const [open, setOpen] = useState(defaultOpen);
  const name = pick(locale, f.name_kk, f.name_ru);
  const description = pick(locale, f.description_kk, f.description_ru);
  const path = categoryPath(nodes, f.category_id).map((n) => pick(locale, n.name_kk, n.name_ru));
  const rows = form.template
    ? visibleFields(form.template, form.values).filter((x) => form.values[x.code]).map((x) => [x.code, pick(locale, x.name_kk, x.name_ru), shownValue(locale, x, form.values[x.code]!, p)] as const)
    : [];
  const countries = useCountries();
  const details = parseDetails(f.details);
  const facts = detailRows(details.value, countryName(countries.data, details.value.country_code, locale), p);
  const wrong = findProblems(form.template, f.characteristics);
  const missing = [
    ...(path.length ? [] : [t.catalogRequests.category]),
    ...(form.unit ? [] : [t.catalogRequests.unit]),
    ...(f.name_kk.trim() ? [] : [t.catalogRequests.nameKk]),
    ...(f.name_ru.trim() ? [] : [t.catalogRequests.nameRu]),
    ...(form.template ? visibleFields(form.template, f.characteristics).filter((x) => wrong[x.code]).map((x) => pick(locale, x.name_kk, x.name_ru)) : []),
    ...(brandName && !f.details.manufacturer.trim() ? [p.manufacturer] : []),
    ...(f.image_ids.length ? [] : [p.sections.photos]),
    ...(f.description_kk.trim() ? [] : [t.catalogRequests.descriptionKk]),
    ...(f.description_ru.trim() ? [] : [t.catalogRequests.descriptionRu]),
    ...(details.wrong ? [p.sections.size] : []),
  ];
  return (
    <div className="space-y-4">
      <p className="text-sm text-ink-500">{p.previewText}</p>
      <Button type="button" variant="secondary" aria-expanded={open} onClick={() => setOpen(!open)}>{open ? p.previewHide : p.previewShow}</Button>
      {open ? (
        <div data-preview className="space-y-4 rounded-xl border border-ink-200 bg-ink-50 p-4">
          {missing.length > 0 ? (
            <p role="status" className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-900 ring-1 ring-amber-200">{format(p.previewMissing, { fields: missing.join(", ") })}</p>
          ) : null}
          <div>
            {path.length ? <p className="text-xs text-ink-500 wrap-anywhere">{path.join(" › ")}</p> : null}
            <p className="mt-1 text-xl font-bold wrap-anywhere">{name || t.catalogRequests.unnamed}</p>
            <p className="mt-1 text-sm text-ink-600">{brandName || t.catalogRequests.brandNone}{form.unit ? ` · ${t.units[form.unit]}` : ""}</p>
          </div>
          {f.image_ids.length > 0 ? (
            <ul className="flex flex-wrap gap-2">
              {f.image_ids.map((id) => (
                // eslint-disable-next-line @next/next/no-img-element
                <li key={id}><img src={imageApi.url(id, "thumb")} alt="" className="h-24 w-24 rounded-lg bg-white object-contain ring-1 ring-ink-200" /></li>
              ))}
            </ul>
          ) : null}
          {rows.length + facts.length > 0 ? (
            <dl className="grid gap-x-6 gap-y-2 text-sm sm:grid-cols-2">
              {[...facts.map(([label, text]) => [label, label, text] as const), ...rows].map(([code, label, text]) => (
                <div key={code} className="flex min-w-0 justify-between gap-3 border-b border-ink-200 pb-1">
                  <dt className="text-ink-500">{label}</dt>
                  <dd className="text-right font-medium wrap-anywhere">{text}</dd>
                </div>
              ))}
            </dl>
          ) : null}
          {description ? <p className="text-sm whitespace-pre-line wrap-anywhere">{description}</p> : null}
          {gtinText ? <p className="text-sm text-ink-600 wrap-anywhere">GTIN: {gtinText}</p> : null}
          <p className="text-xs text-ink-500">{p.previewOffers}</p>
        </div>
      ) : null}
    </div>
  );
}
