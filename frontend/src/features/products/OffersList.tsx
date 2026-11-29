"use client";

import Link from "next/link";
import { useState } from "react";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import { api, ApiError, pricesApi } from "@/lib/api";
import { formatMoney, formatQuantity } from "@/lib/format";
import { useApiQuery } from "@/hooks/useApiQuery";
import { compareOffers } from "@/lib/offers";
import type { ClosedPrices, Offer, PriceLevel, PublicLevel, Unit } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Icon } from "@/components/ui/Icon";
import { Skeleton } from "@/components/ui/Skeleton";
import { EmptyState, ErrorState } from "@/components/ui/StateMessage";
import { UnavailableButton } from "@/components/ui/Button";

/** What the visitor may see beyond the retail price (N1). */
type Wholesale =
  | { kind: "guest" }
  | { kind: "not_allowed" }
  | { kind: "ok"; company: string; prices: ClosedPrices };

/**
 * Asked from the browser after the page has loaded, never during SSR, so
 * closed prices stay out of HTML and shared caches. The server decides; the
 * client only skips a request that would be refused anyway.
 */
async function loadWholesale(productId: number, signal: AbortSignal): Promise<Wholesale> {
  const refused = (e: unknown) => e instanceof ApiError && [401, 403, 404, 409].includes(e.status);
  let me;
  try {
    me = await pricesApi.me(signal);
  } catch (e) {
    if (e instanceof ApiError && e.status === 401) return { kind: "guest" };
    throw e;
  }
  const c = me.companies.find((x) => x.id === me.active_company_id);
  if (!c || !c.is_buyer || c.status !== "active" || c.verification !== "approved") return { kind: "not_allowed" };
  try {
    return { kind: "ok", company: c.name, prices: await pricesApi.company(c.id, productId, signal) };
  } catch (e) {
    if (refused(e)) return { kind: "not_allowed" };
    throw e;
  }
}

export function OffersList({ productId, unit }: { productId: number; unit: Unit }) {
  const { t } = useI18n();
  const result = useApiQuery(`offers:${productId}`, (signal) => api.offers(productId, signal));
  const wholesale = useApiQuery(`wholesale:${productId}`, (signal) => loadWholesale(productId, signal));
  const [level, setLevel] = useState<PriceLevel>("retail");
  const real = result.data?.filter((o) => !o.is_demo) ?? [];
  const demo = result.data?.filter((o) => o.is_demo) ?? [];
  const access = wholesale.data;
  const current: PriceLevel = access?.kind === "ok" ? level : "retail";
  const rows = compareOffers(real, current, access?.kind === "ok" ? access.prices : null);

  return (
    <section aria-labelledby="offers-title" className="space-y-6">
      <div className="rounded-2xl bg-white p-5 ring-1 ring-ink-100 sm:p-6">
        <h2 id="offers-title" className="text-xl font-bold">{t.product.offersTitle}</h2>
        <p className="mt-1 text-sm text-ink-500">{t.product.offersText}</p>

        <div className="mt-5">
          {result.status === "error" ? (
            <ErrorState onRetry={result.retry} />
          ) : !result.data ? (
            <div role="status" className="space-y-3">
              <span className="sr-only">{t.common.loading}</span>
              {[0, 1, 2].map((i) => (
                <Skeleton key={i} className="h-24 w-full" />
              ))}
            </div>
          ) : real.length === 0 ? (
            <EmptyState title={t.product.offersEmpty} />
          ) : (
            <>
              <LevelPicker level={current} onChange={setLevel} wholesale={wholesale.status === "error" ? "error" : access} onRetry={wholesale.retry} productId={productId} />
              <ul className="mt-4 space-y-3">
                {rows.map((r, i) => (
                  <OfferRow key={r.o.id} offer={r.o} level={r.l} unit={unit} best={i === 0 && r.l !== null && r.l.in_stock} />
                ))}
              </ul>
            </>
          )}
        </div>
      </div>

      {demo.length > 0 ? (
        <div className="rounded-2xl bg-white p-5 ring-1 ring-ink-100 sm:p-6" aria-labelledby="demo-offers-title">
          <h2 id="demo-offers-title" className="flex flex-wrap items-center gap-2 text-lg font-bold">
            {t.product.demoOffersTitle}
            <Badge tone="demo">{t.common.demo}</Badge>
          </h2>
          <p className="mt-1 text-sm text-ink-500">{t.product.demoOffersText}</p>
          <ul className="mt-4 space-y-3">
            {demo.map((o) => (
              <OfferRow key={o.id} offer={o} level={o.retail} unit={unit} best={false} />
            ))}
          </ul>
        </div>
      ) : null}
    </section>
  );
}

