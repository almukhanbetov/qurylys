"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { api, ApiError, cardApi } from "@/lib/api";
import { problems } from "@/lib/characteristics";
import { detailsText, parseDetails, type DetailsText } from "@/lib/details";
import { useI18n } from "@/lib/i18n/client";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useSubmit } from "@/hooks/useSubmit";
import type { CardFields, GtinConfirmation } from "@/types/api";
import { Button } from "@/components/ui/Button";
import { Alert, Card } from "@/components/ui/Field";
import { QueryState } from "@/features/account/QueryState";
import { GtinChoice } from "@/features/product-form/ProductFields";
import { ProductSections } from "@/features/product-form/ProductSections";
import { useProductForm } from "@/features/product-form/useProductForm";
import { BrandPicker } from "./BrandPicker";
import { GtinFields } from "./CardForm";

export function NewCardView() {
  const { t } = useI18n();
  const a = t.admin;
  const router = useRouter();
  const tree = useApiQuery("category-tree", (signal) => api.categoryTree(signal));
  const [f, setF] = useState<Omit<CardFields, "details"> & { details: DetailsText }>({ category_id: 0, name_kk: "", name_ru: "", description_kk: "", description_ru: "", brand_id: null, unit: "", characteristics: {}, details: detailsText(), image_ids: [] });
  const [brandName, setBrandName] = useState<string | null>(null);
  const [g, setG] = useState<GtinConfirmation>({ gtin: "", source_kind: "manufacturer", source: "" });
  const [noGtin, setNoGtin] = useState(false);
  const [reason, setReason] = useState("");
  const [checked, setChecked] = useState(false);
  const [uploading, setUploading] = useState(false);
  const { pending, error, fields, run } = useSubmit();
  const form = useProductForm(f.category_id || null, f.unit, f.characteristics);
  const wrong = problems(form.template, f.characteristics);
  const invalid = checked && Object.keys(wrong).length > 0;
  const withoutGtin = noGtin && !!form.template?.gtin_optional;

  return (
    <div className="space-y-4">
      <Link href="/account/admin/products" className="text-sm font-semibold text-brand-700 hover:underline">
        {a.back}
      </Link>
      <h1 className="text-2xl font-bold">{a.card.newTitle}</h1>
      <Alert tone="info">{a.card.newText}</Alert>
      <form
        className="space-y-4"
        onSubmit={(e) => {
          e.preventDefault();
          setChecked(true);
          if (Object.keys(wrong).length > 0) return;
          void run(async () => {
            if (withoutGtin && !reason.trim()) throw new ApiError(400, "invalid_no_gtin_reason", "");
            const details = parseDetails(f.details);
            if (details.wrong) throw new ApiError(400, `invalid_${details.wrong}`, "");
            const { id } = await cardApi.create(
              { ...f, unit: form.unit, characteristics: form.values, details: details.value },
              withoutGtin ? { no_gtin_reason: reason } : g,
            );
            router.push(`/account/admin/products/${id}`);
          });
        }}
      >
        <Card>
          <QueryState result={tree}>
            {(nodes) => (
              <fieldset disabled={pending}>
                <ProductSections
                  value={{ ...f, category_id: f.category_id || null }}
                  nodes={nodes}
                  form={form}
                  brandName={brandName}
                  onBusy={setUploading}
                  required
                  brand={<BrandPicker label={t.catalogRequests.brand} value={f.brand_id} current={brandName} allowNone onChange={(id, name) => { setF((prev) => ({ ...prev, brand_id: id })); setBrandName(name); }} />}
                  gtin={(
                    <GtinChoice allowed={!!form.template?.gtin_optional} none={noGtin} reason={reason} onNone={setNoGtin} onReason={setReason}>
                      <GtinFields value={g} onChange={setG} />
                    </GtinChoice>
                  )}
                  gtinText={withoutGtin ? reason : g.gtin}
                  problems={{ ...fields, ...(checked ? wrong : {}) }}
                  onChange={({ category_id, ...patch }) => setF((prev) => ({ ...prev, ...patch, ...(category_id === undefined ? {} : { category_id: category_id ?? 0 }) }))}
                />
              </fieldset>
            )}
          </QueryState>
        </Card>
        {error ? <Alert>{error}</Alert> : invalid ? <Alert>{t.errors.invalid_characteristics}</Alert> : null}
        <Button type="submit" disabled={pending || uploading || !f.category_id || !form.ready}>{pending ? t.common.loading : a.products.create}</Button>
      </form>
    </div>
  );
}
