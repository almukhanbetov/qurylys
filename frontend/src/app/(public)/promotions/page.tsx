import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { getI18n } from "@/lib/i18n/server";
import { Breadcrumbs } from "@/features/public/Breadcrumbs";
import { PromotionTabs } from "@/features/promotions/PromotionTabs";
import { Icon, type IconName } from "@/components/ui/Icon";
import { ButtonLink, UnavailableButton } from "@/components/ui/Button";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: t.nav.promotions };
}

const LINKS: { href: string; icon: IconName }[] = [
  { href: "/catalog?sort=newest", icon: "sparkle" },
  { href: "/catalog?sort=offers", icon: "layers" },
  { href: "/suppliers", icon: "store" },
];

/** Promotions are not implemented yet (decision A11): the page says so and invents nothing. */
export default async function PromotionsPage() {
  const { t } = await getI18n();
  const p = t.promotionsPage;
  return (
    <div className="mx-auto max-w-[1600px] space-y-6 px-4 py-6 sm:px-6">
      <Breadcrumbs items={[{ href: "/", label: t.product.breadcrumbHome }, { label: t.nav.promotions }]} />
      <div>
        <h1 className="text-2xl font-bold sm:text-3xl">{p.title}</h1>
        <p className="mt-1 text-sm text-ink-500 sm:text-base">{p.intro}</p>
      </div>

      <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_300px] xl:grid-cols-[minmax(0,1fr)_340px]">
        <section aria-labelledby="promotions-banner" className="relative flex overflow-hidden rounded-2xl bg-brand-900 lg:min-h-96">
          <div className="flex max-w-2xl flex-col items-start justify-center p-6 sm:p-10 lg:w-3/5 xl:p-14">
            <h2 id="promotions-banner" className="text-2xl font-extrabold leading-tight tracking-tight text-white sm:text-3xl xl:text-4xl">
              {p.bannerTitle}
            </h2>
            <span aria-hidden="true" className="mt-4 block h-1 w-20 rounded-full bg-accent-400" />
            <p className="mt-4 text-sm text-brand-100 sm:text-base">{p.bannerText}</p>
            <ButtonLink href="/catalog" className="mt-6 ring-1 ring-white/30">
              {p.toCatalog}
              <Icon name="chevronRight" className="h-4 w-4" />
            </ButtonLink>
          </div>
          <div aria-hidden="true" className="absolute inset-y-0 right-0 hidden w-2/5 place-items-center lg:grid">
            <span className="grid h-52 w-52 place-items-center rounded-full bg-brand-800 text-accent-400 xl:h-64 xl:w-64">
              <Icon name="percent" className="h-24 w-24 xl:h-32 xl:w-32" strokeWidth={1.2} />
            </span>
          </div>
        </section>

        <section aria-labelledby="promotions-ad" className="flex flex-col rounded-2xl border border-ink-200 bg-white p-5 sm:p-6">
          <span className="grid h-11 w-11 place-items-center rounded-xl bg-brand-100 text-brand-700">
            <Icon name="megaphone" className="h-6 w-6" />
          </span>
          <h2 id="promotions-ad" className="mt-3 text-lg font-bold">{p.adTitle}</h2>
          <p className="mt-1 text-sm text-ink-600">{p.adText}</p>
          <ul className="mt-4 mb-5 space-y-2 text-sm text-ink-700">
            {p.adFormats.map((f) => (
              <li key={f} className="flex gap-2">
                <Icon name="check" className="mt-0.5 h-4 w-4 shrink-0 text-brand-700" />
                {f}
              </li>
            ))}
          </ul>
          <UnavailableButton soonLabel={t.common.soon} title={t.common.stageNotice} className="mt-auto w-full">
            {p.adButton}
          </UnavailableButton>
        </section>
      </div>

      <Suspense>
        <PromotionTabs />
      </Suspense>

      <section aria-labelledby="promotions-meanwhile" className="space-y-4 pt-2">
        <h2 id="promotions-meanwhile" className="text-xl font-bold">{p.meanwhileTitle}</h2>
        <ul className="grid gap-4 md:grid-cols-3">
          {LINKS.map((l, i) => (
            <li key={l.href}>
              <Link
                href={l.href}
                className="group flex h-full items-center gap-4 rounded-2xl border border-ink-200 bg-white p-5 transition-colors hover:border-brand-700 hover:bg-brand-50 focus-visible:outline-2 focus-visible:outline-brand-700"
              >
                <span className="grid h-12 w-12 shrink-0 place-items-center rounded-xl bg-brand-100 text-brand-700">
                  <Icon name={l.icon} className="h-6 w-6" />
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block font-semibold text-ink-900">{p.links[i]?.title}</span>
                  <span className="mt-0.5 block text-sm text-ink-600">{p.links[i]?.text}</span>
                </span>
                <Icon name="chevronRight" className="h-5 w-5 shrink-0 text-brand-700 transition-transform group-hover:translate-x-0.5" />
              </Link>
            </li>
          ))}
        </ul>
      </section>
    </div>
  );
}
