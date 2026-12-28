"use client";

import { useState } from "react";
import { api, ApiError, catalogRequestApi } from "@/lib/api";
import { problems } from "@/lib/characteristics";
import { detailsText, parseDetails, type DetailsText } from "@/lib/details";
import { gtinFields, noGtinChosen } from "@/lib/gtin";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useSubmit } from "@/hooks/useSubmit";
import { GTIN_SOURCE_KINDS, type AllowedBrand, type CatalogRequestFields, type CatalogRequestInput, type ChangeTarget, type GtinSourceKind, type ProductDetails, type SellerOfferInput } from "@/types/api";
import { Button } from "@/components/ui/Button";
import { Alert, Field } from "@/components/ui/Field";
import { QueryState } from "@/features/account/QueryState";
import { GtinChoice } from "@/features/product-form/ProductFields";
import { ProductSections } from "@/features/product-form/ProductSections";
import { useProductForm } from "@/features/product-form/useProductForm";
import { emptyOffer, OfferFields, offerInput, offerText } from "@/features/seller-offers/OfferForm";
import { GtinNotice, useGtinCheck } from "./GtinNotice";
import { controlClass } from "./parts";

export const emptyFields: CatalogRequestFields = {
  category_id: null, name_kk: "", name_ru: "", brand: "", brand_id: null, unit: "", description_kk: "", description_ru: "",
  gtin: null, gtin_source_kind: null, gtin_source: "", no_gtin_reason: "", characteristics: {},
  details: parseDetails(detailsText()).value, image_ids: [],
};

type FormFields = Omit<CatalogRequestFields, "details"> & { details: DetailsText };

function sameValues(a: Record<string, string>, b: Record<string, string>): boolean {
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length && keys.every((k) => a[k] === b[k]);
}

/**
 * Saves a draft; "submit" saves and then sends it to a moderator. With
 * `target` it is a change of that card (K2A.3): the same sections without the
 * GTIN and the offer, and with what the card's offers lock (N3).
 */
