"use client";

import type { ReactNode } from "react";
import { useI18n } from "@/lib/i18n/client";
import { type GtinConfirmation, GTIN_SOURCE_KINDS, type GtinSourceKind } from "@/types/api";
import { Field } from "@/components/ui/Field";
import { controlClass } from "@/features/catalog-requests/parts";
import { Select } from "./parts";

export function TextArea({ label, value, onChange, rows = 4, required, children }: {
  label: string;
  value: string;
  onChange: (v: string) => void;
  rows?: number;
  required?: boolean;
  children?: ReactNode;
}) {
  return (
    <label className="block min-w-0 text-sm font-medium">
      {label}
      <textarea rows={rows} maxLength={2000} required={required} value={value} onChange={(e) => onChange(e.target.value)} className={`${controlClass} py-2`} />
      {children}
    </label>
  );
}

export function GtinFields({ value: g, onChange, gtinLabel }: { value: GtinConfirmation; onChange: (g: GtinConfirmation) => void; gtinLabel?: string }) {
  const { t } = useI18n();
  const c = t.catalogRequests;
  return (
    <div className="grid gap-3 sm:grid-cols-2">
      <Field label={gtinLabel ?? c.gtin} hint={c.gtinHint} name="gtin" value={g.gtin} inputMode="numeric" maxLength={20} required onChange={(e) => onChange({ ...g, gtin: e.target.value })} />
      <Select label={c.sourceKind} value={g.source_kind} onChange={(v) => onChange({ ...g, source_kind: v as GtinSourceKind })}>
        {GTIN_SOURCE_KINDS.map((k) => (
          <option key={k} value={k}>{c.sources[k]}</option>
        ))}
      </Select>
      <div className="sm:col-span-2">
        <Field label={c.source} name="gtin_source" hint={c.confirmHint} value={g.source} maxLength={500} required onChange={(e) => onChange({ ...g, source: e.target.value })} />
      </div>
    </div>
  );
}
