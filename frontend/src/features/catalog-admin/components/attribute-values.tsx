"use client";

import { Info } from "lucide-react";
import { useEffect, useMemo, useState } from "react";
import { api, errorMessage } from "@/features/catalog-admin/lib/api";
import { format } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import type { Dictionary } from "@/lib/i18n/types";
import type { CategoryAttribute, CategoryAttributesResponse, Unit } from "@/features/catalog-admin/lib/types";
import { isFilled, type FormState, type FormValue } from "@/features/catalog-admin/lib/values";

export { formFromCard, formFromValues, isFilled, toValueInputs, toValues, type FormState, type FormValue } from "@/features/catalog-admin/lib/values";
import { useSettings } from "./settings";

type Words = Dictionary["catalogAdmin"]["editor"]["form"];
import { Badge, cx, Empty, ErrorBox, inputCls, Notice, Spinner } from "./ui";

export interface EffectiveGroup {
  code: string;
  name: string;
  attrs: CategoryAttribute[];
}

/**
 * Действующие характеристики набора категорий товара (основная + дополнительные), как product_effective_attributes:
 * при совпадении флаги берутся из основной категории.
 */
export function useEffectiveAttributes(categoryIds: number[]) {
  const { lang } = useSettings();
  const key = categoryIds.join(",");
  const [groups, setGroups] = useState<EffectiveGroup[] | null>(null);
  const [error, setError] = useState<string>();
  const [loading, setLoading] = useState(false);
  useEffect(() => {
    const ids = key ? key.split(",").map(Number) : [];
    if (ids.length === 0) {
      // eslint-disable-next-line react-hooks/set-state-in-effect -- KASPIGOODS: пустой набор категорий
      setGroups([]);
      return;
    }
    let stale = false;
    setLoading(true);
    setError(undefined);
    Promise.all(
      ids.map((id) =>
        api.get<CategoryAttributesResponse>(`/categories/${id}/attributes`, { params: { options: true, options_limit: 500 } }).then((r) => r.data),
      ),
    )
      .then((res) => {
        if (stale) return;
        const seen = new Set<number>();
        const byGroup = new Map<string, EffectiveGroup>();
        for (const r of res) {
          for (const g of r.groups) {
            for (const a of [...g.required, ...g.optional]) {
              if (seen.has(a.id)) continue;
              seen.add(a.id);
              const eg = byGroup.get(g.code) ?? { code: g.code, name: g.name, attrs: [] };
              eg.attrs.push(a);
              byGroup.set(g.code, eg);
            }
          }
        }
        for (const g of byGroup.values()) g.attrs.sort((x, y) => Number(y.is_required) - Number(x.is_required));
        setGroups([...byGroup.values()]);
      })
      .catch((e) => !stale && setError(errorMessage(e)))
      .finally(() => !stale && setLoading(false));
    return () => {
      stale = true;
    };
  }, [key, lang]);
  const attrs = useMemo(() => (groups ?? []).flatMap((g) => g.attrs), [groups]);
  return { groups, attrs, error, loading };
}

function rulesHint(a: CategoryAttribute, w: Words): string {
  const r = a.validation_rules ?? {};
  const parts: string[] = [];
  if (r.min !== undefined) parts.push(format(w.min, { n: String(r.min) }));
  if (r.max !== undefined) parts.push(format(w.max, { n: String(r.max) }));
  if (r.step !== undefined) parts.push(format(w.step, { n: String(r.step) }));
  if (r.max_length !== undefined) parts.push(format(w.maxLength, { n: String(r.max_length) }));
  if (r.pattern !== undefined) parts.push(format(w.pattern, { n: String(r.pattern) }));
  if (r.date_min !== undefined) parts.push(format(w.dateMin, { n: String(r.date_min) }));
  if (r.date_max !== undefined) parts.push(format(w.dateMax, { n: r.date_max === "today" ? w.today : String(r.date_max) }));
  if (r.max_items !== undefined) parts.push(format(w.maxItems, { n: String(r.max_items) }));
  // QURYLYS: a "count × number" field (cable cores) is typed as 3×25+1×16.
  if (a.data_type === "groups") parts.push(w.groupsHint);
  return parts.join(", ");
}

