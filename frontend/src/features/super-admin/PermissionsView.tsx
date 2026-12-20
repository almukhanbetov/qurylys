"use client";

import Link from "next/link";
import { adminApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import { PLATFORM_PERMISSIONS, type PlatformPermission, type PlatformRole } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Icon } from "@/components/ui/Icon";
import { QueryState } from "@/features/account/QueryState";

type Access = { key: PlatformRole | PlatformPermission; kind: "role" | "permission" };

const ACCESS: Access[] = [
  { key: "sa", kind: "role" },
  { key: "mrx", kind: "role" },
  ...PLATFORM_PERMISSIONS.map((p) => ({ key: p, kind: "permission" as const })),
];

/**
 * Platform roles and permissions that work now, with their holders. They are
 * granted and revoked only on the user page (every change is audited); the
 * planned roles of the spec are in «Роли» and cannot be granted.
 */
export function PermissionsView() {
  const { t } = useI18n();
  const p = t.sa.permissionsPage;
  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-bold">{t.admin.sections.permissions}</h1>
      <p className="max-w-4xl text-sm text-ink-600">{p.intro}</p>
      <div className="grid gap-4 xl:grid-cols-2">
        {ACCESS.map((a) => (
          <Holders key={a.key} access={a} />
        ))}
      </div>
    </div>
  );
}

function Holders({ access }: { access: Access }) {
  const { t } = useI18n();
  const a = t.admin;
  const p = t.sa.permissionsPage;
  const result = useApiQuery(`admin-holders:${access.key}`, (signal) =>
    adminApi.users({ q: "", access: access.key, membership: "", status: "", page: 1 }, signal),
  );
  const name = access.kind === "role" ? a.roles[access.key as PlatformRole] : a.permissions[access.key as PlatformPermission];
  const text = access.kind === "role" ? p.roleText[access.key as PlatformRole] : a.permissionText[access.key as PlatformPermission];
  const all = `/account/admin/users?access=${access.key}`;

  return (
    <section className="flex min-w-0 flex-col rounded-2xl border border-ink-200 bg-white p-5" aria-labelledby={`access-${access.key}`}>
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="min-w-0 flex-1 basis-60">
          <h2 id={`access-${access.key}`} className="font-bold text-ink-900">{name}</h2>
          <p className="mt-1 text-sm text-ink-600">{text}</p>
        </div>
        <Badge tone={access.kind === "role" ? "brand" : "attention"}>{access.kind === "role" ? p.kindRole : p.kindPermission}</Badge>
      </div>
      <div className="mt-4 flex-1">
        <QueryState result={result}>
          {(d) =>
            d.items.length === 0 ? (
              <p className="rounded-xl bg-ink-50 p-3 text-sm text-ink-600">{p.none}</p>
            ) : (
              <>
                <p className="text-sm font-semibold text-ink-700">{format(p.holders, { count: d.total })}</p>
                <ul className="mt-2 divide-y divide-ink-100">
                  {d.items.map((u) => (
                    <li key={u.id} className="flex items-center justify-between gap-3 py-2">
                      <div className="min-w-0">
                        <p className="truncate font-medium">{u.full_name}</p>
                        <p className="truncate text-xs text-ink-500">{u.email ?? u.phone}</p>
                      </div>
                      {u.status === "blocked" ? <Badge tone="danger">{a.users.statusOptions.blocked}</Badge> : null}
                      <Link
                        href={`/account/admin/users/${u.id}`}
                        className="inline-flex min-h-10 shrink-0 items-center gap-1 text-sm font-semibold text-brand-700 hover:underline"
                      >
                        {p.manage}
                        <Icon name="chevronRight" className="h-4 w-4" />
                      </Link>
                    </li>
                  ))}
                </ul>
                {d.total > d.items.length ? (
                  <Link href={all} className="mt-2 inline-flex min-h-10 items-center text-sm font-semibold text-brand-700 hover:underline">
                    {format(p.showAll, { count: d.total })}
                  </Link>
                ) : null}
              </>
            )
          }
        </QueryState>
      </div>
      <p className="mt-3 border-t border-ink-100 pt-3 text-xs text-ink-500">{access.key === "sa" ? p.saNote : p.grantNote}</p>
    </section>
  );
}
