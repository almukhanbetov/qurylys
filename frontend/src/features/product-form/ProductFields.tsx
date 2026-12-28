"use client";

import { useId, useState, type ReactNode } from "react";
import { categoryPath, categorySteps } from "@/lib/categories";
import { chosen, fieldCounts, groupRows, joinRows, textLimit, toggle, visibleFields, type Problems, type Values } from "@/lib/characteristics";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import { UNITS, type CategoryNode, type TemplateField, type Unit } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Skeleton } from "@/components/ui/Skeleton";
import { ErrorState } from "@/components/ui/StateMessage";
import { controlClass } from "@/features/catalog-requests/parts";
import type { ProductFormState } from "./useProductForm";

/** Step by step: main category, subcategory, final category. Products live only in the final ones. */
export function CategorySelect({ nodes, value, disabled, onChange }: {
  nodes: CategoryNode[];
  value: number | null;
  disabled?: boolean;
  onChange: (id: number | null) => void;
}) {
  const { t, locale } = useI18n();
  // Headings chosen so far, while there is no final category.
  const [headings, setHeadings] = useState<number[]>([]);
  const path = categoryPath(nodes, value);
  const chosen = value ? path.map((n) => n.id) : headings;
  const steps = categorySteps(nodes, chosen);
  const lost = value !== null && nodes.length > 0 && path.length === 0;
  return (
    <div className="min-w-0 space-y-3 sm:col-span-2">
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {steps.map((step, level) => (
          <label key={`${level}:${step.items[0]?.id}`} className="block min-w-0 text-sm font-medium text-ink-900">
            {level === 0 ? t.catalogRequests.category : t.productForm.subcategory}
            <select
              name={`category_${level}`}
              value={step.value ?? ""}
              disabled={disabled}
              onChange={(e) => {
                const id = Number(e.target.value) || null;
                const next = [...chosen.slice(0, level), ...(id ? [id] : [])];
                setHeadings(next);
                onChange(id && step.items.find((n) => n.id === id)?.children.length === 0 ? id : null);
              }}
              className={controlClass}
            >
              <option value="">{lost && level === 0 ? `#${value}` : t.catalogRequests.choose}</option>
              {step.items.map((n) => (
                <option key={n.id} value={n.id}>{pick(locale, n.name_kk, n.name_ru)}</option>
              ))}
            </select>
          </label>
        ))}
      </div>
    </div>
  );
}

/** Only the units of the category; `saved` keeps the unit of an older card selectable. */
export function UnitSelect({ form, saved, disabled, onChange }: {
  form: ProductFormState;
  saved?: Unit;
  disabled?: boolean;
  onChange: (u: Unit | "") => void;
}) {
  const { t } = useI18n();
  const units: readonly Unit[] = form.template?.units ?? UNITS;
  const value = form.unit || saved || "";
  return (
    <label className="block min-w-0 text-sm font-medium text-ink-900">
      {t.catalogRequests.unit}
      <select name="unit" value={value} disabled={disabled || !form.ready} onChange={(e) => onChange(e.target.value as Unit | "")} className={controlClass}>
        <option value="">{t.catalogRequests.choose}</option>
        {saved && !units.includes(saved) ? <option value={saved}>{t.units[saved]}</option> : null}
        {units.map((u) => (
          <option key={u} value={u}>{t.units[u]}</option>
        ))}
      </select>
    </label>
  );
}

/**
 * The characteristics of any category, built from its template: the one form
 * for the SA, moderators and suppliers. `locked` lists codes that must not
 * change (a card with supplier offers).
 */
export function AttributeFields({ form, chosen, values, problems, locked = [], onChange }: {
  form: ProductFormState;
  /** A category is chosen. */
  chosen: boolean;
  values: Values;
  problems: Problems;
  locked?: string[];
  onChange: (v: Values) => void;
}) {
  const { t, locale } = useI18n();
  const p = t.productForm;
  if (!chosen) return <p className="text-sm text-ink-500">{p.chooseCategory}</p>;
  if (form.query.status === "error") return <ErrorState onRetry={form.query.retry} />;
  if (!form.ready) {
    return (
      <div role="status" className="grid gap-4 sm:grid-cols-2">
        <span className="sr-only">{t.common.loading}</span>
        <Skeleton className="h-16 w-full" />
        <Skeleton className="h-16 w-full" />
      </div>
    );
  }
  return (
    <div className="space-y-4">
      {form.leftOver > 0 ? (
        <p role="status" className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-900 ring-1 ring-amber-200">{form.leftOverNames
          ? format(p.leftOverNames, { names: form.leftOverNames.map((n) => pick(locale, n.name_kk, n.name_ru)).join(", ") })
          : format(p.leftOver, { count: form.leftOver })}</p>
      ) : null}
      {form.template ? (
        <>
          <Counter counts={fieldCounts(form.template, values)} />
          <p className="text-xs text-ink-500">{p.requiredNote}</p>
          <div className="grid gap-4 sm:grid-cols-2">
            {visibleFields(form.template, values).map((f) => (
              <Attribute
                key={f.code}
                field={f}
                value={values[f.code] ?? ""}
                error={problems[f.code] ? rangeText(f, p.reasons[problems[f.code]!], problems[f.code] === "out_of_range", p) : undefined}
                disabled={locked.includes(f.code)}
                onChange={(v) => onChange({ ...values, [f.code]: v })}
              />
            ))}
          </div>
        </>
      ) : (
        <p className="text-sm text-ink-500">{p.noTemplate}</p>
      )}
    </div>
  );
}

