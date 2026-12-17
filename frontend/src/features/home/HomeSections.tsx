import Image, { type StaticImageData } from "next/image";
import Link from "next/link";
import type { Dictionary } from "@/lib/i18n/types";
import { format } from "@/lib/i18n";
// Photos: CC0, cropped; sources are listed in docs/images.md.
import cranePhoto from "@/assets/home-crane.webp";
import pipesPhoto from "@/assets/home-pipes.webp";
import yardPhoto from "@/assets/home-brick-yard.webp";
import { Icon, type IconName } from "@/components/ui/Icon";
import { CardArt, type ArtName } from "./CardArt";

/** Public figures; undefined when a request failed. Demo data is never counted. */
export type HomeStats = { suppliers?: number; products?: number; brands?: number; cities?: number };

// Both languages separate thousands with a space.
const number = (n: number) => n.toLocaleString("ru-RU");

export function QuickLinks({ t, products }: { t: Dictionary; products?: number }) {
  const q = t.home.quick;
  const cards: { href: string; art: ArtName; title: string; text: string; soon?: boolean }[] = [
    { href: "/catalog", art: "materials", title: t.nav.catalog, text: products ? format(q.catalogCount, { count: number(products) }) : q.catalogText },
    { href: "/promotions", art: "percent", title: t.nav.promotions, text: q.promotionsText },
    { href: "/suppliers", art: "warehouse", title: t.nav.suppliers, text: q.suppliersText },
    { href: "/delivery", art: "truck", title: t.nav.delivery, text: q.deliveryText, soon: true },
    { href: "/assistant", art: "robot", title: t.nav.assistant, text: q.assistantText, soon: true },
  ];
  return (
    <section aria-label={t.home.quickTitle}>
      <ul className="grid gap-3 sm:grid-cols-2 lg:grid-cols-6 xl:grid-cols-5 xl:gap-4">
        {cards.map((c, i) => (
          // Five cards fill whole rows at every width.
          <li key={c.href} className={`xl:col-span-1 ${i < 3 ? "lg:col-span-2" : "lg:col-span-3"} ${i === 4 ? "sm:max-lg:col-span-2" : ""}`}>
            <Link
              href={c.href}
              className="group relative flex h-full min-h-28 items-center gap-3 rounded-2xl border border-ink-200 bg-white p-4 transition hover:border-brand-700 hover:shadow-md focus-visible:outline-2 focus-visible:outline-brand-700"
            >
              <CardArt name={c.art} className="h-16 w-20 shrink-0 xl:max-2xl:w-16 transition-transform group-hover:scale-105 motion-reduce:transition-none" />
              <span className="min-w-0 flex-1">
                <span className="block font-bold text-ink-900 xl:max-2xl:text-sm">{c.title}</span>
                <span className="mt-0.5 block text-sm leading-snug text-ink-600">{c.text}</span>
                {c.soon ? (
                  <span className="mt-1.5 inline-block rounded-full bg-ink-100 px-2 py-0.5 text-[10px] font-bold uppercase text-ink-600">{t.common.soon}</span>
                ) : null}
              </span>
              <Icon name="chevronRight" className="h-5 w-5 shrink-0 text-brand-700 transition-transform xl:max-2xl:absolute xl:max-2xl:right-2 xl:max-2xl:bottom-3 group-hover:translate-x-0.5 motion-reduce:transition-none" />
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}

const STATS: { key: keyof HomeStats; icon: IconName }[] = [
  { key: "suppliers", icon: "shield" },
  { key: "products", icon: "box" },
  { key: "brands", icon: "tag" },
  { key: "cities", icon: "pin" },
];

/** Only real figures: a zero or unknown one is left out, and without any the panel is not shown. */
export function StatsPanel({ t, stats }: { t: Dictionary; stats: HomeStats }) {
  const shown = STATS.flatMap((s) => (stats[s.key] ? [{ ...s, value: stats[s.key]! }] : []));
  if (shown.length === 0) return null;
  return (
    <section aria-labelledby="home-stats" className="flex flex-col gap-5 rounded-2xl bg-brand-900 p-5 text-white sm:p-6 xl:flex-row xl:items-center xl:gap-10 xl:px-8">
      <h2 id="home-stats" className="text-lg font-bold text-white xl:w-44 xl:shrink-0">{t.home.statsTitle}</h2>
      <dl className="grid flex-1 grid-cols-2 gap-x-4 gap-y-5 lg:flex lg:gap-0">
        {shown.map((s) => (
          <div key={s.key} className="flex items-center gap-3 lg:flex-1 lg:border-l lg:border-white/20 lg:px-6">
            <Icon name={s.icon} className="h-8 w-8 shrink-0 text-accent-400 sm:h-10 sm:w-10" strokeWidth={1.5} />
            <div className="flex min-w-0 flex-col-reverse">
              <dt className="text-xs text-brand-100 sm:text-sm">{t.home.stats[s.key]}</dt>
              <dd className="text-2xl font-extrabold leading-tight sm:text-3xl">{number(s.value)}</dd>
            </div>
          </div>
        ))}
      </dl>
    </section>
  );
}

const PROMOS: { key: keyof Dictionary["home"]["promos"]; href: string; photo: StaticImageData }[] = [
  { key: "promotions", href: "/promotions", photo: cranePhoto },
  { key: "offers", href: "/catalog?sort=offers", photo: pipesPhoto },
  { key: "newest", href: "/catalog?sort=newest", photo: yardPhoto },
];

/** Neutral banners until real promotions exist (A11): each leads to a working page. */
export function PromoBanners({ t }: { t: Dictionary }) {
  return (
    <section aria-label={t.home.promoTitle}>
      <ul className="grid gap-4 md:grid-cols-2 lg:grid-cols-[44fr_28fr_28fr]">
        {PROMOS.map((p, i) => {
          const text = t.home.promos[p.key];
          return (
            <li key={p.key} className={i === 0 ? "md:max-lg:col-span-2" : ""}>
              <Link
                href={p.href}
                className="group relative flex h-full min-h-52 overflow-hidden rounded-2xl bg-brand-900 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-700"
              >
                <span aria-hidden="true" className="absolute inset-y-0 right-0 w-[56%] [mask-image:linear-gradient(to_right,transparent,black_75%)]">
                  <Image src={p.photo} alt="" fill unoptimized loading="lazy" className="object-cover transition-transform duration-500 group-hover:scale-105 motion-reduce:transition-none" />
                </span>
                <span className="relative flex w-full flex-col items-start p-5 sm:p-6">
                  <span className={`font-extrabold leading-tight text-white ${i === 0 ? "max-w-[62%] text-2xl xl:text-3xl" : "max-w-[68%] text-xl xl:text-2xl"}`}>{text.title}</span>
                  <span className="mt-2 max-w-[58%] text-sm text-brand-100">{text.text}</span>
                  <span className="mt-auto pt-4">
                    <span className="inline-flex items-center gap-2 whitespace-nowrap rounded-xl bg-brand-700 px-4 py-2.5 text-sm font-semibold text-white ring-1 ring-white/30 transition-colors group-hover:bg-brand-800">
                      {text.cta}
                      <Icon name="chevronRight" className="h-4 w-4" />
                    </span>
                  </span>
                </span>
              </Link>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

const WHY_ICONS: IconName[] = ["shield", "layers", "truck", "eye", "support"];

export function WhyPanel({ t }: { t: Dictionary }) {
  return (
    <section aria-labelledby="home-why" className="rounded-2xl border border-ink-200 bg-white p-5 sm:p-6 xl:flex xl:items-center xl:gap-6">
      <h2 id="home-why" className="text-xl font-extrabold leading-tight xl:w-40 xl:shrink-0 xl:text-2xl">{t.home.whyTitle}</h2>
      <ul className="mt-5 grid flex-1 gap-5 sm:grid-cols-2 lg:grid-cols-3 xl:mt-0 xl:grid-cols-5 xl:gap-0">
        {t.home.why.map((w, i) => (
          <li key={w.title} className="flex items-start gap-3 xl:border-l xl:border-ink-200 xl:px-4">
            <span className="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-brand-100 text-brand-700">
              <Icon name={WHY_ICONS[i] ?? "check"} className="h-5 w-5" />
            </span>
            <div className="min-w-0">
              <h3 className="text-sm font-bold">{w.title}</h3>
              <p className="mt-1 text-xs leading-relaxed text-ink-600">{w.text}</p>
            </div>
          </li>
        ))}
      </ul>
    </section>
  );
}
