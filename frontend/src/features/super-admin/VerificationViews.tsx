"use client";

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { useState } from "react";
import { saVerificationApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { formatDate } from "@/lib/format";
import { useApiQuery } from "@/hooks/useApiQuery";
import { REVIEW_STATUSES, type ReviewStatus } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Card } from "@/components/ui/Field";
import { Icon } from "@/components/ui/Icon";
import { EmptyState } from "@/components/ui/StateMessage";
import { Pagination } from "@/features/catalog/Pagination";
import { QueryState } from "@/features/account/QueryState";
import { DocumentList, EventList, RequisitesList, VerificationBadge } from "@/features/account/VerificationParts";
import { SearchBar, Select } from "@/features/admin/parts";

type Filter = { status: ReviewStatus | ""; q: string; page: number };

function filterFrom(params: URLSearchParams): Filter {
  const status = params.get("status") ?? "";
  return {
    status: (REVIEW_STATUSES as string[]).includes(status) ? (status as ReviewStatus) : "",
    q: (params.get("q") ?? "").trim().slice(0, 100),
    page: 1,
  };
}

/** Verification requests for SA: read-only, decisions stay with MRX (decision SA14). */
export function SAVerificationList() {
  const params = useSearchParams();
  return <List key={params.toString()} initial={filterFrom(params)} />;
}

function List({ initial }: { initial: Filter }) {
  const { t, locale } = useI18n();
  const v = t.sa.verification;
  const [f, setF] = useState<Filter>(initial);
  const set = (patch: Partial<Filter>) => setF((prev) => ({ ...prev, page: 1, ...patch }));
  const result = useApiQuery(`sa-verification:${JSON.stringify(f)}`, (signal) => saVerificationApi.list(f, signal));

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-bold">{t.sa.nav.verification}</h1>
      <p className="max-w-4xl text-sm text-ink-600">{v.intro}</p>
      <SearchBar label={v.searchLabel} initial={f.q} onSearch={(q) => set({ q })}>
        <Select label={v.status} value={f.status} onChange={(s) => set({ status: s as Filter["status"] })}>
          <option value="">{t.admin.all}</option>
          {REVIEW_STATUSES.map((s) => (
            <option key={s} value={s}>{t.verification.status[s]}</option>
          ))}
        </Select>
      </SearchBar>
      <QueryState result={result}>
        {(data) =>
          data.items.length === 0 ? (
            <EmptyState title={v.empty} />
          ) : (
            <>
              <p className="text-sm text-ink-500">{format(t.admin.total, { count: data.total })}</p>
              <ul className="space-y-3">
                {data.items.map((r) => (
                  <li key={r.id} className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-ink-200 bg-white p-4">
                    <div className="min-w-0 flex-1 basis-60 space-y-1">
                      <p className="font-semibold wrap-anywhere">{r.company_name}</p>
                      <p className="text-sm text-ink-500">
                        {[r.bin ? `${t.account.bin}: ${r.bin}` : "", r.city, format(t.verification.submission, { n: r.submission_no })].filter(Boolean).join(" · ")}
                      </p>
                      <p className="flex flex-wrap items-center gap-2 text-sm text-ink-500">
                        <VerificationBadge status={r.status} />
                        {r.is_demo ? <Badge tone="demo">{v.demo}</Badge> : null}
                        {r.submitted_at ? <span>{format(t.verification.submittedAt, { date: formatDate(r.submitted_at, locale) })}</span> : null}
                      </p>
                    </div>
                    <Link href={`/account/admin/verification/${r.id}`} className="inline-flex min-h-11 items-center font-semibold text-brand-700 hover:underline">
                      {t.admin.open}
                    </Link>
                  </li>
                ))}
              </ul>
              <Pagination page={data.page} totalPages={data.total_pages} onChange={(page) => setF((prev) => ({ ...prev, page }))} />
            </>
          )
        }
      </QueryState>
    </div>
  );
}

/** One request, read-only: requisites, documents (each opening is written to the journal) and history. */
export function SAVerificationCard({ id }: { id: number }) {
  const { t, locale } = useI18n();
  const v = t.sa.verification;
  const result = useApiQuery(`sa-verification-request:${id}`, (signal) => saVerificationApi.get(id, signal));

  return (
    <div className="space-y-4">
      <Link href="/account/admin/verification" className="text-sm font-semibold text-brand-700 hover:underline">
        {v.back}
      </Link>
      <QueryState result={result}>
        {(r) => (
          <>
            <div className="space-y-2">
              <h1 className="text-2xl font-bold wrap-anywhere">{r.requisites.name}</h1>
              <p className="flex flex-wrap items-center gap-2 text-sm text-ink-500">
                <VerificationBadge status={r.status} />
                {r.is_demo ? <Badge tone="demo">{v.demo}</Badge> : null}
                {format(t.verification.submission, { n: r.submission_no })}
                {r.submitted_at ? <span>{format(t.verification.submittedAt, { date: formatDate(r.submitted_at, locale) })}</span> : null}
                {r.decided_at ? <span>{format(t.verification.decidedAt, { date: formatDate(r.decided_at, locale) })}</span> : null}
              </p>
              <Link href={`/account/admin/companies/${r.company_id}`} className="inline-flex min-h-11 items-center text-sm font-semibold text-brand-700 hover:underline">
                {v.company}
              </Link>
            </div>
            <div role="note" className="flex items-start gap-3 rounded-2xl border border-brand-200 bg-brand-50 p-4 text-sm text-brand-900">
              <Icon name="lock" className="h-5 w-5 shrink-0" />
              <p className="min-w-0 flex-1">{v.readOnly}</p>
            </div>
            {r.comment ? (
              <Card title={t.verification.decision}>
                <p className="text-sm whitespace-pre-line wrap-anywhere">{r.comment}</p>
              </Card>
            ) : null}
            <div className="grid gap-4 xl:grid-cols-2">
              <Card title={t.verification.requisites}>
                <RequisitesList value={r.requisites} />
              </Card>
              <div className="space-y-4">
                <Card title={t.verification.documents}>
                  <p className="mb-2 text-xs text-ink-500">{v.documentsNote}</p>
                  <DocumentList documents={r.documents} url={(doc) => saVerificationApi.documentUrl(id, doc)} />
                </Card>
                <Card title={t.verification.history}>
                  <EventList events={r.events} />
                </Card>
              </div>
            </div>
          </>
        )}
      </QueryState>
    </div>
  );
}