function LevelPicker({
  level,
  onChange,
  wholesale,
  onRetry,
  productId,
}: {
  level: PriceLevel;
  onChange: (l: PriceLevel) => void;
  wholesale: Wholesale | "error" | undefined;
  onRetry: () => void;
  productId: number;
}) {
  const { t } = useI18n();
  const open = typeof wholesale === "object" && wholesale.kind === "ok";
  const levels: PriceLevel[] = ["retail", "wholesale", "large_wholesale"];
  return (
    <div className="space-y-3">
      <div role="radiogroup" aria-label={t.product.levelLabel} className="inline-flex flex-wrap gap-1 rounded-xl bg-ink-50 p-1 ring-1 ring-ink-100">
        {levels.map((l) => {
          const enabled = l === "retail" || open;
          return (
            <button
              key={l}
              type="button"
              role="radio"
              aria-checked={level === l}
              disabled={!enabled}
              onClick={() => onChange(l)}
              className={`min-h-10 rounded-lg px-3 text-sm font-semibold transition ${
                level === l ? "bg-white text-brand-900 shadow-sm ring-1 ring-brand-200" : "text-ink-600 hover:text-brand-800"
              } disabled:cursor-not-allowed disabled:opacity-50`}
            >
              {enabled ? null : <Icon name="lock" className="mr-1 inline h-3.5 w-3.5" />}
              {t.offers.levels[l]}
            </button>
          );
        })}
      </div>
      {wholesale === "error" ? (
        <p className="text-sm text-ink-600">
          {t.product.wholesaleError}{" "}
          <button type="button" className="font-semibold text-brand-800 underline" onClick={onRetry}>{t.common.retry}</button>
        </p>
      ) : wholesale === undefined ? null : wholesale.kind === "ok" ? (
        <p className="text-sm text-ink-600">{format(t.product.wholesaleFor, { company: wholesale.company })}</p>
      ) : wholesale.kind === "guest" ? (
        <p className="text-sm text-ink-600">
          {t.product.wholesaleGuest}{" "}
          <Link href={`/login?next=${encodeURIComponent(`/products/${productId}`)}`} className="font-semibold text-brand-800 underline">
            {t.product.wholesaleSignIn}
          </Link>
        </p>
      ) : (
        <p className="text-sm text-ink-600">{t.product.wholesaleNotAllowed}</p>
      )}
    </div>
  );
}

