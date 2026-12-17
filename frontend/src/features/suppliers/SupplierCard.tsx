import Link from "next/link";
import type { ReactNode } from "react";
import { format, pick, type Dictionary, type Locale } from "@/lib/i18n";
import { supplierName } from "@/lib/suppliers";
import type { PublicSupplier } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { ButtonLink } from "@/components/ui/Button";
import { Icon, type IconName } from "@/components/ui/Icon";
import { Skeleton } from "@/components/ui/Skeleton";

export type SupplierLayout = "grid" | "list";

/** Companies have no logo in the system yet; a brand's logo is never shown instead. */
export function SupplierLogo({ className = "h-16 w-16" }: { className?: string }) {
  return (
    <span aria-hidden="true" className={`grid shrink-0 place-items-center rounded-xl border border-ink-200 bg-brand-50 text-brand-700 ${className}`}>
      <Icon name="store" className="h-1/2 w-1/2" strokeWidth={1.4} />
    </span>
  );
}

function place(s: PublicSupplier, t: Dictionary, locale: Locale): string {
  const region = s.region ? pick(locale, s.region.name_kk, s.region.name_ru) : "";
  if (!s.city) return region || t.suppliersPage.cityNotSet;
  // Almaty, Astana and Shymkent are regions themselves.
  return region && !region.includes(s.city) ? `${s.city}, ${region}` : s.city;
}

/** Public facts of a supplier, the same on the card and on its page. */
export function SupplierFacts({ supplier: s, t, locale, className }: { supplier: PublicSupplier; t: Dictionary; locale: Locale; className: string }) {
  const p = t.suppliersPage;
  const facts: { icon: IconName; text: ReactNode }[] = [
    { icon: "box", text: s.product_count > 0 ? format(p.products, { count: s.product_count }) : p.noProducts },
    { icon: "pin", text: place(s, t, locale) },
    { icon: "truck", text: s.delivery ? p.delivery : p.deliveryAsk },
  ];
  return (
    <ul className={className}>
      {facts.map((f) => (
        <li key={f.icon} className="flex items-start gap-2 text-sm text-ink-700">
          <Icon name={f.icon} className="mt-0.5 h-4 w-4 shrink-0 text-brand-700" />
          <span className="min-w-0 wrap-anywhere">{f.text}</span>
        </li>
      ))}
    </ul>
  );
}

export function SupplierCard({ supplier: s, layout, t, locale }: { supplier: PublicSupplier; layout: SupplierLayout; t: Dictionary; locale: Locale }) {
  const p = t.suppliersPage;
  const row = layout === "list";
  const name = supplierName(s);
  return (
    <article
      className={`flex h-full flex-col gap-4 rounded-2xl border border-ink-200 bg-white p-4 transition hover:border-brand-700 hover:shadow-md sm:p-5 ${
        row ? "xl:flex-row xl:items-center xl:gap-6" : ""
      }`}
    >
      <div className={`flex items-start gap-4 ${row ? "xl:w-[34%] xl:shrink-0" : ""}`}>
        <SupplierLogo className="h-16 w-16 sm:h-20 sm:w-20" />
        <div className="min-w-0 flex-1">
          <div className="flex items-start justify-between gap-3">
            <h3 className="text-base font-bold leading-snug wrap-anywhere sm:text-lg">
              <Link href={`/suppliers/${s.id}`} className="hover:text-brand-700">{name}</Link>
            </h3>
            {s.is_new ? <span title={p.newHint} className="shrink-0"><Badge>{p.isNew}</Badge></span> : null}
          </div>
          {name !== s.name ? <p className="mt-0.5 text-sm text-ink-500 wrap-anywhere">{s.name}</p> : null}
          {s.verified ? (
            <p title={p.verifiedNote} className="mt-1.5 flex items-center gap-1.5 text-sm font-semibold text-brand-700">
              <Icon name="shield" className="h-4 w-4" />
              {p.verified}
            </p>
          ) : null}
        </div>
      </div>
      <SupplierFacts
        supplier={s}
        t={t}
        locale={locale}
        className={`grid gap-x-4 gap-y-2 border-t border-ink-100 pt-4 ${row ? "sm:grid-cols-3 xl:flex-1 xl:grid-cols-1 xl:border-l xl:border-t-0 xl:pl-6 xl:pt-0" : "sm:grid-cols-2"}`}
      />
      <div className={`mt-auto grid gap-2 sm:grid-cols-2 ${row ? "xl:mt-0 xl:w-52 xl:shrink-0 xl:grid-cols-1" : ""}`}>
        <ButtonLink href={`/suppliers/${s.id}`} variant="secondary">{p.profile}</ButtonLink>
        {s.product_count > 0 ? (
          <ButtonLink href={`/catalog?supplier=${s.id}`}>{p.viewProducts}</ButtonLink>
        ) : (
          <span className="inline-flex items-center justify-center rounded-xl bg-ink-100 px-4 py-2.5 text-sm font-semibold text-ink-500" aria-disabled="true">{p.viewProducts}</span>
        )}
      </div>
    </article>
  );
}

export function SupplierGrid({ layout, children }: { layout: SupplierLayout; children: ReactNode }) {
  return <ul className={`grid gap-4 ${layout === "grid" ? "xl:grid-cols-2" : ""}`}>{children}</ul>;
}

export function SupplierSkeletons({ layout, label }: { layout: SupplierLayout; label: string }) {
  return (
    <div role="status">
      <span className="sr-only">{label}</span>
      <SupplierGrid layout={layout}>
        {Array.from({ length: 6 }, (_, i) => (
          <li key={i} className="space-y-4 rounded-2xl border border-ink-200 bg-white p-5">
            <div className="flex gap-4">
              <Skeleton className="h-20 w-20" />
              <div className="flex-1 space-y-2">
                <Skeleton className="h-5 w-2/3" />
                <Skeleton className="h-4 w-1/3" />
              </div>
            </div>
            <Skeleton className="h-10 w-full" />
            <Skeleton className="h-10 w-full" />
          </li>
        ))}
      </SupplierGrid>
    </div>
  );
}
