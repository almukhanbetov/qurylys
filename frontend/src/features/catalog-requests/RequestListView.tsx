"use client";

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { catalogRequestApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { pick } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import { Badge } from "@/components/ui/Badge";
import { ButtonLink } from "@/components/ui/Button";
import { Card } from "@/components/ui/Field";
import { EmptyState } from "@/components/ui/StateMessage";
import { NoCompany } from "@/features/account/CompanyView";
import { useActiveCompany } from "@/features/account/MeContext";
import { QueryState } from "@/features/account/QueryState";
import { FilterTabs } from "@/features/supplier/FilterTabs";
import type { CatalogRequestStatus } from "@/types/api";
import { GtinBadge, KindBadge, RequestBadge } from "./parts";

const STATUSES: CatalogRequestStatus[] = ["draft", "in_review", "needs_changes", "approved", "rejected"];

export function RequestListView() {
  const { t } = useI18n();
  const active = useActiveCompany();
  if (!active) return <NoCompany />;
  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-bold">{t.catalogRequests.title}</h1>
      <p className="text-sm text-ink-600">{t.catalogRequests.intro}</p>
      <div className="flex flex-wrap gap-3">
        <ButtonLink href="/catalog" variant="secondary">{t.catalogRequests.findInCatalog}</ButtonLink>
        {active.role === "owner" && active.is_supplier ? (
          <ButtonLink href="/account/catalog-requests/new">{t.catalogRequests.create}</ButtonLink>
        ) : null}
      </div>
      {active.is_supplier ? <AllowedBrands key={`brands:${active.id}`} id={active.id} /> : null}
      <List key={active.id} id={active.id} />
    </div>
  );
}

/** ?status= in the address filters the list: the supplier menu links to «На модерации» and «Отклонённые». */
function List({ id }: { id: number }) {
  const { t, locale } = useI18n();
  const raw = useSearchParams().get("status") ?? "";
  const status = (STATUSES as string[]).includes(raw) ? raw : "";
  const result = useApiQuery(`catalog-requests:${id}`, (signal) => catalogRequestApi.list(id, signal));
  return (
    <QueryState result={result}>
      {(all) => {
        const list = status ? all.filter((r) => r.status === status) : all;
        return all.length === 0 ? (
          <EmptyState title={t.catalogRequests.empty} />
        ) : (
          <div className="space-y-3">
            <FilterTabs
              label={t.supplier.requestFilters.label}
              base="/account/catalog-requests"
              param="status"
              current={status}
              options={[
                { value: "", label: t.supplier.requestFilters.all, count: all.length },
                ...STATUSES.map((s) => ({ value: s, label: t.catalogRequests.status[s], count: all.filter((r) => r.status === s).length })),
              ]}
            />
            {list.length === 0 ? (
              <EmptyState title={t.supplier.requestFilters.nothing} />
            ) : (
              <ul className="space-y-3">
                {list.map((r) => (
                  <li key={r.id}>
                    <Link
                      href={`/account/catalog-requests/${r.id}`}
                      className="block rounded-2xl border border-ink-200 bg-white p-4 transition-colors hover:border-brand-700"
                    >
                      <p className="font-semibold wrap-anywhere">{pick(locale, r.name_kk, r.name_ru) || t.catalogRequests.unnamed}</p>
                      <p className="text-sm text-ink-500 wrap-anywhere">
                        {[r.catalog_no ? `${t.catalogRequests.catalogNo}: ${r.catalog_no}` : "", r.gtin ? `GTIN: ${r.gtin}` : ""].filter(Boolean).join(" · ")}
                      </p>
                      <p className="mt-2 flex flex-wrap gap-2">
                        <RequestBadge status={r.status} />
                        <KindBadge value={r} />
                        {r.gtin || r.no_gtin_reason ? <GtinBadge value={r} /> : null}
                      </p>
                    </Link>
                  </li>
                ))}
              </ul>
            )}
          </div>
        );
      }}
    </QueryState>
  );
}

/** The brands the supplier may choose in a request (allowed by a reviewer). */
function AllowedBrands({ id }: { id: number }) {
  const { t } = useI18n();
  const c = t.catalogRequests;
  const result = useApiQuery(`company-brands:${id}`, (signal) => catalogRequestApi.brands(id, signal));
  return (
    <Card title={c.allowedBrands}>
      <QueryState result={result}>
        {(list) =>
          list.length === 0 ? (
            <p className="text-sm text-ink-600">{c.allowedBrandsEmpty}</p>
          ) : (
            <ul className="flex flex-wrap gap-2">
              {list.map((b) => (
                <li key={b.id}><Badge tone="muted">{b.name}</Badge></li>
              ))}
            </ul>
          )
        }
      </QueryState>
    </Card>
  );
}
