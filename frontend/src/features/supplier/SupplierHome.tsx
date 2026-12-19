"use client";

import Image from "next/image";
import Link from "next/link";
import { useState, type ReactNode } from "react";
import cityPhoto from "@/assets/home-city.webp";
import { catalogRequestApi, sellerOfferApi } from "@/lib/api";
import { countOffers, recentOffers, supplierTasks, type OfferCounts } from "@/lib/cabinet";
import { formatDate, formatMoney, formatQuantity } from "@/lib/format";
import { format, pick } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { useApiQuery, type QueryResult } from "@/hooks/useApiQuery";
import type { CatalogRequest, Membership, SellerOfferList } from "@/types/api";
import { Icon, type IconName } from "@/components/ui/Icon";
import { Skeleton } from "@/components/ui/Skeleton";
import { ErrorState } from "@/components/ui/StateMessage";
import { useActiveCompany, useMe } from "@/features/account/MeContext";
import { StateBadge } from "@/features/seller-offers/parts";
import { useCabinetDemo } from "./useCabinetDemo";
import { DEMO_NOTIFICATION_TIMES, DEMO_ORDERS, DEMO_ORDERS_COUNT, DEMO_ORDER_STATS, DEMO_SALES, DEMO_TOP } from "./demo";

/**
 * Supplier home page. Products, offers, stock and catalogue requests come from
 * the API. Orders, sales, top products and notifications do not exist yet:
 * they are marked «Жақында / Скоро», and only a local demo stand fills them
 * with figures marked «ДЕМО» (useCabinetDemo).
 */
export function SupplierHome() {
  const company = useActiveCompany();
  if (!company) return null;
  return <Home key={company.id} company={company} />;
}

function Home({ company }: { company: Membership }) {
  const { t } = useI18n();
  const demo = useCabinetDemo();
  const owner = company.role === "owner";
  const offers = useApiQuery(`seller-offers:${company.id}`, (signal) => sellerOfferApi.list(company.id, signal));
  // Catalogue requests are the owner's: the API refuses them to employees.
  const requests = useApiQuery(`catalog-requests:${company.id}:${owner}`, (signal) =>
    owner ? catalogRequestApi.list(company.id, signal) : Promise.resolve(null),
  );

  return (
    <div className="mx-auto max-w-[1680px] space-y-5">
      {demo ? (
        <p role="note" className="flex items-start gap-3 rounded-2xl bg-amber-50 p-3 text-sm text-amber-900 ring-1 ring-amber-200">
          <DemoBadge />
          <span>{t.supplier.demo.notice}</span>
        </p>
      ) : null}
      <div className="grid gap-5 2xl:grid-cols-[minmax(0,1fr)_360px]">
        <div className="min-w-0 space-y-5">
          <Banner company={company} />
          <ProductStats offers={offers} requests={requests} owner={owner} />
          <OrderStats demo={demo} />
          <div className="grid gap-5 lg:grid-cols-[minmax(0,1fr)_300px]">
            <Analytics demo={demo} />
            <QuickActions owner={owner} />
          </div>
          <Recent offers={offers} demo={demo} />
          <Process />
        </div>
        <aside className="grid min-w-0 content-start gap-5 md:grid-cols-2 2xl:grid-cols-1">
          <Tasks company={company} offers={offers} requests={requests} />
          <Top demo={demo} />
          <Notifications demo={demo} />
        </aside>
      </div>
    </div>
  );
}

function Panel({ title, badge, action, className = "", children }: { title: string; badge?: ReactNode; action?: ReactNode; className?: string; children: ReactNode }) {
  return (
    <section className={`min-w-0 rounded-2xl border border-ink-200 bg-white p-4 sm:p-5 ${className}`}>
      <div className="mb-4 flex flex-wrap items-center justify-between gap-2">
        <h2 className="flex items-center gap-2 text-lg font-bold text-ink-900">
          {title}
          {badge}
        </h2>
        {action}
      </div>
      {children}
    </section>
  );
}

