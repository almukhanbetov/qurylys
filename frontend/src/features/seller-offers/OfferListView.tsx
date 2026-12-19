"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { sellerOfferApi } from "@/lib/api";
import { countOffers, isOfferFilter, matchesFilter, matchesQuery, OFFER_FILTERS } from "@/lib/cabinet";
import { format } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { formatMoney, formatQuantity } from "@/lib/format";
import { useApiQuery } from "@/hooks/useApiQuery";
import { PRICE_LEVELS, type SellerOffer } from "@/types/api";
import { ButtonLink } from "@/components/ui/Button";
import { Alert } from "@/components/ui/Field";
import { Badge } from "@/components/ui/Badge";
import { EmptyState } from "@/components/ui/StateMessage";
import { NoCompany } from "@/features/account/CompanyView";
import { useActiveCompany } from "@/features/account/MeContext";
import { QueryState } from "@/features/account/QueryState";
import { FilterTabs } from "@/features/supplier/FilterTabs";
import { CardLine, Reasons, StateBadge } from "./parts";

export function OfferListView() {
  const { t } = useI18n();
  const active = useActiveCompany();
  if (!active) return <NoCompany />;
  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-bold">{t.offers.title}</h1>
      <List key={active.id} id={active.id} />
    </div>
  );
}

function List({ id }: { id: number }) {
  const { t } = useI18n();
  const result = useApiQuery(`seller-offers:${id}`, (signal) => sellerOfferApi.list(id, signal));
  return (
    <QueryState result={result}>
      {(data) => (
        <>
          <Alert tone="info">{t.offers.publicNote}</Alert>
          {data.can_create ? <ButtonLink href="/account/offers/new">{t.offers.create}</ButtonLink> : null}
          {data.can_manage ? null : <p className="text-sm text-ink-600">{t.offers.readOnly}</p>}
          {data.items.length === 0 ? <EmptyState title={t.offers.empty} /> : <Filtered items={data.items} />}
        </>
      )}
    </QueryState>
  );
}

/** Filter (?filter=) and search (?q=) from the address: menu items, dashboard cards and the header search link here. */
function Filtered({ items }: { items: SellerOffer[] }) {
  const { t } = useI18n();
  const f = t.supplier.offerFilters;
  const params = useSearchParams();
  const router = useRouter();
  const raw = params.get("filter");
  const filter = isOfferFilter(raw) ? raw : "";
  const q = params.get("q") ?? "";
  const counts = countOffers(items);
  const shown = items.filter((o) => (filter ? matchesFilter(o, filter) : true) && matchesQuery(o, q));
  return (
    <div className="space-y-3">
      <FilterTabs
        label={f.label}
        base="/account/offers"
        param="filter"
        current={filter}
        keep={{ q }}
        options={[{ value: "", label: f.all, count: counts.total }, ...OFFER_FILTERS.map((k) => ({ value: k, label: f[k], count: counts[k] }))]}
      />
      <form
        role="search"
        className="flex flex-wrap items-center gap-3"
        onSubmit={(e) => {
          e.preventDefault();
          const next = new URLSearchParams();
          const text = String(new FormData(e.currentTarget).get("q") ?? "").trim();
          if (filter) next.set("filter", filter);
          if (text) next.set("q", text);
          router.replace(next.size ? `/account/offers?${next}` : "/account/offers");
        }}
      >
        <input
          key={q}
          name="q"
          type="search"
          defaultValue={q}
          maxLength={200}
          placeholder={f.search}
          aria-label={f.search}
          className="h-11 min-w-0 flex-1 rounded-xl border border-ink-300 bg-white px-3 text-sm focus:border-brand-700 focus:outline-none focus:ring-2 focus:ring-brand-200 sm:max-w-md"
        />
        <span className="text-sm text-ink-600">{format(f.found, { n: shown.length })}</span>
        {filter || q ? (
          <Link href="/account/offers" className="text-sm font-semibold text-brand-700 hover:underline">
            {f.reset}
          </Link>
        ) : null}
      </form>
      {shown.length === 0 ? (
        <EmptyState title={f.nothing} />
      ) : (
        <ul className="space-y-3">
          {shown.map((o) => (
            <li key={o.id}>
              <Link
                href={`/account/offers/${o.id}`}
                className="block space-y-3 rounded-2xl border border-ink-200 bg-white p-4 transition-colors hover:border-brand-700"
              >
                <CardLine card={o.card} />
                <p className="flex flex-wrap items-center gap-2 text-sm text-ink-600">
                  <StateBadge state={o.owner_state} />
                  <Badge tone={o.public ? "brand" : "muted"}>{o.public ? t.offers.publicYes : t.offers.publicNo}</Badge>
                  <span className="wrap-anywhere">{t.offers.sellerSku}: {o.seller_sku || "—"}</span>
                </p>
                <p className="flex flex-wrap gap-x-4 gap-y-1 text-sm">
                  {PRICE_LEVELS.map((l) => {
                    const price = o[l]?.price_tiyn;
                    return price ? (
                      <span key={l}>
                        {t.offers.levels[l]}: <b>{formatMoney({ amount_tiyn: price, currency: "KZT" })}</b>
                      </span>
                    ) : null;
                  })}
                  <span>{t.product.stock}: {formatQuantity(o.stock_quantity)} {t.units[o.card.unit]}</span>
                </p>
                <Reasons reasons={o.reasons} />
              </Link>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
