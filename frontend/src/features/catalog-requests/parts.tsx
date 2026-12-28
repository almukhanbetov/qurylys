"use client";

import { attributeText } from "@/lib/characteristics";
import { imageApi } from "@/lib/api";
import { detailRows } from "@/lib/details";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import { formatDate } from "@/lib/format";
import type { CatalogEvent, CatalogRequest, CatalogRequestStatus, CategoryNode } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { countryName, useCountries } from "@/features/product-form/DetailFields";

const tones = { draft: "muted", in_review: "attention", needs_changes: "attention", approved: "brand", rejected: "danger" } as const;

export function RequestBadge({ status }: { status: CatalogRequestStatus }) {
  const { t } = useI18n();
  return <Badge tone={tones[status]}>{t.catalogRequests.status[status]}</Badge>;
}

/** A change of an existing card; a request for a new card has no mark. */
export function KindBadge({ value }: { value: Pick<CatalogRequest, "kind"> }) {
  const { t } = useI18n();
  return value.kind === "change" ? <Badge tone="muted">{t.catalogRequests.kindChange}</Badge> : null;
}

export function GtinBadge({ value: r }: { value: Pick<CatalogRequest, "gtin_confirmed" | "no_gtin_reason" | "no_gtin_confirmed"> }) {
  const { t } = useI18n();
  if (r.no_gtin_reason) {
    return <Badge tone={r.no_gtin_confirmed ? "brand" : "muted"}>{r.no_gtin_confirmed ? t.productForm.noGtinConfirmed : t.productForm.noGtinDeclared}</Badge>;
  }
  const confirmed = r.gtin_confirmed;
  return <Badge tone={confirmed ? "brand" : "muted"}>{confirmed ? t.catalogRequests.gtinConfirmed : t.catalogRequests.gtinDeclared}</Badge>;
}

/** Flat list for a select; indentation shows the tree. */
export function flattenCategories(nodes: CategoryNode[], locale: "kk" | "ru"): { id: number; label: string; leaf: boolean }[] {
  return nodes.flatMap((n) => [
    { id: n.id, label: "\u00a0\u00a0".repeat(n.depth) + pick(locale, n.name_kk, n.name_ru), leaf: n.children.length === 0 },
    ...flattenCategories(n.children, locale),
  ]);
}

export function RequestDetails({ value: r }: { value: CatalogRequest }) {
  const { t, locale } = useI18n();
  const c = t.catalogRequests;
  const countries = useCountries();
  const rows: [string, string][] = [
    [c.category, pick(locale, r.category_kk, r.category_ru)],
    [c.unit, r.unit ? t.units[r.unit] : ""],
    [c.nameKk, r.name_kk],
    [c.nameRu, r.name_ru],
    [c.brand, r.brand],
    ...detailRows(r.details, countryName(countries.data, r.details.country_code, locale), t.productForm),
    // A change request keeps the card's GTIN: it has none of its own.
    ...(r.kind === "change"
      ? []
      : r.no_gtin_reason
      ? ([[t.productForm.noGtinReason, r.no_gtin_reason]] as [string, string][])
      : ([
          [c.gtin, r.gtin ?? ""],
          [c.declared, [r.gtin_source_kind ? c.sources[r.gtin_source_kind] : "", r.gtin_source].filter(Boolean).join(": ")],
        ] as [string, string][])),
    [c.descriptionKk, r.description_kk],
    [c.descriptionRu, r.description_ru],
  ];
  const list = (items: [string, string][]) => (
    <dl className="grid gap-3 text-sm sm:grid-cols-2">
      {items.map(([label, value]) => (
        <div key={label} className="min-w-0">
          <dt className="text-ink-500">{label}</dt>
          <dd className="font-medium whitespace-pre-line wrap-anywhere">{value || t.account.notSet}</dd>
        </div>
      ))}
    </dl>
  );
  return (
    <>
      <Photos ids={r.image_ids} />
      {list(rows)}
      {r.attributes?.length ? (
        <>
          <h3 className="mt-6 mb-3 font-bold">{t.product.attributes}</h3>
          {list(r.attributes.map((a) => [pick(locale, a.name_kk, a.name_ru), attributeText(locale, a)]))}
        </>
      ) : null}
    </>
  );
}

export function Photos({ ids }: { ids: number[] }) {
  const { t } = useI18n();
  if (ids.length === 0) return null;
  return (
    <ul className="mb-4 flex flex-wrap gap-3">
      {ids.map((id, i) => (
        <li key={id}>
          <a href={imageApi.url(id)} target="_blank" rel="noopener" className="block rounded-xl focus-visible:outline-2 focus-visible:outline-brand-700">
            {/* Private until the card is public: next/image would fetch it without the cookie. */}
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img src={imageApi.url(id, "thumb")} alt={format(t.productForm.photoAlt, { n: i + 1 })} className="h-32 w-32 rounded-xl bg-white object-contain ring-1 ring-ink-200" />
          </a>
        </li>
      ))}
    </ul>
  );
}

export function RequestEvents({ events }: { events: CatalogEvent[] }) {
  const { t, locale } = useI18n();
  return (
    <ol className="space-y-4 border-l-2 border-brand-100 pl-4">
      {events.map((e) => (
        <li key={e.id} className="text-sm">
          <p className="font-semibold">
            {t.catalogRequests.actions[e.action]}
            {e.submission_no > 0 ? (
              <span className="font-normal text-ink-500"> · {format(t.verification.submission, { n: e.submission_no })}</span>
            ) : null}
          </p>
          <p className="text-ink-500 wrap-anywhere">
            {e.actor || t.catalogRequests.moderator} · {formatDate(e.created_at, locale)}
          </p>
          {e.comment ? <p className="mt-1 whitespace-pre-line rounded-lg bg-ink-50 p-3 wrap-anywhere">{e.comment}</p> : null}
        </li>
      ))}
    </ol>
  );
}

export const controlClass =
  "mt-1 min-h-11 w-full rounded-xl border border-ink-300 bg-white px-3 text-base text-ink-900 focus:border-brand-700 focus:outline-none focus:ring-2 focus:ring-brand-200 disabled:bg-ink-50";
