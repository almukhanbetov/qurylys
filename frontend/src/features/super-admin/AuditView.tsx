"use client";

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { useState } from "react";
import { adminApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import { AUDIT_SOURCES, type AuditEntry, type AuditFilter, type AuditSource } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";
import { Field } from "@/components/ui/Field";
import { EmptyState } from "@/components/ui/StateMessage";
import { Pagination } from "@/features/catalog/Pagination";
import { QueryState } from "@/features/account/QueryState";
import { Select } from "@/features/admin/parts";

const ID = /^[1-9]\d{0,15}$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const ACTION = /^[a-z_]+(\.[a-z_]+)+$/;
const SHOWN = /^(\d{2})\.(\d{2})\.(\d{4})$/;

/**
 * The journal shows dates as dd.mm.yyyy, hh:mm in Almaty time in both
 * languages (only here: other pages keep formatDate).
 */
const stamp = new Intl.DateTimeFormat("ru-RU", {
  day: "2-digit",
  month: "2-digit",
  year: "numeric",
  hour: "2-digit",
  minute: "2-digit",
  timeZone: "Asia/Almaty",
});

/** YYYY-MM-DD (the API and the address) to dd.mm.yyyy (the field). */
function toField(day: string): string {
  return day ? day.split("-").reverse().join(".") : "";
}

/** dd.mm.yyyy to YYYY-MM-DD; null when it is not a real calendar day. */
function fromField(v: string): string | null {
  const m = SHOWN.exec(v);
  if (!m) return null;
  const [, d = "", mo = "", y = ""] = m;
  const t = new Date(Date.UTC(+y, +mo - 1, +d));
  if (t.getUTCFullYear() !== +y || t.getUTCMonth() !== +mo - 1 || t.getUTCDate() !== +d) return null;
  return `${y}-${mo}-${d}`;
}

/** The filter a link may open with (?source=, ?action=, ?user=, ?company=, ?from=, ?to=); bad values are dropped. */
function filterFrom(params: URLSearchParams): AuditFilter {
  const get = (name: string, re: RegExp) => {
    const v = (params.get(name) ?? "").trim();
    return re.test(v) ? v : "";
  };
  const source = params.get("source") ?? "";
  return {
    source: (AUDIT_SOURCES as readonly string[]).includes(source) ? (source as AuditSource) : "",
    action: get("action", ACTION).slice(0, 64),
    user: get("user", ID),
    company: get("company", ID),
    from: get("from", DAY),
    to: get("to", DAY),
    page: 1,
  };
}

/**
 * The journal (decision SA15): security, verification and catalogue events;
 * supplier offers only with their own filter. Reading it is itself written by
 * the API, an identical view at most once a minute.
 */
export function AuditView() {
  const params = useSearchParams();
  return <Journal key={params.toString()} initial={filterFrom(params)} />;
}

function Journal({ initial }: { initial: AuditFilter }) {
  const { t } = useI18n();
  const j = t.sa.audit;
  const [f, setF] = useState<AuditFilter>(initial);
  const [source, setSource] = useState<AuditFilter["source"]>(initial.source);
  // Controlled: the option list arrives later and must not reset the choice.
  const [action, setAction] = useState(initial.action);
  const result = useApiQuery(`sa-audit:${JSON.stringify(f)}`, (signal) => adminApi.audit(f, signal));
  const actions = useApiQuery("sa-audit-actions", (signal) => adminApi.auditActions(signal));
  const choices = (actions.data ?? []).filter((a) => (source ? a.source === source : a.source !== "offers"));
  const label = (action: string) => (j.actions as Record<string, string>)[action] ?? action;

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-bold">{t.sa.nav.journal}</h1>
      <p className="max-w-4xl text-sm text-ink-600">{j.intro}</p>
      <form
        key={JSON.stringify(f)}
        className="grid gap-3 rounded-2xl border border-ink-200 bg-white p-4 sm:grid-cols-2 lg:grid-cols-4 lg:items-end"
        onSubmit={(e) => {
          e.preventDefault();
          const form = e.currentTarget;
          const d = new FormData(form);
          const s = (name: string) => String(d.get(name) ?? "").trim();
          const days: Record<"from" | "to", string> = { from: "", to: "" };
          for (const name of ["from", "to"] as const) {
            const input = form.elements.namedItem(name) as HTMLInputElement;
            const v = s(name);
            const day = v ? fromField(v) : "";
            if (day === null) {
              input.setCustomValidity(j.badDate);
              input.reportValidity();
              return;
            }
            days[name] = day;
          }
          setF({ source, action, user: s("user"), company: s("company"), ...days, page: 1 });
        }}
      >
        <Select
          label={j.source}
          value={source}
          onChange={(v) => {
            setSource(v as AuditFilter["source"]);
            setAction("");
          }}
        >
          <option value="">{j.allSources}</option>
          {AUDIT_SOURCES.map((s) => (
            <option key={s} value={s}>{j.sources[s]}</option>
          ))}
        </Select>
        <label className="block min-w-0 text-sm font-medium text-ink-900">
          {j.action}
          <select
            name="action"
            value={action}
            onChange={(e) => setAction(e.target.value)}
            className="mt-1 h-11 w-full rounded-xl border border-ink-300 bg-white px-3 text-base text-ink-900 focus:border-brand-700 focus:outline-none focus:ring-2 focus:ring-brand-200"
          >
            <option value="">{j.allActions}</option>
            {action && !choices.some((a) => a.action === action) ? <option value={action}>{label(action)}</option> : null}
            {choices.map((a) => (
              <option key={`${a.source}:${a.action}`} value={a.action}>{label(a.action)}</option>
            ))}
          </select>
        </label>
        <Field label={j.user} name="user" inputMode="numeric" pattern="[1-9][0-9]{0,15}" defaultValue={f.user} />
        <Field label={j.company} name="company" inputMode="numeric" pattern="[1-9][0-9]{0,15}" defaultValue={f.company} />
        <Field label={j.from} name="from" inputMode="numeric" maxLength={10} placeholder={j.datePlaceholder} defaultValue={toField(f.from)} onInput={(e) => e.currentTarget.setCustomValidity("")} />
        <Field label={j.to} name="to" inputMode="numeric" maxLength={10} placeholder={j.datePlaceholder} defaultValue={toField(f.to)} onInput={(e) => e.currentTarget.setCustomValidity("")} />
        <div className="flex gap-2 sm:col-span-2">
          <Button type="submit" className="h-11 flex-1">{j.apply}</Button>
          <Button
            type="button"
            variant="secondary"
            className="h-11 flex-1"
            onClick={() => {
              setSource("");
              setAction("");
              setF({ source: "", action: "", user: "", company: "", from: "", to: "", page: 1 });
            }}
          >
            {j.reset}
          </Button>
        </div>
      </form>
      <p className="text-xs text-ink-500">{j.period}</p>
      <QueryState result={result}>
        {(data) =>
          data.items.length === 0 ? (
            <EmptyState title={j.empty} />
          ) : (
            <>
              <p className="text-sm text-ink-500">{format(t.admin.total, { count: data.total })}</p>
              <ol className="divide-y divide-ink-100 rounded-2xl border border-ink-200 bg-white">
                {data.items.map((e) => (
                  <Entry key={`${e.source}:${e.id}`} e={e} label={label(e.action)} />
                ))}
              </ol>
              <Pagination page={data.page} totalPages={data.total_pages} onChange={(page) => setF((prev) => ({ ...prev, page }))} />
            </>
          )
        }
      </QueryState>
    </div>
  );
}