function AttrInput({ a, f, set, units, disabled, w }: { a: CategoryAttribute; f: FormValue; set: (f: FormValue) => void; units: Unit[]; disabled?: boolean; w: Words }) {
  const opts = (a.options ?? []).filter((o) => o.is_active || f.options?.includes(o.id));
  const unitObj = units.find((u) => u.code === a.unit);
  const sameQty = unitObj ? units.filter((u) => u.quantity === unitObj.quantity) : [];
  switch (a.data_type) {
    case "enum":
      return (
        <select className={inputCls} disabled={disabled} value={f.options?.[0] ?? ""} onChange={(e) => set({ ...f, options: e.target.value ? [Number(e.target.value)] : [] })}>
          <option value="">{w.notSet}</option>
          {opts.map((o) => (
            <option key={o.id} value={o.id}>
              {o.name}
            </option>
          ))}
        </select>
      );
    case "multi_enum":
      return (
        <div className={cx("flex max-h-40 flex-wrap gap-1.5 overflow-y-auto rounded-md border border-ink-300 p-2", disabled && "bg-ink-50")}>
          {opts.length === 0 && <span className="text-xs text-ink-400">{w.noOptions}</span>}
          {opts.map((o) => {
            const on = f.options?.includes(o.id) ?? false;
            return (
              <button
                key={o.id}
                type="button"
                disabled={disabled}
                onClick={() => set({ ...f, options: on ? (f.options ?? []).filter((x) => x !== o.id) : [...(f.options ?? []), o.id] })}
                className={cx("rounded border px-2 py-0.5 text-xs", on ? "border-brand-500 bg-brand-50 text-brand-800" : "border-ink-300 bg-white text-ink-600 hover:bg-ink-50")}
              >
                {o.name}
              </button>
            );
          })}
        </div>
      );
    case "boolean":
      return (
        <select className={inputCls} disabled={disabled} value={f.bool ?? ""} onChange={(e) => set({ ...f, bool: e.target.value as FormValue["bool"] })}>
          <option value="">{w.notSet}</option>
          <option value="true">{w.yes}</option>
          <option value="false">{w.no}</option>
        </select>
      );
    case "date":
      return <input type="date" className={inputCls} disabled={disabled} value={f.date ?? ""} onChange={(e) => set({ ...f, date: e.target.value })} />;
    case "integer":
    case "decimal":
      return (
        <div className="flex gap-2">
          <input
            inputMode="decimal"
            className={inputCls}
            disabled={disabled}
            value={f.num ?? ""}
            placeholder={a.data_type === "integer" ? w.integer : w.number}
            onChange={(e) => set({ ...f, num: e.target.value })}
          />
          {sameQty.length > 0 && (
            <select
              className={cx(inputCls, "w-28 shrink-0")}
              disabled={disabled}
              value={f.unit ?? a.unit ?? ""}
              onChange={(e) => set({ ...f, unit: e.target.value === a.unit ? undefined : e.target.value })}
              title={w.convert}
            >
              {sameQty.map((u) => (
                <option key={u.code} value={u.code}>
                  {u.symbols?.ru ?? u.code}
                </option>
              ))}
            </select>
          )}
        </div>
      );
    case "range":
      return (
        <div className="flex items-center gap-2">
          <input inputMode="decimal" className={inputCls} disabled={disabled} placeholder={w.from} value={f.rmin ?? ""} onChange={(e) => set({ ...f, rmin: e.target.value })} />
          <span className="text-ink-400">—</span>
          <input inputMode="decimal" className={inputCls} disabled={disabled} placeholder={w.to} value={f.rmax ?? ""} onChange={(e) => set({ ...f, rmax: e.target.value })} />
          {a.unit && <span className="text-xs text-ink-500">{unitObj?.symbols?.ru ?? a.unit}</span>}
        </div>
      );
    default:
      if (a.is_localizable) {
        return (
          <div className="space-y-1">
            {["ru", "kk", "en"].map((l) => (
              <div key={l} className="flex items-center gap-2">
                <span className="w-6 text-xs uppercase text-ink-400">{l}</span>
                <input className={inputCls} disabled={disabled} value={f.texts?.[l] ?? ""} onChange={(e) => set({ ...f, texts: { ...(f.texts ?? {}), [l]: e.target.value } })} />
              </div>
            ))}
          </div>
        );
      }
      return (
        <input
          className={inputCls}
          disabled={disabled}
          value={f.text ?? ""}
          maxLength={typeof a.validation_rules?.max_length === "number" ? a.validation_rules.max_length : undefined}
          placeholder={a.data_type === "groups" ? "3×25+1×16" : undefined}
          onChange={(e) => set({ ...f, text: e.target.value })}
        />
      );
  }
}

/**
 * Динамическая форма характеристик: набор полей формируется по действующим характеристикам выбранных категорий
 * (с наследованием), тип поля — по типу данных характеристики.
 */
