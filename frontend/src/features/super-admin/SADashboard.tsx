"use client";

import Link from "next/link";
import type { ReactNode } from "react";
import { adminApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import { PLATFORM_PERMISSIONS, type AdminDashboard } from "@/types/api";
import { Icon, type IconName } from "@/components/ui/Icon";
import { Skeleton } from "@/components/ui/Skeleton";
import { QueryState } from "@/features/account/QueryState";
import { useMe } from "@/features/account/MeContext";

type Tile = { label: string; value: number; href?: string; tone?: "warn" | "muted" };

/**
 * SA home: real counts from GET /admin/dashboard. Demo companies and cards are
 * counted apart and shown as demo. Tiles link only to sections that exist.
 */
export function SADashboard() {
  const { t } = useI18n();
  const d = t.sa.dashboard;
  const me = useMe();
  const result = useApiQuery("admin-dashboard", (signal) => adminApi.dashboard(signal));

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-2xl font-bold sm:text-3xl">{format(d.greeting, { name: me.full_name })}</h1>
          <p className="mt-1 text-sm text-ink-600">{d.intro}</p>
        </div>
        <div className="flex flex-wrap gap-2">
          <Quick href="/account/admin/users?status=blocked" icon="lock">{d.quick.blocked}</Quick>
          <Quick href="/account/admin/permissions" icon="shield">{d.quick.permissions}</Quick>
          <Quick href="/account/admin/staff" icon="users">{d.quick.staff}</Quick>
        </div>
      </div>
      <QueryState result={result} loading={<Loading />}>
        {(x) => <Body x={x} />}
      </QueryState>
    </div>
  );
}

function Loading() {
  const { t } = useI18n();
  return (
    <div role="status" className="grid gap-4 md:grid-cols-2 2xl:grid-cols-3">
      <span className="sr-only">{t.common.loading}</span>
      {[0, 1, 2, 3, 4, 5].map((i) => (
        <Skeleton key={i} className="h-48 w-full rounded-2xl" />
      ))}
    </div>
  );
}

function Body({ x }: { x: AdminDashboard }) {
  const { t } = useI18n();
  const d = t.sa.dashboard;
  const a = t.admin;
  const users = "/account/admin/users";

  return (
    <div className="space-y-4">
      {x.access.sa <= 1 ? (
        <div role="note" className="flex flex-wrap items-start gap-3 rounded-2xl border border-amber-300 bg-amber-50 p-4 text-sm text-amber-900">
          <Icon name="alert" className="h-5 w-5 shrink-0" />
          <p className="min-w-0 flex-1 basis-60">{d.lastSA}</p>
          <Link href={`${users}?access=sa`} className="font-semibold underline">
            {d.lastSALink}
          </Link>
        </div>
      ) : null}

      <div className="grid gap-4 md:grid-cols-2 2xl:grid-cols-3">
        <Group title={d.groups.users} icon="users" href={users}>
          {[
            { label: d.users.total, value: x.users.total, href: users },
            { label: d.users.active, value: x.users.active, href: `${users}?status=active` },
            { label: d.users.blocked, value: x.users.blocked, href: `${users}?status=blocked`, tone: x.users.blocked > 0 ? "warn" : undefined },
            { label: d.users.new7d, value: x.users.new_7d },
            { label: d.users.withoutCompany, value: x.users.without_company, href: `${users}?membership=without` },
          ]}
        </Group>

        <Group title={d.groups.access} icon="shield" href="/account/admin/permissions">
          {[
            { label: a.roles.sa, value: x.access.sa, href: `${users}?access=sa`, tone: x.access.sa <= 1 ? "warn" : undefined },
            { label: a.roles.mrx, value: x.access.mrx, href: `${users}?access=mrx` },
            ...PLATFORM_PERMISSIONS.map((p) => ({ label: a.permissions[p], value: x.access.permissions[p] ?? 0, href: `${users}?access=${p}` })),
          ]}
        </Group>

        <Group title={d.groups.companies} icon="store" href="/account/admin/companies">
          {[
            { label: d.companies.total, value: x.companies.total },
            { label: d.companies.buyers, value: x.companies.buyers },
            { label: d.companies.suppliers, value: x.companies.suppliers },
            { label: d.companies.verified, value: x.companies.verified },
            { label: d.companies.suspended, value: x.companies.suspended, tone: x.companies.suspended > 0 ? "warn" : undefined },
            { label: d.companies.demo, value: x.companies.demo, tone: "muted" },
          ]}
        </Group>

        <Group title={d.groups.verification} icon="clipboard" href="/account/admin/verification?status=in_review" note={d.verificationNote}>
          {[
            { label: d.verification.inReview, value: x.verification.in_review, tone: x.verification.in_review > 0 ? "warn" : undefined },
            { label: d.verification.needsChanges, value: x.verification.needs_changes },
          ]}
        </Group>

        <Group title={d.groups.catalog} icon="box" href="/account/admin/products">
          {[
            { label: d.catalog.requests, value: x.catalog.requests_in_review, tone: x.catalog.requests_in_review > 0 ? "warn" : undefined },
            { label: d.catalog.cards, value: x.catalog.cards },
            { label: d.catalog.needsReview, value: x.catalog.cards_needs_review },
            { label: d.catalog.blocked, value: x.catalog.cards_blocked },
            { label: d.catalog.publicOffers, value: x.catalog.public_offers },
            { label: d.catalog.demoCards, value: x.catalog.demo_cards, tone: "muted" },
          ]}
        </Group>

        <section className="flex min-w-0 flex-col rounded-2xl border border-ink-200 bg-white p-5">
          <h2 className="flex items-center gap-2 font-bold text-ink-900">
            <Icon name="lock" className="h-5 w-5 text-brand-700" />
            {d.groups.security}
          </h2>
          <ul className="mt-3 space-y-2 text-sm text-ink-700">
            {d.securityPoints.map((s) => (
              <li key={s} className="flex gap-2">
                <Icon name="check" className="mt-0.5 h-4 w-4 shrink-0 text-brand-700" />
                <span>{s}</span>
              </li>
            ))}
          </ul>
        </section>
      </div>
      <p className="text-xs text-ink-500">{d.demoNote}</p>
    </div>
  );
}