function SoonBadge() {
  const { t } = useI18n();
  return <span className="rounded-full bg-ink-100 px-2.5 py-0.5 text-[11px] font-bold uppercase tracking-wide text-ink-600">{t.supplier.soon}</span>;
}

function DemoBadge() {
  const { t } = useI18n();
  return <span className="shrink-0 rounded-full bg-amber-100 px-2.5 py-0.5 text-[11px] font-bold tracking-wide text-amber-900 ring-1 ring-amber-300">{t.supplier.demo.badge}</span>;
}

function Banner({ company }: { company: Membership }) {
  const { t } = useI18n();
  const me = useMe();
  return (
    <section className="relative isolate overflow-hidden rounded-2xl bg-brand-900 px-5 py-6 text-white sm:px-8 sm:py-7">
      <Image src={cityPhoto} alt="" fill priority sizes="(min-width: 1024px) 70vw, 100vw" className="-z-20 object-cover object-[center_60%]" />
      <div className="absolute inset-0 -z-10 bg-linear-to-r from-brand-950 via-brand-900/90 to-brand-900/20" aria-hidden="true" />
      <h1 className="max-w-2xl text-2xl text-white font-extrabold tracking-tight wrap-anywhere sm:text-3xl">{format(t.account.hello, { name: me.full_name })}</h1>
      <p className="mt-1 max-w-2xl text-sm text-brand-100 wrap-anywhere sm:text-base">{format(t.supplier.home.banner, { company: company.name })}</p>
    </section>
  );
}

type Stat = { key: string; label: string; icon: IconName; value: number | null; href?: string; tone?: "attention" };

function StatCard({ s, muted }: { s: Stat; muted?: boolean }) {
  const body = (
    <>
      <span className={`grid h-11 w-11 shrink-0 place-items-center rounded-xl ${s.tone === "attention" ? "bg-amber-50 text-amber-700" : muted ? "bg-ink-100 text-ink-500" : "bg-brand-50 text-brand-700"}`}>
        <Icon name={s.icon} className="h-6 w-6" />
      </span>
      <span className="min-w-0">
        <span className="block text-xs font-medium leading-tight text-ink-600">{s.label}</span>
        <span className={`mt-1 block text-2xl font-extrabold leading-none ${muted ? "text-ink-400" : "text-ink-900"}`}>{s.value ?? "—"}</span>
      </span>
    </>
  );
  const box = "flex min-h-[84px] items-center gap-3 rounded-2xl border border-ink-200 bg-white p-3.5";
  return s.href ? (
    <Link href={s.href} className={`${box} transition-colors hover:border-brand-600 hover:shadow-sm focus-visible:outline-2 focus-visible:outline-brand-600`}>
      {body}
    </Link>
  ) : (
    <div className={box}>{body}</div>
  );
}

const STAT_COLS: Record<number, string> = {
  6: "grid-cols-2 sm:grid-cols-3 2xl:grid-cols-6",
  7: "grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 2xl:grid-cols-7",
};

