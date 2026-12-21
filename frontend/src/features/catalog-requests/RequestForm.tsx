"use client";

import { useState } from "react";
import { api, ApiError, catalogRequestApi } from "@/lib/api";
import { problems } from "@/lib/characteristics";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useSubmit } from "@/hooks/useSubmit";
import { GTIN_SOURCE_KINDS, type AllowedBrand, type CatalogRequestFields, type GtinSourceKind } from "@/types/api";
import { Button } from "@/components/ui/Button";
import { Alert, Field } from "@/components/ui/Field";
import { QueryState } from "@/features/account/QueryState";
import { AttributeFields, CategorySelect, GtinChoice, UnitSelect } from "@/features/product-form/ProductFields";
import { useProductForm } from "@/features/product-form/useProductForm";
import { controlClass } from "./parts";

export const emptyFields: CatalogRequestFields = {
  category_id: null, name_kk: "", name_ru: "", brand: "", brand_id: null, unit: "", description_kk: "", description_ru: "",
  gtin: null, gtin_source_kind: null, gtin_source: "", no_gtin_reason: "", characteristics: {},
};

/** Saves a draft; "submit" saves and then sends it to a moderator. */
export function RequestForm({
  companyId,
  initial,
  onSave,
  onSubmit,
}: {
  companyId: number;
  initial: CatalogRequestFields;
  onSave: (f: CatalogRequestFields) => Promise<void>;
  onSubmit: (f: CatalogRequestFields) => Promise<void>;
}) {
  const { t } = useI18n();
  const c = t.catalogRequests;
  const tree = useApiQuery("category-tree", (signal) => api.categoryTree(signal));
  const { pending, error, fields, run } = useSubmit();
  const [f, setF] = useState(initial);
  const [saved, setSaved] = useState(false);
  const [noGtin, setNoGtin] = useState(initial.no_gtin_reason !== "");
  const [checked, setChecked] = useState(false);
  const form = useProductForm(f.category_id, f.unit, f.characteristics);
  const wrong = problems(form.template, f.characteristics);
  const withoutGtin = noGtin && !!form.template?.gtin_optional;
  // What the category allows; the state keeps the rest in case it is chosen again.
  const input = (): CatalogRequestFields => ({
    ...f,
    unit: form.unit,
    characteristics: form.values,
    ...(withoutGtin ? { gtin: null, gtin_source_kind: null, gtin_source: "" } : { no_gtin_reason: "" }),
  });
  const set = (patch: Partial<CatalogRequestFields>) => {
    setSaved(false);
    setF((prev) => ({ ...prev, ...patch }));
  };

  return (
    <QueryState result={tree}>
      {(nodes) => (
        <form
          className="space-y-4"
          onSubmit={(e) => {
            e.preventDefault();
            void run(() => onSave(input())).then(setSaved);
          }}
        >
          <fieldset disabled={pending} className="grid gap-4 sm:grid-cols-2">
            <Field label={c.nameKk} name="name_kk" value={f.name_kk} maxLength={200} onChange={(e) => set({ name_kk: e.target.value })} />
            <Field label={c.nameRu} name="name_ru" value={f.name_ru} maxLength={200} onChange={(e) => set({ name_ru: e.target.value })} />
            <CategorySelect nodes={nodes} value={f.category_id} onChange={(category_id) => set({ category_id })} />
            <UnitSelect form={form} onChange={(unit) => set({ unit })} />
            <BrandSelect companyId={companyId} initial={initial} value={f} onChange={(brand_id, brand) => set({ brand_id, brand })} />
            <section className="sm:col-span-2 border-t border-ink-100 pt-4">
              <h2 className="mb-3 font-bold">{t.product.attributes}</h2>
              <AttributeFields
                form={form}
                chosen={f.category_id !== null}
                values={f.characteristics}
                problems={{ ...fields, ...(checked ? wrong : {}) }}
                onChange={(characteristics) => set({ characteristics })}
              />
            </section>
            <section className="sm:col-span-2 border-t border-ink-100 pt-4">
              <h2 className="mb-3 font-bold">GTIN</h2>
              <GtinChoice
                allowed={!!form.template?.gtin_optional}
                none={noGtin}
                reason={f.no_gtin_reason}
                onNone={(v) => { setSaved(false); setNoGtin(v); }}
                onReason={(no_gtin_reason) => set({ no_gtin_reason })}
              >
                <div className="grid gap-4 sm:grid-cols-2">
                  <Field
                    label={c.gtin}
                    hint={c.gtinHint}
                    name="gtin"
                    inputMode="numeric"
                    value={f.gtin ?? ""}
                    maxLength={20}
                    onChange={(e) => set({ gtin: e.target.value || null })}
                  />
                  <label className="min-w-0 text-sm font-medium">
                    {c.sourceKind}
                    <select
                      name="gtin_source_kind"
                      value={f.gtin_source_kind ?? ""}
                      onChange={(e) => set({ gtin_source_kind: (e.target.value || null) as GtinSourceKind | null })}
                      className={controlClass}
                    >
                      <option value="">{c.choose}</option>
                      {GTIN_SOURCE_KINDS.map((k) => (
                        <option key={k} value={k}>{c.sources[k]}</option>
                      ))}
                    </select>
                  </label>
                  <Field label={c.source} name="gtin_source" value={f.gtin_source} maxLength={500} onChange={(e) => set({ gtin_source: e.target.value })} />
                </div>
              </GtinChoice>
            </section>
            {(["description_kk", "description_ru"] as const).map((k) => (
              <label key={k} className="min-w-0 text-sm font-medium">
                {k === "description_kk" ? c.descriptionKk : c.descriptionRu}
                <textarea
                  name={k}
                  rows={4}
                  maxLength={2000}
                  value={f[k]}
                  onChange={(e) => set({ [k]: e.target.value })}
                  className={`${controlClass} py-2`}
                />
              </label>
            ))}
          </fieldset>
          {error ? <Alert>{error}</Alert> : checked && Object.keys(wrong).length > 0 ? <Alert>{t.errors.invalid_characteristics}</Alert> : null}
          {saved ? <Alert tone="success">{t.account.saved}</Alert> : null}
          <div className="flex flex-wrap gap-3">
            <Button
              type="button"
              disabled={pending || !form.ready}
              onClick={() => {
                setChecked(true);
                if (Object.keys(wrong).length > 0) return;
                if (!window.confirm(c.confirmSubmit)) return;
                void run(async () => {
                  if (withoutGtin && !f.no_gtin_reason.trim()) throw new ApiError(400, "invalid_no_gtin_reason", "");
                  await onSubmit(input());
                });
              }}
            >
              {c.submit}
            </Button>
            <Button type="submit" variant="secondary" disabled={pending || !form.ready}>{c.saveDraft}</Button>
          </div>
        </form>
      )}
    </QueryState>
  );
}