/** How many characteristics, required and filled in; only visible fields count. */
function Counter({ counts }: { counts: { total: number; required: number; filled: number } }) {
  const p = useI18n().t.productForm;
  const missing = counts.required - counts.filled;
  return (
    <p role="status" data-counter className="flex flex-wrap items-center gap-2 text-sm text-ink-600">
      <span>{format(p.counter, counts)}</span>
      {missing > 0 ? <Badge tone="attention">{format(p.counterMissing, { count: missing })}</Badge> : null}
    </p>
  );
}

function rangeText(f: TemplateField, text: string, range: boolean, p: { from: string; to: string }): string {
  if (!range) return text;
  const show = (s: string) => s.replace(".", ",");
  return [text, f.min !== undefined ? format(p.from, { n: show(f.min) }) : "", f.max !== undefined ? format(p.to, { n: show(f.max) }) : ""].filter(Boolean).join(" ");
}

function Attribute({ field: f, value, error, disabled, onChange }: {
  field: TemplateField;
  value: string;
  error?: string;
  disabled: boolean;
  onChange: (v: string) => void;
}) {
  const { t, locale } = useI18n();
  const p = t.productForm;
  const id = useId();
  const unit = pick(locale, f.unit_kk ?? "", f.unit_ru ?? "");
  const label = pick(locale, f.name_kk, f.name_ru) + (unit ? `, ${unit}` : "");
  const common = {
    id,
    disabled,
    "aria-required": f.required,
    "aria-invalid": error ? true : undefined,
    "aria-describedby": error ? `${id}-error` : undefined,
    className: `${controlClass} ${error ? "border-red-600" : ""}`,
  };
  let control: ReactNode;
  if (f.type === "multi_enum") {
    return <Several field={f} label={label} value={value} error={error} disabled={disabled} onChange={onChange} />;
  }
  if (f.type === "groups") {
    control = <GroupRows id={id} label={label} value={value} disabled={disabled} invalid={!!error} unit={unit} onChange={onChange} />;
  } else if (f.type === "enum" || f.type === "boolean") {
    const options = f.type === "boolean" ? [["true", p.yes], ["false", p.no]] : (f.options ?? []).map((o) => [o.code, pick(locale, o.name_kk, o.name_ru)]);
    control = (
      <select {...common} name={f.code} value={value} onChange={(e) => onChange(e.target.value)}>
        <option value="">{f.required ? t.catalogRequests.choose : p.notSet}</option>
        {options.map(([code, name]) => (
          <option key={code} value={code}>{name}</option>
        ))}
      </select>
    );
  } else {
    control = (
      <input
        {...common}
        name={f.code}
        value={value}
        maxLength={f.type === "text" ? textLimit(f) : 20}
        inputMode={f.type === "number" ? "decimal" : f.type === "integer" ? "numeric" : undefined}
        onChange={(e) => onChange(e.target.value)}
      />
    );
  }
  return (
    <div className={`min-w-0 ${f.type === "groups" ? "sm:col-span-2" : ""}`} data-attribute={f.code}>
      <label htmlFor={id} className="block text-sm font-medium text-ink-900">
        {label}
        {f.required ? <span className="text-red-700" aria-hidden="true"> *</span> : null}
      </label>
      {control}
      {error ? <p id={`${id}-error`} role="alert" className="mt-1 text-xs text-red-700">{error}</p> : null}
    </div>
  );
}

