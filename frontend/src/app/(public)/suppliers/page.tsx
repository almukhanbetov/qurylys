import type { Metadata } from "next";
import { Suspense } from "react";
import { getI18n } from "@/lib/i18n/server";
import { api } from "@/lib/api";
import { Icon, type IconName } from "@/components/ui/Icon";
import { Breadcrumbs } from "@/features/public/Breadcrumbs";
import { SuppliersView } from "@/features/suppliers/SuppliersView";

export const dynamic = "force-dynamic";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: t.suppliersPage.title };
}

export default async function SuppliersPage() {
  const { t } = await getI18n();
  const p = t.suppliersPage;
  // Independent requests: a failed one hides its own figures or filter; the
  // browser loads the list itself.
  const [facetsResult, brandsResult, treeResult] = await Promise.allSettled([api.supplierFacets(), api.catalogBrands(), api.categoryTree()]);
  const facets = facetsResult.status === "fulfilled" ? facetsResult.value : null;
  const brands = brandsResult.status === "fulfilled" ? brandsResult.value : [];

  const all: { key: keyof typeof p.stats; icon: IconName; value?: number }[] = [
    { key: "suppliers", icon: "shield", value: facets?.suppliers },
    { key: "brands", icon: "tag", value: brands.length },
    { key: "products", icon: "box", value: facets?.products },
  ];
  // Only real figures: an unknown or zero one is left out.
  const stats = all.filter((s) => s.value);

  return (
    <div className="mx-auto max-w-[1600px] space-y-5 px-4 py-6 sm:px-6">
      <Breadcrumbs items={[{ href: "/", label: t.product.breadcrumbHome }, { label: p.title }]} />
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="flex items-center gap-4">
          <span aria-hidden="true" className="grid h-14 w-14 shrink-0 place-items-center rounded-2xl bg-brand-100 text-brand-700 sm:h-16 sm:w-16">
            <Icon name="store" className="h-8 w-8" />
          </span>
          <div>
            <h1 className="text-2xl font-bold sm:text-3xl">{p.title}</h1>
            <p className="mt-1 text-sm text-ink-500 sm:text-base">{p.subtitle}</p>
          </div>
        </div>
        {stats.length > 0 ? (
          <dl id="suppliers-stats" className="flex w-full divide-x divide-ink-200 rounded-2xl border border-ink-200 bg-white py-3 md:w-auto">
            {stats.map((s) => (
              <div key={s.key} className="flex flex-1 items-center gap-3 px-3 sm:px-5 max-sm:flex-col max-sm:gap-1 max-sm:text-center">
                <Icon name={s.icon} className="h-7 w-7 shrink-0 text-brand-700" />
                <div className="flex flex-col-reverse">
                  <dt className="text-xs text-ink-600">{p.stats[s.key]}</dt>
                  <dd className="text-xl font-extrabold leading-tight text-ink-900">{s.value?.toLocaleString("ru-RU")}</dd>
                </div>
              </div>
            ))}
          </dl>
        ) : null}
      </div>
      <Suspense>
        <SuppliersView facets={facets} brands={brands} categories={treeResult.status === "fulfilled" ? treeResult.value : []} />
      </Suspense>
    </div>
  );
}
