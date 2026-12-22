import { attributeText } from "@/lib/characteristics";
import { detailRows } from "@/lib/details";
import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { cache } from "react";
import { getI18n } from "@/lib/i18n/server";
import { format, pick } from "@/lib/i18n";
import { api, ApiError } from "@/lib/api";
import { formatMoney } from "@/lib/format";
import { Badge } from "@/components/ui/Badge";
import { Icon, categoryIcon } from "@/components/ui/Icon";
import { ProductPhotos } from "@/features/products/ProductPhotos";
import { OffersList } from "@/features/products/OffersList";

export const dynamic = "force-dynamic";

type Props = { params: Promise<{ id: string }> };

/** Loads the product once per request; 404 for unknown or malformed ids. */
const loadProduct = cache(async (rawId: string) => {
  const id = Number(rawId);
  if (!Number.isSafeInteger(id) || id < 1) notFound();
  try {
    return await api.product(id);
  } catch (err) {
    if (err instanceof ApiError && (err.status === 404 || err.status === 400)) notFound();
    throw err; // other errors -> error.tsx with retry
  }
});

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { locale } = await getI18n();
  const product = await loadProduct((await params).id);
  return { title: pick(locale, product.name_kk, product.name_ru) };
}

export default async function ProductPage({ params }: Props) {
  const { t, locale } = await getI18n();
  const product = await loadProduct((await params).id);
  const name = pick(locale, product.name_kk, product.name_ru);
  const description = pick(locale, product.description_kk, product.description_ru);
  const unit = t.units[product.unit];
  const facts = [
    ...detailRows(product.details, product.country ? pick(locale, product.country.name_kk, product.country.name_ru) : "", t.productForm),
    ...product.attributes.map((a) => [pick(locale, a.name_kk, a.name_ru), attributeText(locale, a)] as [string, string]),
  ];

  return (
    <div className="mx-auto max-w-[1600px] px-4 py-8 sm:px-6">
      <nav aria-label="breadcrumb" className="flex flex-wrap items-center gap-1 text-sm text-ink-500">
        <Link href="/" className="hover:text-brand-800">{t.product.breadcrumbHome}</Link>
        <Icon name="chevronRight" className="h-3.5 w-3.5" />
        <Link href="/catalog" className="hover:text-brand-800">{t.nav.catalog}</Link>
        {product.category_path.map((c) => (
          <span key={c.id} className="flex items-center gap-1">
            <Icon name="chevronRight" className="h-3.5 w-3.5" />
            <Link href={`/catalog?category=${c.slug}`} className="hover:text-brand-800">
              {pick(locale, c.name_kk, c.name_ru)}
            </Link>
          </span>
        ))}
      </nav>

      <div className="mt-6 grid gap-8 lg:grid-cols-[1fr_1.2fr]">
        {product.image_ids.length > 0 ? <ProductPhotos ids={product.image_ids} name={name} /> : (
        <div className="relative grid aspect-[4/3] place-items-center rounded-3xl bg-brand-50 text-brand-500 ring-1 ring-brand-100">
          <Icon name={categoryIcon(product.category.slug)} className="h-28 w-28 opacity-70" />
          {product.is_demo ? (
            <span className="absolute left-4 top-4"><Badge tone="demo">{t.common.demo}</Badge></span>
          ) : null}
        </div>
        )}

        <div>
          <h1 className="text-2xl font-bold leading-tight sm:text-3xl">{name}</h1>
          <div className="mt-3 flex flex-wrap gap-2">
            <Badge tone="muted">
              {t.product.category}: {pick(locale, product.category.name_kk, product.category.name_ru)}
            </Badge>
            <Badge tone="muted">{t.product.unit}: {unit}</Badge>
            <Badge tone="muted">{t.catalogRequests.catalogNo}: {product.catalog_no}</Badge>
            {product.gtin ? <Badge tone="muted">GTIN: {product.gtin}</Badge> : null}
            {product.brand && product.brand_id ? (
              <Link href={`/brands/${product.brand_id}`} className="rounded-full hover:underline focus-visible:outline-2 focus-visible:outline-brand-700">
                <Badge>{product.brand}</Badge>
              </Link>
            ) : product.brand ? (
              <Badge tone="muted">{product.brand}</Badge>
            ) : null}
          </div>

          <div className="mt-6 rounded-2xl bg-white p-5 ring-1 ring-ink-100">
            {product.min_price ? (
              <>
                <p className="text-3xl font-extrabold text-brand-900">
                  {format(t.product.priceFrom, { price: formatMoney(product.min_price) })}
                  <span className="ml-1 text-base font-medium text-ink-500">{format(t.product.perUnit, { unit })}</span>
                </p>
                <p className="mt-1 text-sm text-ink-500">{format(t.product.offersCount, { count: product.offer_count })}</p>
              </>
            ) : (
              <p className="text-lg font-semibold text-ink-500">{t.product.noOffers}</p>
            )}
            {product.demo_min_price ? (
              <p className="mt-3 flex flex-wrap items-center gap-2 border-t border-ink-100 pt-3 text-sm text-ink-600">
                <Badge tone="demo">{t.product.demoBadge}</Badge>
                {format(t.product.demoPriceFrom, { price: formatMoney(product.demo_min_price) })}{" "}
                {format(t.product.perUnit, { unit })}
              </p>
            ) : null}
            <p className="mt-3 text-xs text-ink-500">{t.product.deliveryNote}</p>
          </div>

          {description ? (
            <div className="mt-6">
              <h2 className="text-lg font-bold">{t.product.description}</h2>
              <p className="mt-2 text-ink-700">{description}</p>
            </div>
          ) : null}

          <div className="mt-6">
            <h2 className="text-lg font-bold">{t.product.attributes}</h2>
            {facts.length === 0 ? (
              <p className="mt-2 text-sm text-ink-500">{t.product.noAttributes}</p>
            ) : (
              <dl className="mt-3 divide-y divide-ink-100 overflow-hidden rounded-2xl bg-white ring-1 ring-ink-100">
                {facts.map(([label, value]) => (
                  <div key={label} className="grid grid-cols-2 gap-4 px-4 py-2.5 text-sm">
                    <dt className="text-ink-500">{label}</dt>
                    <dd className="font-medium text-ink-900 wrap-anywhere">{value}</dd>
                  </div>
                ))}
              </dl>
            )}
          </div>
        </div>
      </div>

      <div className="mt-10">
        <OffersList productId={product.id} unit={product.unit} />
      </div>
    </div>
  );
}
