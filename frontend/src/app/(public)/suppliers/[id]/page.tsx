import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { cache, Suspense } from "react";
import { getI18n } from "@/lib/i18n/server";
import { api, ApiError } from "@/lib/api";
import { Badge } from "@/components/ui/Badge";
import { Breadcrumbs } from "@/features/public/Breadcrumbs";
import { ButtonLink } from "@/components/ui/Button";
import { supplierName } from "@/lib/suppliers";
import { SupplierFacts, SupplierLogo } from "@/features/suppliers/SupplierCard";
import { SupplierProducts } from "@/features/suppliers/SupplierProducts";

export const dynamic = "force-dynamic";

type Props = { params: Promise<{ id: string }> };

/**
 * The same 404 for a missing, unverified, buyer-only, suspended or demo
 * company: a direct link discloses nothing.
 */
const loadSupplier = cache(async (rawId: string) => {
  const id = Number(rawId);
  if (!Number.isSafeInteger(id) || id < 1) notFound();
  try {
    return await api.supplier(id);
  } catch (err) {
    if (err instanceof ApiError && (err.status === 404 || err.status === 400)) notFound();
    throw err;
  }
});

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const supplier = await loadSupplier((await params).id);
  return { title: supplierName(supplier) };
}

export default async function SupplierPage({ params }: Props) {
  const { t, locale } = await getI18n();
  const s = t.suppliersPage;
  const supplier = await loadSupplier((await params).id);
  const name = supplierName(supplier);
  return (
    <div className="mx-auto max-w-[1600px] space-y-6 px-4 py-8 sm:px-6">
      <Breadcrumbs items={[{ href: "/", label: t.product.breadcrumbHome }, { href: "/suppliers", label: s.title }, { label: name }]} />
      <section className="flex flex-col gap-5 rounded-2xl border border-ink-200 bg-white p-5 sm:flex-row sm:p-6">
        <SupplierLogo className="h-20 w-20 sm:h-24 sm:w-24" />
        <div className="min-w-0 flex-1 space-y-3">
          <div>
            <h1 className="text-2xl font-bold wrap-anywhere sm:text-3xl">{name}</h1>
            {name !== supplier.name ? <p className="mt-1 text-ink-600 wrap-anywhere">{supplier.name}</p> : null}
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {supplier.verified ? <Badge>{s.verified}</Badge> : null}
            {supplier.is_new ? <span title={s.newHint} className="inline-flex"><Badge tone="muted">{s.isNew}</Badge></span> : null}
          </div>
          <SupplierFacts supplier={supplier} t={t} locale={locale} className="flex flex-col gap-x-6 gap-y-2 sm:flex-row sm:flex-wrap" />
          <p className="max-w-3xl text-xs text-ink-500">{s.verifiedNote} {s.publicFields}</p>
        </div>
        {supplier.product_count > 0 ? (
          <ButtonLink href={`/catalog?supplier=${supplier.id}`} className="sm:self-start">{s.viewProducts}</ButtonLink>
        ) : null}
      </section>
      <section className="space-y-3">
        <div>
          <h2 className="text-lg font-bold">{s.assortment}</h2>
          <p className="mt-1 text-sm text-ink-500">{s.assortmentText}</p>
        </div>
        <Suspense>
          <SupplierProducts supplierId={supplier.id} />
        </Suspense>
      </section>
    </div>
  );
}
