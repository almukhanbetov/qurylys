"use client";

import Link from "next/link";
import { catalogRequestApi } from "@/lib/api";
import { validGtin } from "@/lib/catalog";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import type { GtinCheck } from "@/types/api";

/** The digits of a GTIN with a correct check digit, or null. */
export function gtinOf(raw: string | null): string | null {
  const digits = (raw ?? "").replace(/[\s-]/g, "");
  return validGtin(digits) ? digits : null;
}

/** Where the GTIN already is (K2A.2): asked as soon as a whole GTIN is typed. */
export function useGtinCheck(companyId: number, raw: string | null) {
  const gtin = gtinOf(raw);
  return useApiQuery(`gtin-check:${companyId}:${gtin ?? ""}`, (signal) =>
    gtin ? catalogRequestApi.gtinCheck(companyId, gtin, signal) : Promise.resolve(null),
  );
}

/**
 * The answer as text in the style of the form. `self`: the request being
 * edited is not a duplicate of itself. The server checks again on saving and
 * on submission.
 */
export function GtinNotice({ check, self = null, offerLink = false }: { check: GtinCheck | null; self?: number | null; offerLink?: boolean }) {
  const { t, locale } = useI18n();
  const c = t.catalogRequests;
  if (!check) return null;
  const own = check.request && check.request.id !== self ? check.request : null;
  const card = check.card;
  if (!card && !own) {
    return <p role="status" className="text-sm text-ink-600">{c.gtinFree}</p>;
  }
  return (
    <div role="status" className="space-y-2 rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-900 ring-1 ring-amber-200">
      {card ? (
        <p className="wrap-anywhere">
          {card.usable || card.has_offer
            ? format(c.gtinCard, { no: card.catalog_no, name: pick(locale, card.name_kk ?? "", card.name_ru ?? "") })
            : format(c.gtinCardHidden, { no: card.catalog_no })}
          {card.usable && !card.has_offer && offerLink ? (
            <>
              {" "}
              <Link href={`/account/offers/new?q=${check.gtin}`} className="font-semibold underline">{c.openCardToOffer}</Link>
            </>
          ) : null}
        </p>
      ) : null}
      {own ? (
        <p className="wrap-anywhere">
          {format(c.gtinOwnRequest, { id: own.id, status: c.status[own.status] })}{" "}
          <Link href={`/account/catalog-requests/${own.id}`} className="font-semibold underline">{c.openRequest}</Link>
        </p>
      ) : null}
    </div>
  );
}