/**
 * The brand is chosen from the brands permitted to the company. A brand saved
 * before (a text without a permission) stays selectable so other fields can be
 * changed; the server keeps it while it is not changed.
 */
function BrandSelect({
  companyId,
  initial,
  value,
  onChange,
}: {
  companyId: number;
  initial: CatalogRequestFields;
  value: CatalogRequestFields;
  onChange: (brandId: number | null, brand: string) => void;
}) {
  const { t } = useI18n();
  const c = t.catalogRequests;
  const allowed = useApiQuery(`company-brands:${companyId}`, (signal) => catalogRequestApi.brands(companyId, signal));
  const items: AllowedBrand[] = allowed.data ?? [];
  // The saved brand when it is not among the permitted ones.
  const saved = initial.brand !== "" && !items.some((b) => b.id === initial.brand_id) ? initial : null;
  const isSaved = saved !== null && value.brand === saved.brand && value.brand_id === saved.brand_id;
  const current = isSaved ? "saved" : value.brand_id !== null ? String(value.brand_id) : "";
  const hint = allowed.status === "error" ? undefined : items.length === 0 && allowed.status === "success" ? c.brandNoneAllowed : c.brandHint;

  return (
    <label className="min-w-0 text-sm font-medium">
      {c.brand}
      <select
        name="brand_id"
        value={current}
        disabled={allowed.status === "loading"}
        onChange={(e) => {
          const v = e.target.value;
          if (v === "") onChange(null, "");
          else if (v === "saved" && saved) onChange(saved.brand_id, saved.brand);
          else onChange(Number(v), items.find((b) => b.id === Number(v))?.name ?? "");
        }}
        className={controlClass}
      >
        <option value="">{c.brandNone}</option>
        {saved ? <option value="saved">{format(c.brandCurrent, { name: saved.brand })}</option> : null}
        {items.map((b) => (
          <option key={b.id} value={b.id}>{b.name}</option>
        ))}
      </select>
      {allowed.status === "error" ? (
        <span className="mt-1 flex flex-wrap items-center gap-2 text-xs font-normal text-red-700">
          {t.common.errorText}
          <button type="button" onClick={allowed.retry} className="cursor-pointer font-semibold underline">{t.common.retry}</button>
        </span>
      ) : hint ? (
        <span className="mt-1 block text-xs font-normal text-ink-500">{hint}</span>
      ) : null}
    </label>
  );
}