function OfferRow({ offer: o, level: l, unit, best }: { offer: Offer; level: PublicLevel | null; unit: Unit; best: boolean }) {
  const { t, locale } = useI18n();
  const unitLabel = t.units[unit];

  let deliveryText = t.product.pickupOnly;
  if (o.delivery_available) {
    if (o.delivery_days_min != null && o.delivery_days_max != null) {
      deliveryText =
        o.delivery_days_min === o.delivery_days_max
          ? format(t.product.deliveryDaysSame, { min: o.delivery_days_min })
          : format(t.product.deliveryDays, { min: o.delivery_days_min, max: o.delivery_days_max });
    } else {
      deliveryText = t.product.deliveryYes;
    }
  }
  const city = o.city ?? o.supplier.city;
  const available = l !== null && l.in_stock;

  return (
    <li
      className={`grid gap-4 rounded-xl p-4 ring-1 sm:grid-cols-[1.3fr_1.2fr_1fr_auto] sm:items-start ${
        available ? "bg-brand-50/50 ring-brand-100" : "bg-ink-50 ring-ink-100"
      }`}
    >
      <div className="min-w-0">
        <p className="text-xs text-ink-500">{t.product.supplier}</p>
        <p className="flex flex-wrap items-center gap-2 font-semibold text-ink-900">
          {o.supplier.verified ? (
            <Link href={`/suppliers/${o.supplier.id}`} className="wrap-anywhere hover:text-brand-800 hover:underline">
              {o.supplier.name}
            </Link>
          ) : (
            <span className="wrap-anywhere">{o.supplier.name}</span>
          )}
          {o.is_demo ? <Badge tone="demo">{t.common.demo}</Badge> : null}
        </p>
        {o.supplier.verified ? (
          <p className="mt-1"><Badge>{t.product.verifiedSupplier}</Badge></p>
        ) : null}
        {city ? (
          <p className="mt-1 flex items-center gap-1 text-xs text-ink-500">
            <Icon name="pin" className="h-3.5 w-3.5" />
            {city}
          </p>
        ) : null}
        {o.vat_status ? (
          <p className="mt-1 text-xs text-ink-500">{t.product.vat}: {t.offers.vatOptions[o.vat_status]}</p>
        ) : null}
      </div>

      <div>
        <p className="flex flex-wrap items-center gap-2 text-xs text-ink-500">
          {o.is_demo ? t.product.demoBadge : t.product.price}
          {best ? <Badge>{t.product.bestPrice}</Badge> : null}
        </p>
        {l === null ? (
          <p className="text-sm font-medium text-ink-500">{t.product.noLevel}</p>
        ) : (
          <>
            <p className={`text-lg font-bold ${available ? "text-brand-900" : "text-ink-500"}`}>
              {formatMoney(l.price)}
              <span className="ml-1 text-sm font-medium text-ink-500">{format(t.product.perUnit, { unit: unitLabel })}</span>
            </p>
            {l.pack_price && o.pack_size ? (
              <p className="text-sm text-ink-600">
                {format(t.product.perPack, { pack: formatQuantity(o.pack_size), unit: unitLabel, price: formatMoney(l.pack_price) })}
              </p>
            ) : null}
            {l.min_total ? <p className="text-xs text-ink-500">{format(t.product.minTotal, { price: formatMoney(l.min_total) })}</p> : null}
            <p className="mt-1">
              {l.in_stock ? (
                <Badge>
                  <Icon name="check" className="h-3 w-3" />
                  {t.product.inStock}
                </Badge>
              ) : (
                <Badge tone="danger">{t.product.outOfStock}</Badge>
              )}
            </p>
          </>
        )}
      </div>

      <dl className="grid grid-cols-2 gap-2 text-sm sm:grid-cols-1 sm:gap-1">
        {l ? (
          <>
            <div className="sm:flex sm:gap-1">
              <dt className="text-xs text-ink-500 sm:text-sm">{t.product.minQuantity}:</dt>
              <dd className="font-medium">{formatQuantity(l.min_quantity)} {unitLabel}</dd>
            </div>
            <div className="sm:flex sm:gap-1">
              <dt className="text-xs text-ink-500 sm:text-sm">{t.product.step}:</dt>
              <dd className="font-medium">
                {formatQuantity(l.step_quantity)} {unitLabel}
                {l.sale_mode === "pack" ? <span className="block text-xs font-normal text-ink-500">{t.offers.modes.pack}</span> : null}
              </dd>
            </div>
          </>
        ) : null}
        <div className="sm:flex sm:gap-1">
          <dt className="text-xs text-ink-500 sm:text-sm">{t.product.stock}:</dt>
          <dd className="font-medium">{formatQuantity(o.stock_quantity)} {unitLabel}</dd>
        </div>
        <div className="sm:flex sm:gap-1">
          <dt className="text-xs text-ink-500 sm:text-sm">{t.product.delivery}:</dt>
          <dd className="font-medium">
            {deliveryText}
            {pick(locale, o.delivery_terms_kk, o.delivery_terms_ru) ? (
              <span className="block text-xs font-normal text-ink-500">{pick(locale, o.delivery_terms_kk, o.delivery_terms_ru)}</span>
            ) : null}
          </dd>
        </div>
      </dl>

      <UnavailableButton soonLabel={t.common.soon} title={t.product.addToCartSoon} className="w-full sm:w-auto">
        {t.product.addToCart}
      </UnavailableButton>
    </li>
  );
}