function Group({ title, icon, href, note, children }: { title: string; icon: IconName; href?: string; note?: string; children: Tile[] }) {
  const { t } = useI18n();
  return (
    <section className="flex min-w-0 flex-col rounded-2xl border border-ink-200 bg-white p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="flex items-center gap-2 font-bold text-ink-900">
          <Icon name={icon} className="h-5 w-5 text-brand-700" />
          {title}
        </h2>
        {href ? (
          <Link href={href} className="inline-flex min-h-10 items-center gap-1 text-sm font-semibold text-brand-700 hover:underline">
            {t.sa.dashboard.open}
            <Icon name="chevronRight" className="h-4 w-4" />
          </Link>
        ) : null}
      </div>
      <ul className="mt-3 grid grid-cols-2 gap-2">
        {children.map((c) => (
          <Stat key={c.label} tile={c} />
        ))}
      </ul>
      {note ? <p className="mt-3 text-xs text-ink-500">{note}</p> : null}
    </section>
  );
}

function Stat({ tile }: { tile: Tile }) {
  const tone = tile.tone === "warn" ? "bg-amber-50 text-amber-900" : tile.tone === "muted" ? "bg-ink-50 text-ink-500" : "bg-brand-50 text-ink-900";
  const body = (
    <>
      <span className="block text-xs leading-snug">{tile.label}</span>
      <span className="mt-1 block text-2xl font-extrabold tabular-nums">{tile.value}</span>
    </>
  );
  const box = `block h-full rounded-xl p-3 ${tone}`;
  return tile.href ? (
    <li>
      <Link href={tile.href} className={`${box} ring-brand-600 hover:ring-1 focus-visible:outline-2 focus-visible:outline-brand-600`}>
        {body}
      </Link>
    </li>
  ) : (
    <li className={box}>{body}</li>
  );
}

function Quick({ href, icon, children }: { href: string; icon: IconName; children: ReactNode }) {
  return (
    <Link
      href={href}
      className="inline-flex min-h-11 items-center gap-2 rounded-xl border border-ink-200 bg-white px-4 text-sm font-semibold text-brand-800 hover:border-brand-700"
    >
      <Icon name={icon} className="h-4 w-4" />
      {children}
    </Link>
  );
}