/** A list of several values: a check box per option, as the GTIN choice above. */
function Several({ field: f, label, value, error, disabled, onChange }: {
  field: TemplateField;
  label: string;
  value: string;
  error?: string;
  disabled: boolean;
  onChange: (v: string) => void;
}) {
  const { t, locale } = useI18n();
  const id = useId();
  const on = chosen(f, value);
  return (
    <fieldset className="min-w-0 sm:col-span-2" data-attribute={f.code} aria-describedby={error ? `${id}-error` : `${id}-hint`} aria-invalid={error ? true : undefined}>
      <legend className="block text-sm font-medium text-ink-900">
        {label}
        {f.required ? <span className="text-red-700" aria-hidden="true"> *</span> : null}
      </legend>
      <p id={`${id}-hint`} className="text-xs text-ink-500">{t.productForm.several}</p>
      <div className="flex flex-wrap gap-x-6">
        {(f.options ?? []).map((o) => (
          <label key={o.code} className="flex min-h-11 cursor-pointer items-center gap-2 text-sm font-medium">
            <input
              type="checkbox"
              name={f.code}
              value={o.code}
              checked={on.includes(o.code)}
              disabled={disabled}
              onChange={(e) => onChange(toggle(f, value, o.code, e.target.checked))}
              className="h-5 w-5 accent-brand-700"
            />
            {pick(locale, o.name_kk, o.name_ru)}
          </label>
        ))}
      </div>
      {error ? <p id={`${id}-error`} role="alert" className="mt-1 text-xs text-red-700">{error}</p> : null}
    </fieldset>
  );
}

/** Repeated "count × number": cable cores 3×25 + 1×16. */
function GroupRows({ id, label, value, disabled, invalid, unit, onChange }: {
  id: string;
  label: string;
  value: string;
  disabled: boolean;
  invalid: boolean;
  unit: string;
  onChange: (v: string) => void;
}) {
  const { t } = useI18n();
  const p = t.productForm;
  const rows = groupRows(value);
  const set = (i: number, patch: Partial<(typeof rows)[number]>) => onChange(joinRows(rows.map((r, j) => (j === i ? { ...r, ...patch } : r))));
  const input = (i: number, key: "count" | "size", name: string) => (
    <input
      id={i === 0 && key === "count" ? id : undefined}
      aria-label={`${label}: ${name} ${i + 1}`}
      aria-invalid={invalid || undefined}
      placeholder={name}
      inputMode={key === "count" ? "numeric" : "decimal"}
      maxLength={12}
      disabled={disabled}
      value={rows[i]?.[key] ?? ""}
      onChange={(e) => set(i, { [key]: e.target.value })}
      className={`${controlClass} min-w-0 ${invalid ? "border-red-600" : ""}`}
    />
  );
  return (
    <div className="space-y-2">
      {rows.map((_, i) => (
        <div key={i} className="grid max-w-xl grid-cols-[1fr_auto_1fr_auto] items-center gap-2">
          {input(i, "count", p.groupCount)}
          <span aria-hidden="true">×</span>
          {input(i, "size", unit ? `${p.groupSize}, ${unit}` : p.groupSize)}
          <button
            type="button"
            disabled={disabled || rows.length === 1}
            onClick={() => onChange(joinRows(rows.filter((_r, j) => j !== i)))}
            className="min-h-11 cursor-pointer px-2 text-sm font-semibold text-red-700 disabled:invisible"
          >
            {p.groupRemove}
          </button>
        </div>
      ))}
      {disabled || rows.length >= 10 ? null : (
        <button
          type="button"
          onClick={() => onChange(joinRows([...rows, { count: "", size: "" }]))}
          className="min-h-11 cursor-pointer text-sm font-semibold text-brand-700 hover:underline"
        >
          {p.groupAdd}
        </button>
      )}
    </div>
  );
}

/** GTIN fields, or the reason why the product has none where the category allows it (T1). */
export function GtinChoice({ allowed, none, reason, onNone, onReason, children }: {
  allowed: boolean;
  none: boolean;
  reason: string;
  onNone: (none: boolean) => void;
  onReason: (reason: string) => void;
  children: ReactNode;
}) {
  const { t } = useI18n();
  const p = t.productForm;
  if (!allowed) return children;
  return (
    <div className="space-y-4">
      <fieldset>
        <legend className="sr-only">GTIN</legend>
        <div className="flex flex-wrap gap-x-6">
          {[false, true].map((v) => (
            <label key={String(v)} className="flex min-h-11 cursor-pointer items-center gap-2 text-sm font-medium">
              <input type="radio" name="has_gtin" checked={none === v} onChange={() => onNone(v)} className="h-5 w-5 accent-brand-700" />
              {v ? p.withoutGtin : p.withGtin}
            </label>
          ))}
        </div>
      </fieldset>
      {none ? (
        <label className="block text-sm font-medium text-ink-900">
          {p.noGtinReason}<span className="text-red-700" aria-hidden="true"> *</span>
          <textarea name="no_gtin_reason" rows={2} maxLength={500} aria-required value={reason} onChange={(e) => onReason(e.target.value)} className={`${controlClass} py-2`} />
          <span className="mt-1 block text-xs font-normal text-ink-500">{p.noGtinHint}</span>
        </label>
      ) : children}
    </div>
  );
}
