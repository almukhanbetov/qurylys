import type { Metadata } from "next";
import { getI18n } from "@/lib/i18n/server";
import { Breadcrumbs } from "@/features/public/Breadcrumbs";
import { Icon, type IconName } from "@/components/ui/Icon";
import { Badge } from "@/components/ui/Badge";
import { ButtonLink } from "@/components/ui/Button";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: t.deliveryPage.title };
}

const KIND_ICONS: IconName[] = ["pin", "road", "bolt", "beam", "weight", "box"];
const ROLE_ICONS: IconName[] = ["store", "user", "shield"];

const card = "rounded-2xl border border-ink-200 bg-white p-5 sm:p-6";

/**
 * Information only: the supplier arranges delivery (decision A11, spec §01).
 * There is no calculator, request or tracking until orders exist.
 */
export default async function DeliveryPage() {
  const { t } = await getI18n();
  const d = t.deliveryPage;
  return (
    <div className="mx-auto max-w-[1600px] space-y-8 px-4 py-6 sm:px-6 lg:space-y-10">
      <div className="space-y-6">
        <Breadcrumbs items={[{ href: "/", label: t.product.breadcrumbHome }, { label: d.title }]} />
        <section aria-labelledby="delivery-hero" className="relative flex overflow-hidden rounded-2xl bg-brand-900 lg:min-h-80">
          <div className="flex max-w-2xl flex-col items-start justify-center p-6 sm:p-10 lg:w-3/5 xl:p-14">
            <h1 id="delivery-hero" className="text-2xl font-extrabold leading-tight tracking-tight text-white sm:text-3xl xl:text-4xl">
              {d.heroTitle}
            </h1>
            <span aria-hidden="true" className="mt-4 block h-1 w-20 rounded-full bg-accent-400" />
            <p className="mt-4 text-sm text-brand-100 sm:text-lg">{d.heroText}</p>
            <div className="mt-6 flex flex-wrap gap-3">
              <ButtonLink href="/catalog" className="ring-1 ring-white/30">
                {d.toCatalog}
                <Icon name="chevronRight" className="h-4 w-4" />
              </ButtonLink>
              <ButtonLink href="/suppliers" variant="secondary">{d.toSuppliers}</ButtonLink>
            </div>
          </div>
          <div aria-hidden="true" className="absolute inset-y-0 right-0 hidden w-2/5 place-items-center lg:grid">
            <span className="grid h-48 w-48 place-items-center rounded-full bg-brand-800 text-accent-400 xl:h-60 xl:w-60">
              <Icon name="truck" className="h-24 w-24 xl:h-32 xl:w-32" strokeWidth={1.2} />
            </span>
          </div>
        </section>
      </div>

      <section aria-labelledby="delivery-kinds">
        <h2 id="delivery-kinds" className="text-xl font-bold sm:text-2xl">{d.kindsTitle}</h2>
        <p className="mt-1 text-sm text-ink-600">{d.kindsText}</p>
        <ul className="mt-4 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {d.kinds.map((k, i) => (
            <li key={k.title} className={`${card} flex items-start gap-4`}>
              <span className="grid h-12 w-12 shrink-0 place-items-center rounded-xl bg-brand-100 text-brand-700">
                <Icon name={KIND_ICONS[i] ?? "truck"} className="h-6 w-6" />
              </span>
              <div>
                <h3 className="font-semibold">{k.title}</h3>
                <p className="mt-1 text-sm text-ink-600">{k.text}</p>
              </div>
            </li>
          ))}
        </ul>
      </section>

      <section aria-labelledby="delivery-steps">
        <h2 id="delivery-steps" className="text-xl font-bold sm:text-2xl">{d.stepsTitle}</h2>
        <ol className="mt-4 grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
          {d.steps.map((s, i) => (
            <li key={s.title} className={card}>
              <span aria-hidden="true" className="grid h-9 w-9 place-items-center rounded-full bg-brand-700 text-sm font-bold text-white">{i + 1}</span>
              <h3 className="mt-3 font-semibold">{s.title}</h3>
              <p className="mt-1 text-sm text-ink-600">{s.text}</p>
            </li>
          ))}
        </ol>
      </section>

      <div className="grid gap-4 lg:grid-cols-2">
        <section aria-labelledby="delivery-roles" className={card}>
          <h2 id="delivery-roles" className="text-lg font-bold">{d.rolesTitle}</h2>
          <ul className="mt-4 space-y-4">
            {d.roles.map((r, i) => (
              <li key={r.title} className="flex items-start gap-3">
                <span className="grid h-10 w-10 shrink-0 place-items-center rounded-xl bg-brand-100 text-brand-700">
                  <Icon name={ROLE_ICONS[i] ?? "user"} className="h-5 w-5" />
                </span>
                <div>
                  <h3 className="text-sm font-semibold">{r.title}</h3>
                  <p className="mt-0.5 text-sm text-ink-600">{r.text}</p>
                </div>
              </li>
            ))}
          </ul>
        </section>
        <section aria-labelledby="delivery-checklist" className={card}>
          <h2 id="delivery-checklist" className="text-lg font-bold">{d.checklistTitle}</h2>
          <ul className="mt-4 space-y-3">
            {d.checklist.map((c) => (
              <li key={c} className="flex items-start gap-2.5 text-sm text-ink-700">
                <Icon name="check" className="h-5 w-5 shrink-0 text-brand-700" />
                {c}
              </li>
            ))}
          </ul>
        </section>
      </div>

      <div className="grid gap-4 lg:grid-cols-2">
        <section aria-labelledby="delivery-several" className={card}>
          <h2 id="delivery-several" className="text-lg font-bold">{d.severalTitle}</h2>
          <p className="mt-2 text-sm text-ink-600">{d.severalText}</p>
        </section>
        <section aria-labelledby="delivery-later" className={card}>
          <div className="flex flex-wrap items-center gap-2">
            <h2 id="delivery-later" className="text-lg font-bold">{d.laterTitle}</h2>
            <Badge tone="muted">{t.common.soon}</Badge>
          </div>
          <p className="mt-2 text-sm text-ink-600">{d.laterText}</p>
        </section>
      </div>

      {/* The mandatory safety text of the specification, §13. */}
      <section aria-labelledby="delivery-warning" className="flex items-start gap-3 rounded-2xl bg-amber-50 p-5 text-amber-900 ring-1 ring-amber-100">
        <Icon name="alert" className="h-6 w-6 shrink-0" />
        <div>
          <h2 id="delivery-warning" className="text-base font-bold text-amber-900">{d.warningTitle}</h2>
          <p className="mt-1 max-w-5xl text-sm">{t.auth.warning}</p>
        </div>
      </section>
    </div>
  );
}
