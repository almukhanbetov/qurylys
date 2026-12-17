"use client";

import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { api } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { useApiQuery } from "@/hooks/useApiQuery";
import { EmptyState } from "@/components/ui/StateMessage";
import { ProductsGrid } from "@/features/public/BrandsView";

/** The supplier's public offers, one card each, at this supplier's own retail price. */
export function SupplierProducts({ supplierId }: { supplierId: number }) {
  const { t, locale } = useI18n();
  const sp = useSearchParams();
  const router = useRouter();
  const pathname = usePathname();
  const pageRaw = Number(sp.get("page"));
  const page = Number.isInteger(pageRaw) && pageRaw > 1 ? pageRaw : 1;
  const query = { supplier: supplierId, page, pageSize: 12 };
  const result = useApiQuery(`supplier-products:${supplierId}:${page}`, (signal) => api.products(query, signal));
  return (
    <ProductsGrid
      result={result}
      locale={locale}
      t={t}
      empty={<EmptyState title={t.suppliersPage.noAssortmentTitle} text={t.suppliersPage.noAssortment} />}
      onPage={(p) => router.push(pathname + (p > 1 ? `?page=${p}` : ""), { scroll: true })}
    />
  );
}