const tones: Record<AuditSource, "brand" | "attention" | "muted" | "demo"> = {
  security: "brand",
  verification: "attention",
  catalog: "muted",
  offers: "muted",
};

function Entry({ e, label }: { e: AuditEntry; label: string }) {
  const { t } = useI18n();
  const j = t.sa.audit;
  const details = Object.entries(e.details ?? {}).filter(([, v]) => show(v) !== "");
  return (
    <li className="grid gap-2 p-4 text-sm lg:grid-cols-[180px_minmax(0,1fr)_minmax(0,1fr)]">
      <div className="text-ink-500">
        <time dateTime={e.created_at}>{stamp.format(new Date(e.created_at))}</time>
        <p className="mt-1">
          <Badge tone={tones[e.source]}>{j.sources[e.source]}</Badge>
        </p>
      </div>
      <div className="min-w-0">
        <p className="font-semibold wrap-anywhere">{label}</p>
        {e.comment ? <p className="mt-1 whitespace-pre-line text-ink-700 wrap-anywhere">{e.comment}</p> : null}
        {details.length > 0 ? (
          <dl className="mt-1 flex flex-wrap gap-x-3 gap-y-1 text-xs text-ink-500" aria-label={j.details}>
            {details.map(([k, v]) => (
              <div key={k} className="min-w-0 wrap-anywhere">
                <dt className="inline">{k}: </dt>
                <dd className="inline font-mono text-ink-700">{show(v)}</dd>
              </div>
            ))}
          </dl>
        ) : null}
      </div>
      <dl className="grid min-w-0 grid-cols-[auto_minmax(0,1fr)] gap-x-3 gap-y-1">
        <dt className="text-ink-500">{j.actor}</dt>
        <dd className="wrap-anywhere">{e.actor ? <RefLink href={`/account/admin/users/${e.actor.id}`} name={e.actor.name} /> : j.system}</dd>
        {e.target ? (
          <>
            <dt className="text-ink-500">{j.target}</dt>
            <dd className="wrap-anywhere"><RefLink href={`/account/admin/users/${e.target.id}`} name={e.target.name} /></dd>
          </>
        ) : null}
        {e.company ? (
          <>
            <dt className="text-ink-500">{j.companyRef}</dt>
            <dd className="wrap-anywhere"><RefLink href={`/account/admin/companies/${e.company.id}`} name={e.company.name} /></dd>
          </>
        ) : null}
      </dl>
    </li>
  );
}

function RefLink({ href, name }: { href: string; name: string }) {
  return (
    <Link href={href} className="font-semibold text-brand-700 hover:underline">
      {name}
    </Link>
  );
}

function show(v: unknown): string {
  if (Array.isArray(v)) return v.map(show).join(", ");
  if (v && typeof v === "object") return Object.entries(v).map(([k, x]) => `${k}=${show(x)}`).join(", ");
  return String(v);
}