function ProductStats({ offers, requests, owner }: { offers: QueryResult<SellerOfferList>; requests: QueryResult<CatalogRequest[] | null>; owner: boolean }) {
  const { t } = useI18n();
  const h = t.supplier.home;
  const n = owner ? 7 : 6;
  if (offers.status === "error") return <ErrorState onRetry={offers.retry} />;
  const c: OfferCounts | null = offers.data ? countOffers(offers.data.items) : null;
  const inReview = requests.data ? requests.data.filter((r) => r.status === "in_review").length : null;
  const stats: Stat[] = [
    { key: "total", label: h.stats.total, icon: "box", value: c?.total ?? null, href: "/account/offers" },
    { key: "published", label: h.stats.published, icon: "check", value: c?.published ?? null, href: "/account/offers?filter=published" },
    { key: "public", label: h.stats.public, icon: "eye", value: c?.public ?? null, href: "/account/offers?filter=public" },
    { key: "draft", label: h.stats.draft, icon: "file", value: c?.draft ?? null, href: "/account/offers?filter=draft" },
    { key: "hidden", label: h.stats.hidden, icon: "eyeOff", value: c?.hidden ?? null, href: "/account/offers?filter=hidden" },
    {
      key: "stock", label: h.stats.outOfStock, icon: "warehouse", value: c?.out_of_stock ?? null, href: "/account/offers?filter=out_of_stock",
      tone: c && c.out_of_stock > 0 ? "attention" : undefined,
    },
    ...(owner
      ? [{ key: "requests", label: h.stats.requests, icon: "layers" as const, value: inReview, href: "/account/catalog-requests?status=in_review" }]
      : []),
  ];
  return (
    <section aria-labelledby="stats-products">
      <h2 id="stats-products" className="mb-2 text-sm font-bold uppercase tracking-wide text-ink-500">{h.productsTitle}</h2>
      {c === null ? (
        <div role="status" className={`grid gap-3 ${STAT_COLS[n]}`}>
          <span className="sr-only">{t.common.loading}</span>
          {Array.from({ length: n }, (_, i) => <Skeleton key={i} className="h-[84px] w-full rounded-2xl" />)}
        </div>
      ) : (
        <div className={`grid gap-3 ${STAT_COLS[n]}`}>
          {stats.map((s) => <StatCard key={s.key} s={s} />)}
        </div>
      )}
    </section>
  );
}

function OrderStats({ demo }: { demo: boolean }) {
  const { t } = useI18n();
  const n = t.supplier.nav;
  const h = t.supplier.home;
  const d = DEMO_ORDER_STATS;
  // Order sections do not exist yet: the cards are not links.
  const stats: Stat[] = [
    { key: "new", label: n.ordersNew, icon: "cart", value: demo ? d.new : null },
    { key: "processing", label: n.ordersProcessing, icon: "clipboard", value: demo ? d.processing : null },
    { key: "warehouse", label: n.ordersWarehouse, icon: "truck", value: demo ? d.warehouse : null },
    { key: "delivered", label: n.ordersDelivered, icon: "check", value: demo ? d.delivered : null },
    { key: "returns", label: h.returns, icon: "undo", value: demo ? d.returns : null },
    { key: "complaints", label: h.complaints, icon: "alert", value: demo ? d.complaints : null },
  ];
  return (
    <section aria-labelledby="stats-orders">
      <h2 id="stats-orders" className="mb-2 flex items-center gap-2 text-sm font-bold uppercase tracking-wide text-ink-500">
        {h.ordersTitle}
        {demo ? <DemoBadge /> : <SoonBadge />}
      </h2>
      {demo ? null : <p className="mb-2 text-sm text-ink-600">{h.ordersSoon}</p>}
      <div className={`grid gap-3 ${STAT_COLS[6]}`}>
        {stats.map((s) => <StatCard key={s.key} s={s} muted={!demo} />)}
      </div>
    </section>
  );
}

