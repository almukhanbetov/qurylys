"use client";

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { useState, type ReactNode } from "react";
import { adminApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import { formatDate } from "@/lib/format";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useSubmit } from "@/hooks/useSubmit";
import type { AdminCompanyFilter, AdminCompanyItem, AdminNamed, VerificationStatus } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";
import { Alert, Card } from "@/components/ui/Field";
import { EmptyState } from "@/components/ui/StateMessage";
import { Pagination } from "@/features/catalog/Pagination";
import { QueryState } from "@/features/account/QueryState";
import { VerificationBadge } from "@/features/account/VerificationParts";
import { SearchBar, Select } from "./parts";

function CompanyBadges({ c }: { c: AdminCompanyItem }) {
  const { t } = useI18n();
  const a = t.admin;
  return (
    <span className="flex flex-wrap gap-2">
      {c.is_buyer ? <Badge tone="muted">{a.companies.buyer}</Badge> : null}
      {c.is_supplier ? <Badge tone="muted">{a.companies.supplier}</Badge> : null}
      <Badge tone={c.verification === "approved" ? "brand" : "muted"}>{t.verification.status[c.verification]}</Badge>
      {c.status === "suspended" ? <Badge tone="danger">{a.companies.suspended}</Badge> : null}
      {c.is_demo ? <Badge tone="demo">{a.user.demo}</Badge> : null}
    </span>
  );
}

const VERIFICATION: readonly VerificationStatus[] = ["none", "draft", "in_review", "needs_changes", "rejected", "approved", "reverification"];

/** The filter a link may open with (?q=, ?type=, ?status=, ?verification=, ?demo=); unknown values are ignored. */
function filterFrom(params: URLSearchParams): AdminCompanyFilter {
  const pick = <T extends string>(name: string, allowed: readonly string[]) => {
    const v = params.get(name) ?? "";
    return (allowed.includes(v) ? v : "") as T;
  };
  return {
    q: (params.get("q") ?? "").trim().slice(0, 100),
    type: pick<AdminCompanyFilter["type"]>("type", ["buyer", "supplier"]),
    status: pick<AdminCompanyFilter["status"]>("status", ["active", "suspended"]),
    verification: pick<AdminCompanyFilter["verification"]>("verification", VERIFICATION),
    demo: pick<AdminCompanyFilter["demo"]>("demo", ["real", "demo"]),
    page: 1,
  };
}

/** Companies with filters; a new link starts over. */
export function CompaniesView() {
  const params = useSearchParams();
  return <CompaniesList key={params.toString()} initial={filterFrom(params)} />;
}

