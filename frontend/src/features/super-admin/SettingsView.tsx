"use client";

import { adminApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { formatDate } from "@/lib/format";
import { useApiQuery } from "@/hooks/useApiQuery";
import { Badge } from "@/components/ui/Badge";
import { Card } from "@/components/ui/Field";
import { QueryState } from "@/features/account/QueryState";

function Rows({ rows }: { rows: [string, string][] }) {
  return (
    <dl className="grid gap-3 text-sm sm:grid-cols-2">
      {rows.map(([label, value]) => (
        <div key={label} className="min-w-0">
          <dt className="text-ink-500">{label}</dt>
          <dd className="font-medium wrap-anywhere">{value}</dd>
        </div>
      ))}
    </dl>
  );
}

/**
 * Read-only platform settings (decision SA16). The API sends no passwords, keys,
 * connection strings or addresses; the frontend version comes from the server.
 */
export function SettingsView({ frontendVersion }: { frontendVersion: string }) {
  const { t, locale } = useI18n();
  const s = t.sa.settings;
  const result = useApiQuery("sa-settings", (signal) => adminApi.settings(signal));
  const version = (v: string) => (v ? v.slice(0, 12) : s.notSet);

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-bold">{t.sa.nav.settings}</h1>
      <p className="max-w-4xl text-sm text-ink-600">{s.intro}</p>
      <QueryState result={result}>
        {(x) => {
          const behind = x.migrations.applied !== x.migrations.expected;
          return (
            <div className="grid gap-4 xl:grid-cols-2">
              <Card title={s.versions}>
                <Rows
                  rows={[
                    [s.backend, version(x.backend_version)],
                    [s.frontend, version(frontendVersion)],
                    [s.environment, x.environment],
                    [s.migrations, format(s.migrationsValue, x.migrations)],
                  ]}
                />
                {behind ? (
                  <p role="alert" className="mt-3 rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-900 ring-1 ring-amber-200">
                    {s.migrationsBehind}
                  </p>
                ) : null}
              </Card>
              <Card title={s.mail}>
                <Rows
                  rows={[
                    [s.mail, s.mailModes[x.mail.mode]],
                    ...(x.mail.mode === "smtp"
                      ? ([
                          [s.host, x.mail.host],
                          [s.port, x.mail.port],
                          [s.tls, x.mail.tls],
                          [s.sentToday, `${x.mail.sent_today} / ${x.mail.daily_limit}`],
                        ] as [string, string][])
                      : []),
                    [s.sms, s.smsModes[x.sms.mode]],
                  ]}
                />
              </Card>
              <section className="rounded-2xl border border-ink-200 bg-white p-4 sm:p-6 xl:col-span-2">
                <h2 className="mb-4 text-lg font-bold">{s.sessions}</h2>
                {x.sa_sessions.length === 0 ? (
                  <p className="text-sm text-ink-500">{s.noSessions}</p>
                ) : (
                  <ul className="divide-y divide-ink-100">
                    {x.sa_sessions.map((v, i) => (
                      <li key={i} className="flex flex-wrap items-center justify-between gap-2 py-3 text-sm">
                        <span className="min-w-0 flex-1 basis-60">
                          <span className="font-semibold wrap-anywhere">{v.full_name}</span>
                          <span className="block text-ink-500">{v.device}</span>
                        </span>
                        <span className="text-ink-500">
                          {format(s.signedIn, { date: formatDate(v.signed_in_at, locale) })} · {format(s.lastSeen, { date: formatDate(v.last_seen_at, locale) })}
                        </span>
                        {v.current ? <Badge>{s.current}</Badge> : null}
                      </li>
                    ))}
                  </ul>
                )}
              </section>
            </div>
          );
        }}
      </QueryState>
    </div>
  );
}