function Analytics({ demo }: { demo: boolean }) {
  const { t } = useI18n();
  const h = t.supplier.home;
  const total = DEMO_SALES.reduce((a, b) => a + b, 0);
  const max = Math.max(...DEMO_SALES);
  const tenge = (v: number) => formatMoney({ amount_tiyn: v * 100, currency: "KZT" });
  return (
    <Panel
      title={h.analyticsTitle}
      badge={demo ? <DemoBadge /> : <SoonBadge />}
      action={
        demo ? (
          <span className="flex rounded-xl bg-ink-100 p-1 text-xs font-semibold" aria-hidden="true">
            {(["week", "month", "quarter", "year"] as const).map((p) => (
              <span key={p} className={`rounded-lg px-2.5 py-1 ${p === "month" ? "bg-brand-700 text-white" : "text-ink-600"}`}>{h.periods[p]}</span>
            ))}
          </span>
        ) : null
      }
    >
      {demo ? (
        <div className="grid gap-4 md:grid-cols-[200px_minmax(0,1fr)]">
          <dl className="grid grid-cols-3 gap-2 md:grid-cols-1">
            {[
              [h.salesSum, tenge(total)],
              [h.ordersCount, String(DEMO_ORDERS_COUNT)],
              [h.averageCheck, tenge(Math.round(total / DEMO_ORDERS_COUNT))],
            ].map(([k, v]) => (
              <div key={k} className="rounded-xl bg-ink-50 p-3">
                <dt className="text-xs text-ink-600">{k}</dt>
                <dd className="mt-1 text-base font-extrabold text-ink-900 sm:text-lg">{v}</dd>
              </div>
            ))}
          </dl>
          <div className="flex h-52 items-end gap-2 border-b border-ink-200 pb-1 sm:gap-4" role="img" aria-label={h.analyticsTitle}>
            {DEMO_SALES.map((v, i) => (
              <div key={i} className="flex h-full min-w-0 flex-1 flex-col items-center justify-end gap-1">
                {i === DEMO_SALES.length - 1 ? <span className="rounded-md bg-accent-400/30 px-1.5 text-[11px] font-bold text-ink-900">{tenge(v)}</span> : null}
                <span className="w-full max-w-12 rounded-t-lg bg-linear-to-t from-brand-700 to-brand-400" style={{ height: `${(v / max) * 80}%` }} />
                <span className="w-full truncate text-center text-[11px] text-ink-500">{t.supplier.demo.months[i]}</span>
              </div>
            ))}
          </div>
        </div>
      ) : (
        <Unavailable icon="chart" text={h.analyticsSoon} />
      )}
    </Panel>
  );
}

function Unavailable({ icon, text }: { icon: IconName; text: string }) {
  return (
    <div className="flex min-h-32 flex-col items-center justify-center gap-2 rounded-xl border border-dashed border-ink-200 bg-ink-50 p-5 text-center">
      <Icon name={icon} className="h-8 w-8 text-ink-400" />
      <p className="max-w-md text-sm text-ink-600">{text}</p>
    </div>
  );
}

function QuickActions({ owner }: { owner: boolean }) {
  const { t } = useI18n();
  const q = t.supplier.home.quick;
  const live: [IconName, string, string][] = owner
    ? [
        ["plus", q.addProduct, "/account/offers/new"],
        ["file", q.request, "/account/catalog-requests/new"],
        ["warehouse", q.stock, "/account/offers?filter=out_of_stock"],
      ]
    : [["box", q.offers, "/account/offers"]];
  const soon: [IconName, string][] = owner ? [["upload", q.import], ["tag", q.prices], ["cart", q.orders]] : [["cart", q.orders]];
  return (
    <Panel title={t.supplier.home.quickTitle}>
      <ul className="space-y-2">
        {live.map(([icon, label, href], i) => (
          <li key={href}>
            <Link
              href={href}
              className={`flex min-h-11 items-center gap-3 rounded-xl px-3 text-sm font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 ${
                i === 0 ? "bg-brand-700 text-white hover:bg-brand-800" : "bg-brand-50 text-brand-900 ring-1 ring-brand-200 hover:bg-brand-100"
              }`}
            >
              <Icon name={icon} />
              <span className="min-w-0 flex-1">{label}</span>
              <Icon name="chevronRight" className="h-4 w-4" />
            </Link>
          </li>
        ))}
        {soon.map(([icon, label]) => (
          <li key={label}>
            <span aria-disabled="true" className="flex min-h-11 cursor-not-allowed items-center gap-3 rounded-xl bg-ink-50 px-3 text-sm font-semibold text-ink-500">
              <Icon name={icon} />
              <span className="min-w-0 flex-1">{label}</span>
              <SoonBadge />
            </span>
          </li>
        ))}
      </ul>
      {owner ? null : <p className="mt-3 text-xs text-ink-600">{t.supplier.home.employeeNote}</p>}
    </Panel>
  );
}