export function AttributeValuesForm({
  groups,
  loading,
  error,
  state,
  onChange,
  variantsCount,
  units,
  violations = [],
  orphanNames = [],
  readOnly,
  locked = [],
  conditional = [],
}: {
  groups: EffectiveGroup[] | null;
  loading: boolean;
  error?: string;
  state: FormState;
  onChange: (s: FormState) => void;
  variantsCount: number;
  units: Unit[];
  violations?: { attribute_id: number | null; message: string; error_code: string }[];
  orphanNames?: string[];
  readOnly?: boolean;
  /** QURYLYS N3: filled-in values of a card with supplier offers. */
  locked?: number[];
  /** QURYLYS: fields shown by the condition of another field (show_if). */
  conditional?: number[];
}) {
  const { t } = useI18n();
  const w = t.catalogAdmin.editor.form;
  const types: Record<string, string> = w.types;
  if (error) return <ErrorBox error={error} />;
  if (loading || !groups) return <Spinner text={w.loading} />;
  const total = groups.reduce((n, g) => n + g.attrs.length, 0);
  const required = groups.reduce((n, g) => n + g.attrs.filter((a) => a.is_required).length, 0);
  const filled = groups.reduce((n, g) => n + g.attrs.filter((a) => isFilled(state[a.id])).length, 0);
  const missingReq = groups.flatMap((g) => g.attrs).filter((a) => a.is_required && !isFilled(state[a.id]) && !(a.is_variant && variantsCount > 1));

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-3 text-xs text-ink-500">
        <span>
          {w.total} <b className="text-ink-700">{total}</b>, {w.required} <b className="text-ink-700">{required}</b>, {w.filled}{" "}
          <b className="text-ink-700">{filled}</b>
        </span>
        {missingReq.length > 0 && <Badge tone="amber">{format(w.missing, { n: missingReq.length })}</Badge>}
      </div>
      {orphanNames.length > 0 && (
        <Notice tone="amber">{format(w.orphans, { names: orphanNames.join(", ") })}</Notice>
      )}
      {total === 0 && <Empty>{w.none}</Empty>}
      {groups.map((g) => (
        <fieldset key={g.code} className="rounded-lg border border-ink-200">
          <legend className="ml-3 px-1 text-xs font-semibold uppercase tracking-wide text-ink-500">{g.name}</legend>
          <div className="grid gap-x-4 gap-y-3 p-3 md:grid-cols-2">
            {g.attrs.map((a) => {
              const axisOnVariants = a.is_variant && variantsCount > 1;
              const viol = violations.filter((v) => v.attribute_id === a.id);
              const hint = rulesHint(a, w);
              const fixed = locked.includes(a.id);
              return (
                <div key={a.id} data-attr={a.code} className={cx("min-w-0", (a.data_type === "multi_enum" || a.data_type === "range") && "md:col-span-2")}>
                  <div className="mb-1 flex flex-wrap items-center gap-1">
                    <span className="text-xs font-medium text-ink-700" title={a.code}>
                      {a.name}
                      {a.unit && <span className="text-ink-400"> ({units.find((u) => u.code === a.unit)?.symbols?.ru ?? a.unit})</span>}
                      {a.is_required && <span className="ml-0.5 text-red-600">*</span>}
                    </span>
                    {a.is_variant && <Badge tone="violet">{w.axis}</Badge>}
                    {a.data_type === "multi_enum" && <Badge tone="sky">{w.several}</Badge>}
                    {a.is_inherited && (
                      <span title={format(w.inheritedFrom, { code: a.defined_in_category_code })}>
                        <Badge>{w.inherited}</Badge>
                      </span>
                    )}
                    {a.data_class === "demo" && <Badge tone="violet">{w.demo}</Badge>}
                    {conditional.includes(a.id) && <Badge tone="sky">{w.conditional}</Badge>}
                    {fixed && <Badge tone="amber">{w.locked}</Badge>}
                    <span className="ml-auto text-[10px] text-ink-400">{types[a.data_type] ?? a.data_type}</span>
                  </div>
                  {axisOnVariants ? (
                    <div className="flex items-center gap-1.5 rounded-md border border-dashed border-ink-300 px-2 py-1.5 text-xs text-ink-500">
                      <Info className="h-3.5 w-3.5" /> {format(w.onVariants, { n: variantsCount })}
                    </div>
                  ) : (
                    <AttrInput a={a} f={state[a.id] ?? {}} set={(f) => onChange({ ...state, [a.id]: f })} units={units} disabled={readOnly || fixed} w={w} />
                  )}
                  {hint && <div className="mt-0.5 text-[10px] text-ink-400">{hint}</div>}
                  {viol.map((v, i) => (
                    <div key={i} className="mt-0.5 text-[11px] text-red-600">
                      {v.message}
                    </div>
                  ))}
                </div>
              );
            })}
          </div>
        </fieldset>
      ))}
    </div>
  );
}
