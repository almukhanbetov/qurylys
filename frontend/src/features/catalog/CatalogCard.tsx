import { attributeText } from "@/lib/characteristics";
import { imageApi } from "@/lib/api";
import Link from "next/link";
import type { CatalogBrand, ProductListItem } from "@/types/api";
import { format, pick, type Dictionary, type Locale } from "@/lib/i18n";
import { formatMoney, formatQuantity } from "@/lib/format";
import { Badge } from "@/components/ui/Badge";
import { Skeleton } from "@/components/ui/Skeleton";
import { BrandMark } from "./BrandStrip";
import { CatalogIcon, type CatalogIconName } from "./icons";

// rem, like the built-in breakpoints: Tailwind orders px ones before them.
const grid = "grid auto-rows-fr grid-cols-2 gap-3 sm:gap-4 md:grid-cols-3 xl:grid-cols-4 min-[87.5rem]:grid-cols-5";

/**
 * Product card of the catalogue page only; other pages keep features/products.
 * There are no ratings or cart yet, so nothing stands in for them; a card
 * without a photo shows the category icon.
 */
export function CatalogCard({
  product: p,
  brand,
  icon,
  isNew,
  locale,
  t,
}: {
  product: ProductListItem;
  brand?: CatalogBrand;
  icon: CatalogIconName;
  isNew: boolean;
  locale: Locale;
  t: Dictionary;
}) {
  const unit = t.units[p.unit];
  const facts = p.attributes
    .slice(0, 3)
    .map((a) => `${pick(locale, a.name_kk, a.name_ru)}: ${attributeText(locale, a)}`)
    .join(" · ");

  return (
    <Link
      href={`/products/${p.id}`}
      className="group flex h-full flex-col rounded-2xl border border-ink-200 bg-white p-3 transition hover:border-brand-700 hover:shadow-md hover:shadow-brand-900/5 focus-visible:outline-2 focus-visible:outline-brand-700"
    >
      <div className="relative grid aspect-[4/3] place-items-center rounded-xl bg-ink-50 text-brand-700">
        {p.image_id ? (
          // The API serves a ready size with its own cache headers.
          // eslint-disable-next-line @next/next/no-img-element
          <img src={imageApi.url(p.image_id, "thumb")} alt="" loading="lazy" className="absolute inset-0 h-full w-full rounded-xl bg-white object-contain" />
        ) : <CatalogIcon name={icon} className="h-11 w-11 opacity-70 sm:h-14 sm:w-14" />}
        <span className="absolute left-2 top-2 flex flex-wrap gap-1">
          {p.is_demo ? <Badge tone="demo">{t.common.demo}</Badge> : isNew ? <Badge>{t.catalog.newBadge}</Badge> : null}
        </span>
      </div>
      <div className="mt-3 flex h-7 items-center text-xs font-medium text-ink-500">
        {brand?.logo ? <BrandMark brand={brand} className="h-7 max-w-24 object-left" /> : (
          <span className="truncate">{p.brand || pick(locale, p.category.name_kk, p.category.name_ru)}</span>
        )}
      </div>
      <h3 className="mt-1 line-clamp-2 min-h-10 text-sm font-semibold text-ink-900 group-hover:text-brand-800">
        {pick(locale, p.name_kk, p.name_ru)}
      </h3>
      <p className="mt-1 line-clamp-2 min-h-8 text-xs text-ink-500">{facts}</p>
      <div className="mt-auto pt-3">
        {p.min_price ? (
          <>
            {p.stock_quantity ? (
              <p className="flex items-start gap-1 text-xs font-medium text-brand-700">
                <CatalogIcon name="check" className="h-4 w-4" />
                {format(t.catalog.stock, { quantity: formatQuantity(p.stock_quantity), unit })}
              </p>
            ) : null}
            <p className="mt-1.5 text-base font-bold text-ink-900 sm:text-lg">
              <span className="whitespace-nowrap">{format(t.product.priceFrom, { price: formatMoney(p.min_price) })}</span>{" "}
              <span className="whitespace-nowrap text-xs font-medium text-ink-500">{format(t.product.perUnit, { unit })}</span>
            </p>
            <p className="mt-1 text-xs text-ink-500">{format(t.product.offersCount, { count: p.offer_count })}</p>
          </>
        ) : (
          <>
            <p className="text-xs font-medium text-ink-500">{t.product.noOffers}</p>
            {p.demo_min_price ? (
              <p className="mt-1.5 text-xs text-ink-600">
                {format(t.product.demoPriceFrom, { price: formatMoney(p.demo_min_price) })}{" "}
                <span className="whitespace-nowrap text-ink-500">{format(t.product.perUnit, { unit })}</span>
              </p>
            ) : null}
          </>
        )}
      </div>
    </Link>
  );
}

export function CatalogGrid({ children }: { children: React.ReactNode }) {
  return <ul className={grid}>{children}</ul>;
}

export function CatalogGridSkeleton({ label }: { label: string }) {
  return (
    <div role="status" aria-live="polite" className={grid}>
      <span className="sr-only">{label}</span>
      {Array.from({ length: 10 }, (_, i) => (
        <div key={i} className="rounded-2xl border border-ink-200 bg-white p-3">
          <Skeleton className="aspect-[4/3] w-full" />
          <Skeleton className="mt-4 h-4 w-1/2" />
          <Skeleton className="mt-3 h-4 w-5/6" />
          <Skeleton className="mt-6 h-6 w-2/3" />
        </div>
      ))}
    </div>
  );
}