function Recent({ offers, demo }: { offers: QueryResult<SellerOfferList>; demo: boolean }) {
  const { t, locale } = useI18n();
  const h = t.supplier.home;
  const [tab, setTab] = useState<"offers" | "orders">("offers");
  const tabs = (
    <div role="tablist" className="flex rounded-xl bg-ink-100 p-1 text-sm font-semibold">
      {(["offers", "orders"] as const).map((k) => (
        <button
          key={k}
          role="tab"
          type="button"
          aria-selected={tab === k}
          onClick={() => setTab(k)}
          className={`flex cursor-pointer items-center gap-2 rounded-lg px-3 py-1.5 ${tab === k ? "bg-white text-brand-900 shadow-sm" : "text-ink-600 hover:text-ink-900"}`}
        >
          {h.tabs[k]}
          {k === "orders" ? (demo ? <DemoBadge /> : <SoonBadge />) : null}
        </button>
      ))}
    </div>
  );
  return (
    <Panel title={tab === "offers" ? h.tabs.offers : h.tabs.orders} action={tabs}>
      {tab === "orders" ? (
        demo ? <DemoOrders /> : <Unavailable icon="cart" text={h.ordersSoon} />
      ) : offers.status === "error" ? (
        <ErrorState onRetry={offers.retry} />
      ) : !offers.data ? (
        <div role="status" className="space-y-2">
          <span className="sr-only">{t.common.loading}</span>
          {[0, 1, 2].map((i) => <Skeleton key={i} className="h-11 w-full" />)}
        </div>
      ) : offers.data.items.length === 0 ? (
        <Unavailable icon="box" text={h.noOffers} />
      ) : (
        <>
          <div className="hidden overflow-x-auto md:block">
            <table className="w-full min-w-[680px] text-left text-sm">
              <thead className="text-xs uppercase tracking-wide text-ink-500">
                <tr className="border-b border-ink-200">
                  {[h.columns.product, h.columns.sku, h.columns.price, h.columns.stock, h.columns.state, h.columns.updated, h.columns.action].map((c) => (
                    <th key={c} scope="col" className="px-2 py-2 font-semibold">{c}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {recentOffers(offers.data.items, 5).map((o) => (
                  <tr key={o.id} className="border-b border-ink-100 last:border-0">
                    <td className="max-w-72 px-2 py-2.5">
                      <span className="block truncate font-semibold text-ink-900">{pick(locale, o.card.name_kk, o.card.name_ru)}</span>
                      <span className="text-xs text-ink-500">{o.card.catalog_no}</span>
                    </td>
                    <td className="px-2 py-2.5 text-ink-700">{o.seller_sku || "—"}</td>
                    <td className="whitespace-nowrap px-2 py-2.5 font-semibold">{o.retail.price_tiyn ? formatMoney({ amount_tiyn: o.retail.price_tiyn, currency: "KZT" }) : "—"}</td>
                    <td className="whitespace-nowrap px-2 py-2.5">{formatQuantity(o.stock_quantity)} {t.units[o.card.unit]}</td>
                    <td className="px-2 py-2.5"><StateBadge state={o.owner_state} /></td>
                    <td className="whitespace-nowrap px-2 py-2.5 text-ink-600">{formatDate(o.updated_at, locale)}</td>
                    <td className="px-2 py-2.5">
                      <Link href={`/account/offers/${o.id}`} className="inline-flex min-h-9 items-center gap-1 rounded-lg px-2 font-semibold text-brand-700 hover:bg-brand-50">
                        {h.open} <Icon name="chevronRight" className="h-4 w-4" />
                      </Link>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <ul className="space-y-2 md:hidden">
            {recentOffers(offers.data.items, 5).map((o) => (
              <li key={o.id}>
                <Link href={`/account/offers/${o.id}`} className="block rounded-xl border border-ink-200 p-3 hover:border-brand-600">
                  <span className="block font-semibold text-ink-900 wrap-anywhere">{pick(locale, o.card.name_kk, o.card.name_ru)}</span>
                  <span className="mt-1 flex flex-wrap items-center gap-2 text-sm text-ink-600">
                    <StateBadge state={o.owner_state} />
                    {o.retail.price_tiyn ? <b className="text-ink-900">{formatMoney({ amount_tiyn: o.retail.price_tiyn, currency: "KZT" })}</b> : null}
                    <span>{formatQuantity(o.stock_quantity)} {t.units[o.card.unit]}</span>
                  </span>
                </Link>
              </li>
            ))}
          </ul>
          <Link href="/account/offers" className="mt-3 inline-flex min-h-10 items-center gap-1 text-sm font-semibold text-brand-700 hover:underline">
            {h.allOffers} <Icon name="chevronRight" className="h-4 w-4" />
          </Link>
        </>
      )}
    </Panel>
  );
}

function DemoOrders() {
  const { t } = useI18n();
  const d = t.supplier.demo;
  const tone: Record<string, string> = {
    new: "bg-brand-100 text-brand-800",
    processing: "bg-amber-100 text-amber-900",
    warehouse: "bg-ink-100 text-ink-700",
    delivered: "bg-brand-700 text-white",
  };
  return (
    <div className="overflow-x-auto">
      <table className="w-full min-w-[640px] text-left text-sm">
        <thead className="text-xs uppercase tracking-wide text-ink-500">
          <tr className="border-b border-ink-200">
            {Object.values(d.orderColumns).map((c) => <th key={c} scope="col" className="px-2 py-2 font-semibold">{c}</th>)}
          </tr>
        </thead>
        <tbody>
          {DEMO_ORDERS.map((o) => (
            <tr key={o.number} className="border-b border-ink-100 last:border-0">
              <td className="px-2 py-2.5 font-semibold text-brand-700">№{o.number}</td>
              <td className="px-2 py-2.5">{format(d.client, { n: o.client })}</td>
              <td className="whitespace-nowrap px-2 py-2.5 font-semibold">{formatMoney({ amount_tiyn: o.amount * 100, currency: "KZT" })}</td>
              <td className="px-2 py-2.5 text-ink-600">{format(d.positions, { n: o.positions, q: o.quantity })}</td>
              <td className="whitespace-nowrap px-2 py-2.5 text-ink-600">{format(o.day === "today" ? d.today : d.yesterday, { time: o.time })}</td>
              <td className="px-2 py-2.5"><span className={`rounded-full px-2.5 py-0.5 text-xs font-semibold ${tone[o.status]}`}>{d.orderStatus[o.status]}</span></td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function Process() {
  const { t } = useI18n();
  const h = t.supplier.home;
  const icons: IconName[] = ["cart", "clipboard", "warehouse", "box", "truck", "check"];
  return (
    <Panel title={h.processTitle} badge={<SoonBadge />}>
      <ol className="grid grid-cols-2 gap-3 sm:grid-cols-3 xl:grid-cols-6">
        {h.process.map((step, i) => (
          <li key={step} className="relative flex flex-col items-center gap-2 rounded-xl bg-ink-50 p-3 text-center">
            <span className="grid h-10 w-10 place-items-center rounded-full bg-white text-brand-700 ring-1 ring-brand-200">
              <Icon name={icons[i] ?? "box"} />
            </span>
            <span className="text-xs font-semibold text-ink-800">{i + 1}. {step}</span>
            {i < h.process.length - 1 ? (
              <Icon name="chevronRight" className="absolute -right-3 top-1/2 hidden h-4 w-4 -translate-y-1/2 text-ink-400 xl:block" />
            ) : null}
          </li>
        ))}
      </ol>
      <p className="mt-3 text-xs text-ink-500">{h.processSoon}</p>
    </Panel>
  );
}

function Tasks({ company, offers, requests }: { company: Membership; offers: QueryResult<SellerOfferList>; requests: QueryResult<CatalogRequest[] | null> }) {
  const { t } = useI18n();
  const me = useMe();
  const h = t.supplier.home;
  const loading = !offers.data || requests.status === "loading";
  const tasks = offers.data
    ? supplierTasks({
        owner: company.role === "owner",
        verification: company.verification,
        offers: offers.data.items,
        requests: requests.data ?? null,
        invitations: me.pending_invitations,
      })
    : [];
  return (
    <Panel title={h.tasksTitle}>
      {offers.status === "error" ? (
        <ErrorState onRetry={offers.retry} />
      ) : loading ? (
        <div role="status" className="space-y-2">
          <span className="sr-only">{t.common.loading}</span>
          {[0, 1, 2].map((i) => <Skeleton key={i} className="h-10 w-full" />)}
        </div>
      ) : tasks.length === 0 ? (
        <p className="flex items-center gap-2 text-sm text-ink-600"><Icon name="check" className="h-5 w-5 text-brand-700" />{h.tasksEmpty}</p>
      ) : (
        <ul className="space-y-1">
          {tasks.map((task) => (
            <li key={task.key}>
              <Link href={task.href} className="flex min-h-11 items-center gap-3 rounded-xl px-2 text-sm text-ink-800 hover:bg-ink-50">
                <span className="grid h-7 w-7 shrink-0 place-items-center rounded-lg bg-brand-50 text-brand-700"><Icon name="clipboard" className="h-4 w-4" /></span>
                <span className="min-w-0 flex-1">{format(h.tasks[task.key], { n: task.n })}</span>
                <Icon name="chevronRight" className="h-4 w-4 shrink-0 text-ink-400" />
              </Link>
            </li>
          ))}
        </ul>
      )}
    </Panel>
  );
}

function Top({ demo }: { demo: boolean }) {
  const { t } = useI18n();
  const d = t.supplier.demo;
  return (
    <Panel title={t.supplier.home.topTitle} badge={demo ? <DemoBadge /> : <SoonBadge />}>
      {demo ? (
        <ol className="space-y-2">
          {DEMO_TOP.map((q, i) => (
            <li key={i} className="flex items-center gap-3 text-sm">
              <span className="grid h-7 w-7 shrink-0 place-items-center rounded-lg bg-ink-100 text-xs font-bold text-ink-700">{i + 1}</span>
              <span className="min-w-0 flex-1 truncate font-medium text-ink-900">{d.products[i]}</span>
              <span className="shrink-0 rounded-full bg-brand-100 px-2 py-0.5 text-xs font-semibold text-brand-800">{format(d.pieces, { n: q })}</span>
            </li>
          ))}
        </ol>
      ) : (
        <Unavailable icon="star" text={t.supplier.home.topSoon} />
      )}
    </Panel>
  );
}

function Notifications({ demo }: { demo: boolean }) {
  const { t } = useI18n();
  const icons: IconName[] = ["info", "alert", "refresh"];
  return (
    <Panel title={t.supplier.home.notificationsTitle} badge={demo ? <DemoBadge /> : <SoonBadge />}>
      {demo ? (
        <ul className="space-y-2">
          {t.supplier.demo.notifications.map((text, i) => (
            <li key={i} className="flex items-start gap-3 text-sm">
              <Icon name={icons[i] ?? "info"} className="mt-0.5 h-5 w-5 shrink-0 text-brand-700" />
              <span className="min-w-0 flex-1 text-ink-800">{text}</span>
              <span className="shrink-0 text-xs text-ink-500">{DEMO_NOTIFICATION_TIMES[i]}</span>
            </li>
          ))}
        </ul>
      ) : (
        <Unavailable icon="bell" text={t.supplier.home.notificationsSoon} />
      )}
    </Panel>
  );
}