function CompaniesList({ initial }: { initial: AdminCompanyFilter }) {
  const { t } = useI18n();
  const a = t.admin;
  const s = t.sa.companies;
  const [f, setF] = useState<AdminCompanyFilter>(initial);
  const set = (patch: Partial<AdminCompanyFilter>) => setF((prev) => ({ ...prev, page: 1, ...patch }));
  const result = useApiQuery(`admin-companies:${JSON.stringify(f)}`, (signal) => adminApi.companies(f, signal));

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-bold">{a.sections.companies}</h1>
      <p className="max-w-4xl text-sm text-ink-600">{s.intro}</p>
      <SearchBar label={s.searchLabel} initial={f.q} onSearch={(q) => set({ q })}>
        <Select label={s.type} value={f.type} onChange={(v) => set({ type: v as AdminCompanyFilter["type"] })}>
          <option value="">{a.all}</option>
          <option value="buyer">{s.typeOptions.buyer}</option>
          <option value="supplier">{s.typeOptions.supplier}</option>
        </Select>
        <Select label={s.verification} value={f.verification} onChange={(v) => set({ verification: v as AdminCompanyFilter["verification"] })}>
          <option value="">{a.all}</option>
          {VERIFICATION.map((v) => (
            <option key={v} value={v}>{t.verification.status[v]}</option>
          ))}
        </Select>
        <Select label={s.status} value={f.status} onChange={(v) => set({ status: v as AdminCompanyFilter["status"] })}>
          <option value="">{a.all}</option>
          <option value="active">{s.statusOptions.active}</option>
          <option value="suspended">{s.statusOptions.suspended}</option>
        </Select>
        <Select label={s.data} value={f.demo} onChange={(v) => set({ demo: v as AdminCompanyFilter["demo"] })}>
          <option value="">{a.all}</option>
          <option value="real">{s.demoOptions.real}</option>
          <option value="demo">{s.demoOptions.demo}</option>
        </Select>
      </SearchBar>
      <QueryState result={result}>
        {(data) =>
          data.items.length === 0 ? (
            <EmptyState title={a.companies.empty} />
          ) : (
            <>
              <p className="text-sm text-ink-500">{format(a.total, { count: data.total })}</p>
              <ul className="space-y-3">
                {data.items.map((c) => (
                  <li key={c.id} className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-ink-200 bg-white p-4">
                    <div className="min-w-0 flex-1 basis-60 space-y-1">
                      <p className="font-semibold wrap-anywhere">{c.name}</p>
                      <p className="text-sm text-ink-500">
                        {[c.bin ? `${t.account.bin}: ${c.bin}` : "", c.city ?? "", format(a.companies.members, { count: c.member_count })].filter(Boolean).join(" · ")}
                      </p>
                      <CompanyBadges c={c} />
                    </div>
                    <Link href={`/account/admin/companies/${c.id}`} className="inline-flex min-h-11 items-center font-semibold text-brand-700 hover:underline">
                      {a.open}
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

function Fields({ rows }: { rows: [string, ReactNode][] }) {
  const { t } = useI18n();
  return (
    <dl className="grid gap-3 text-sm sm:grid-cols-2">
      {rows.map(([label, value]) => (
        <div key={label} className="min-w-0">
          <dt className="text-ink-500">{label}</dt>
          <dd className="font-medium wrap-anywhere">{value === "" || value === null || value === undefined ? t.account.notSet : value}</dd>
        </div>
      ))}
    </dl>
  );
}

/**
 * The company card for SA (decision SA14): requisites, contacts, members and
 * activity counts. Verification documents open only from the request, read-only.
 */
export function CompanyCardView({ id }: { id: number }) {
  const { t, locale } = useI18n();
  const a = t.admin;
  const s = t.sa.companies;
  const acc = t.account;
  const result = useApiQuery(`admin-company:${id}`, (signal) => adminApi.company(id, signal));
  const named = (n: AdminNamed | null) => (n ? `${n.code} — ${pick(locale, n.name_kk, n.name_ru)}` : "");
  return (
    <div className="space-y-4">
      <Link href="/account/admin/companies" className="text-sm font-semibold text-brand-700 hover:underline">
        {a.back}
      </Link>
      <QueryState result={result}>
        {(c) => {
          const request = c.submitted_request_id;
          return (
            <>
              <div className="space-y-2">
                <h1 className="text-2xl font-bold wrap-anywhere">{c.name}</h1>
                <CompanyBadges c={c} />
                <p className="text-sm text-ink-500">
                  {format(s.created, { date: formatDate(c.created_at, locale) })} · {format(s.updated, { date: formatDate(c.updated_at, locale) })}
                </p>
              </div>
              <div className="grid gap-4 xl:grid-cols-2">
                <Card title={s.requisites}>
                  <Fields
                    rows={[
                      [acc.name, c.name],
                      [acc.bin, c.bin],
                      [acc.legalForm, c.legal_form ? (acc.legalForms as Record<string, string>)[c.legal_form] ?? c.legal_form : ""],
                      [acc.commercialName, c.commercial_name],
                      [acc.oked, named(c.oked)],
                      [acc.vatPayer, c.vat_payer == null ? "" : c.vat_payer ? acc.vat.yes : acc.vat.no],
                      [acc.taxRegime, c.tax_regime ? pick(locale, c.tax_regime.name_kk, c.tax_regime.name_ru) : ""],
                      [s.kato, named(c.kato)],
                      [acc.city, c.city],
                      [acc.legalAddress, c.legal_address],
                      [acc.actualAddress, c.actual_address],
                      [s.slug, c.slug],
                    ]}
                  />
                </Card>
                <div className="space-y-4">
                  <Card title={s.contacts}>
                    <Fields
                      rows={[
                        [acc.representative, c.representative_name],
                        [acc.contactPosition, c.contact_position ? (acc.positions as Record<string, string>)[c.contact_position] ?? c.contact_position : ""],
                        [acc.workPhone, c.work_phone],
                        [acc.contactEmail, c.contact_email],
                      ]}
                    />
                  </Card>
                  <Card title={s.verificationTitle}>
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <VerificationBadge status={c.verification} />
                      {request ? (
                        <Link href={`/account/admin/verification/${request}`} className="inline-flex min-h-11 items-center font-semibold text-brand-700 hover:underline">
                          {s.openRequest}
                        </Link>
                      ) : (
                        <p className="text-sm text-ink-500">{s.noRequest}</p>
                      )}
                    </div>
                  </Card>
                  <Card title={s.activity}>
                    <Fields
                      rows={[
                        [s.offers, format(s.offersValue, c.offers)],
                        [s.requests, format(s.requestsValue, c.catalog_requests)],
                      ]}
                    />
                    <Link href={`/account/admin/audit?company=${c.id}`} className="mt-3 inline-flex min-h-11 items-center text-sm font-semibold text-brand-700 hover:underline">
                      {s.journal}
                    </Link>
                  </Card>
                </div>
              </div>
              <CompanyWork c={c} onChanged={result.retry} />
              <Card title={format(a.companies.members, { count: c.members.length })}>
                {c.members.length === 0 ? (
                  <p className="text-sm text-ink-500">{a.companies.noMembers}</p>
                ) : (
                  <ul className="divide-y divide-ink-100">
                    {c.members.map((m) => (
                      <li key={m.user_id} className="flex flex-wrap items-center justify-between gap-2 py-3 text-sm">
                        <span className="min-w-0 flex-1 basis-60 wrap-anywhere">
                          <Link href={`/account/admin/users/${m.user_id}`} className="font-semibold text-brand-700 hover:underline">
                            {m.full_name}
                          </Link>
                          <span className="block text-ink-500">{[m.email, m.phone].filter(Boolean).join(" · ")}</span>
                          <span className="block text-ink-500">{format(a.user.joined, { date: formatDate(m.joined_at, locale) })}</span>
                        </span>
                        <span className="flex flex-wrap gap-2">
                          {m.user_status === "blocked" ? <Badge tone="danger">{s.blocked}</Badge> : null}
                          <Badge>{m.role === "owner" ? t.account.owner : t.account.employee}</Badge>
                        </span>
                      </li>
                    ))}
                  </ul>
                )}
              </Card>
            </>
          );
        }}
      </QueryState>
    </div>
  );
}

/** Suspending stops every change by the company and its public offers; demo companies belong to the seed. */
function CompanyWork({ c, onChanged }: { c: AdminCompanyItem; onChanged: () => void }) {
  const { t } = useI18n();
  const a = t.admin.companies;
  const { pending, error, run } = useSubmit();
  const suspended = c.status === "suspended";

  return (
    <Card title={a.work}>
      {error ? <div className="mb-3"><Alert>{error}</Alert></div> : null}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="min-w-0 flex-1 basis-60 text-sm">
          <p>
            <Badge tone={suspended ? "danger" : "brand"}>{suspended ? a.suspended : a.active}</Badge>
          </p>
          <p className="mt-2 text-ink-500">{c.is_demo ? a.demoNote : a.workText}</p>
        </div>
        {c.is_demo ? null : (
          <Button
            variant="secondary"
            disabled={pending}
            onClick={() => {
              if (!suspended && !window.confirm(format(a.confirmSuspend, { name: c.name }))) return;
              void run(() => adminApi.setCompanySuspended(c.id, !suspended)).then((ok) => {
                if (ok) onChanged();
              });
            }}
          >
            {suspended ? a.resume : a.suspend}
          </Button>
        )}
      </div>
    </Card>
  );
}