export function RequestForm({
  companyId,
  requestId = null,
  target,
  initial,
  initialOffer,
  onSave,
  onSubmit,
}: {
  companyId: number;
  /** The saved request, so that its own GTIN is not reported as a duplicate. */
  requestId?: number | null;
  target?: ChangeTarget;
  initial: CatalogRequestFields;
  /** The offer drafted with the request before. */
  initialOffer: SellerOfferInput | null;
  onSave: (f: CatalogRequestInput) => Promise<void>;
  onSubmit: (f: CatalogRequestInput) => Promise<void>;
}) {
  const { t } = useI18n();
  const c = t.catalogRequests;
  const tree = useApiQuery("category-tree", (signal) => api.categoryTree(signal));
  const { pending, error, fields, run } = useSubmit();
  const [f, setF] = useState<FormFields>(() => ({ ...initial, details: detailsText(initial.details) }));
  const [withOffer, setWithOffer] = useState(initialOffer !== null);
  const [offer, setOffer] = useState(() => offerText(initialOffer ?? emptyOffer));
  const [uploading, setUploading] = useState(false);
  const [saved, setSaved] = useState(false);
  const [noGtin, setNoGtin] = useState(noGtinChosen(initial));
  const [checked, setChecked] = useState(false);
  const form = useProductForm(f.category_id, f.unit, f.characteristics);
  // A change that leaves the characteristics as they are is not held back by
  // the template: the server checks them only when they change (as for MRX).
  const kept = !!target && f.category_id === target.category_id && sameValues(form.values, target.characteristics);
  const wrong = kept ? {} : problems(form.template, f.characteristics);
  const withoutGtin = noGtin && !!form.template?.gtin_optional;
  const check = useGtinCheck(companyId, target ? null : f.gtin);
  // A card with suppliers' offers: what is filled in stays (N3).
  const linked = !!target && target.offer_count > 0;
  const lockedCodes = linked ? Object.keys(target.characteristics).filter((k) => target.characteristics[k]) : undefined;
  const lockedDetails = linked ? (Object.keys(target.details) as (keyof ProductDetails)[]).filter((k) => target.details[k]) : [];
  // What the category allows; the state keeps the rest in case it is chosen again.
  const packages = form.template?.packages ?? [];
  const input = (): CatalogRequestInput => {
    const details = parseDetails(f.details);
    if (details.wrong) throw new ApiError(400, `invalid_${details.wrong}`, "");
    if (target) {
      // The card keeps its GTIN; an offer of it is made in «Мои предложения».
      return { ...f, details: details.value, unit: form.unit, characteristics: form.values, gtin: null, gtin_source_kind: null, gtin_source: "", no_gtin_reason: "" };
    }
    // «GTIN нет» is kept only by its reason: a draft is saved with it too (lib/gtin.ts).
    const g = gtinFields(f, withoutGtin);
    if ("error" in g) throw new ApiError(400, g.error, "");
    return {
      ...f,
      details: details.value,
      offer: withOffer ? offerInput({ ...offer, packKind: offer.packKind && packages.includes(offer.packKind) ? offer.packKind : "" }) : null,
      unit: form.unit,
      characteristics: form.values,
      ...g,
    };
  };
  const set = (patch: Partial<FormFields>) => {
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
            void run(async () => onSave(input())).then(setSaved);
          }}
        >
          {target ? (
            <div className="space-y-3">
              <Alert tone="info">{c.changeIntro}</Alert>
              {linked ? <Alert tone="info">{c.changeLinked}</Alert> : null}
            </div>
          ) : null}
          <fieldset disabled={pending}>
            <ProductSections
              value={f}
              nodes={nodes}
              form={form}
              brandName={f.brand}
              locked={linked}
              lockedCodes={lockedCodes}
              lockedDetails={lockedDetails}
              brand={<BrandSelect companyId={companyId} initial={initial} value={f} disabled={linked && target.brand_id !== null} onChange={(brand_id, brand) => set({ brand_id, brand })} />}
              gtin={target ? (
                <p className="text-sm text-ink-600 wrap-anywhere">{target.gtin ? format(c.changeGtin, { gtin: target.gtin }) : c.changeGtinNone}</p>
              ) : (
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
                    {check.status === "success" ? <div className="mt-4"><GtinNotice check={check.data} self={requestId} offerLink /></div> : null}
                  </GtinChoice>
              )}
              gtinText={target ? target.gtin ?? "" : withoutGtin ? f.no_gtin_reason : f.gtin ?? ""}
              problems={{ ...fields, ...(checked ? wrong : {}) }}
              offer={target ? undefined : (
                <div className="space-y-4">
                  <label className="flex min-h-11 cursor-pointer items-center gap-2 text-sm font-medium">
                    <input type="checkbox" name="with_offer" checked={withOffer} onChange={(e) => { setSaved(false); setWithOffer(e.target.checked); }} className="h-5 w-5 accent-brand-700" />
                    {t.productForm.offerNow}
                  </label>
                  <p className="text-sm text-ink-500">{withOffer ? t.productForm.offerNowText : t.productForm.offerLater}</p>
                  {!withOffer ? null : form.unit ? (
                    <OfferFields value={offer} unit={form.unit} kinds={packages} onChange={(v) => { setSaved(false); setOffer(v); }} />
                  ) : <p className="text-sm text-ink-600">{t.productForm.offerUnit}</p>}
                </div>
              )}
              onChange={set}
              onBusy={setUploading}
            />
          </fieldset>
          {error ? <Alert>{error}</Alert> : checked && Object.keys(wrong).length > 0 ? <Alert>{t.errors.invalid_characteristics}</Alert> : null}
          {saved ? <Alert tone="success">{t.account.saved}</Alert> : null}
          <div className="flex flex-wrap gap-3">
            <Button
              type="button"
              disabled={pending || uploading || !form.ready}
              onClick={() => {
                setChecked(true);
                if (Object.keys(wrong).length > 0) return;
                if (!window.confirm(c.confirmSubmit)) return;
                void run(async () => onSubmit(input()));
              }}
            >
              {c.submit}
            </Button>
            <Button type="submit" variant="secondary" disabled={pending || uploading || !form.ready}>{c.saveDraft}</Button>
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
  disabled = false,
  onChange,
}: {
  companyId: number;
  initial: CatalogRequestFields;
  value: Pick<CatalogRequestFields, "brand" | "brand_id">;
  /** The card's brand while suppliers offer it (N3). */
  disabled?: boolean;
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
        disabled={disabled || allowed.status === "loading"}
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
