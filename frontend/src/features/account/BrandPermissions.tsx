"use client";

import { useState } from "react";
import { mrxApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useSubmit } from "@/hooks/useSubmit";
import type { BrandOption, CompanyBrands } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";
import { Alert } from "@/components/ui/Field";
import { QueryState } from "./QueryState";

const inputClass =
  "mt-1 min-h-11 w-full rounded-xl border border-ink-300 bg-white px-3 text-base focus:border-brand-700 focus:outline-none focus:ring-2 focus:ring-brand-200";

/**
 * «Разрешённые бренды» in the reviewer's card of a supplier's request: search
 * the brand directory, tick brands and allow them. Allowing is its own action,
 * separate from the decision on the request; brands allowed before stay.
 */
export function BrandPermissions({ requestId }: { requestId: number }) {
  const result = useApiQuery(`mrx-brands:${requestId}`, (signal) => mrxApi.brands(requestId, signal));
  return (
    <QueryState result={result}>
      {(v) => <Loaded requestId={requestId} value={v} onSaved={result.retry} />}
    </QueryState>
  );
}

function Loaded({ requestId, value, onSaved }: { requestId: number; value: CompanyBrands; onSaved: () => void }) {
  const { t } = useI18n();
  const b = t.verification.brands;
  const [q, setQ] = useState("");
  // Kept across searches and after a failed attempt, so a retry needs no new ticks.
  const [selected, setSelected] = useState<Map<number, string>>(new Map());
  const [done, setDone] = useState<string | null>(null);
  const { pending, error, run } = useSubmit();
  const search = useApiQuery(`mrx-brand-search:${q.trim()}`, (signal) => mrxApi.searchBrands(q.trim(), signal));
  const allowed = new Set(value.items.map((x) => x.id));

  if (!value.is_supplier) return <p className="text-sm text-ink-600">{b.notSupplier}</p>;

  const toggle = (o: BrandOption) => {
    setDone(null);
    setSelected((prev) => {
      const next = new Map(prev);
      if (next.has(o.id)) next.delete(o.id);
      else next.set(o.id, o.name);
      return next;
    });
  };

  const allow = () => {
    setDone(null);
    let added: BrandOption[] = [];
    void run(async () => {
      const r = await mrxApi.allowBrands(requestId, [...selected.keys()]);
      added = r.added ?? [];
    }).then((ok) => {
      if (!ok) return;
      setSelected(new Map());
      setDone(added.length > 0 ? format(b.saved, { names: added.map((x) => x.name).join(", ") }) : b.nothingNew);
      onSaved();
    });
  };

  return (
    <div className="space-y-4">
      <p className="text-sm text-ink-600">{b.hint}</p>
      <div>
        <p className="text-sm font-medium">{b.allowed}</p>
        {value.items.length === 0 ? (
          <p className="mt-1 text-sm text-ink-500">{b.noneAllowed}</p>
        ) : (
          <ul className="mt-2 flex flex-wrap gap-2">
            {value.items.map((x) => (
              <li key={x.id}>
                <Badge>{x.name}{x.is_published ? null : ` · ${b.hidden}`}</Badge>
              </li>
            ))}
          </ul>
        )}
      </div>
      <label className="block text-sm font-medium">
        {b.search}
        <input type="search" value={q} maxLength={100} onChange={(e) => setQ(e.target.value)} className={inputClass} />
      </label>
      <QueryState result={search}>
        {(list) =>
          list.length === 0 ? (
            <p className="text-sm text-ink-500">{b.noResults}</p>
          ) : (
            <ul className="max-h-72 divide-y divide-ink-100 overflow-y-auto rounded-xl border border-ink-200">
              {list.map((o) => {
                const was = allowed.has(o.id);
                return (
                  <li key={o.id}>
                    <label className={`flex min-h-11 items-center gap-3 px-3 py-2 text-sm ${was ? "text-ink-500" : "cursor-pointer"}`}>
                      <input
                        type="checkbox"
                        className="h-5 w-5 accent-brand-700"
                        checked={was || selected.has(o.id)}
                        disabled={was || pending}
                        onChange={() => toggle(o)}
                      />
                      <span className="min-w-0 flex-1 wrap-anywhere">{o.name}</span>
                      {o.is_published ? null : <Badge tone="muted">{b.hidden}</Badge>}
                      {was ? <span className="text-xs">{b.alreadyAllowed}</span> : null}
                    </label>
                  </li>
                );
              })}
            </ul>
          )
        }
      </QueryState>
      {selected.size > 0 ? (
        <div className="flex flex-wrap items-center gap-2 text-sm">
          <span className="font-medium">{format(b.selected, { n: selected.size })}</span>
          {[...selected.entries()].map(([id, name]) => (
            <Badge key={id} tone="muted">{name}</Badge>
          ))}
          <button type="button" disabled={pending} onClick={() => setSelected(new Map())}
            className="cursor-pointer font-semibold text-brand-700 hover:underline disabled:cursor-not-allowed">
            {b.clear}
          </button>
        </div>
      ) : null}
      {error ? <Alert>{error}</Alert> : null}
      {done ? <Alert tone="success">{done}</Alert> : null}
      <Button disabled={pending || selected.size === 0} onClick={allow}>{b.allow}</Button>
    </div>
  );
}
