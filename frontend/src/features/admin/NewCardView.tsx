"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { ApiError, cardApi } from "@/lib/api";
import { problems } from "@/lib/characteristics";
import { useI18n } from "@/lib/i18n/client";
import { useSubmit } from "@/hooks/useSubmit";
import type { CardFields, GtinConfirmation } from "@/types/api";
import { Button } from "@/components/ui/Button";
import { Alert, Card } from "@/components/ui/Field";
import { AttributeFields, GtinChoice } from "@/features/product-form/ProductFields";
import { useProductForm } from "@/features/product-form/useProductForm";
import { CardFieldsForm, GtinFields } from "./CardForm";

export function NewCardView() {
  const { t } = useI18n();
  const a = t.admin;
  const router = useRouter();
  const [f, setF] = useState<CardFields>({ category_id: 0, name_kk: "", name_ru: "", description_kk: "", description_ru: "", brand_id: null, unit: "", characteristics: {} });
  const [brandName, setBrandName] = useState<string | null>(null);
  const [g, setG] = useState<GtinConfirmation>({ gtin: "", source_kind: "manufacturer", source: "" });
  const [noGtin, setNoGtin] = useState(false);
  const [reason, setReason] = useState("");
  const [checked, setChecked] = useState(false);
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
            const { id } = await cardApi.create(
              { ...f, unit: form.unit, characteristics: form.values },
              withoutGtin ? { no_gtin_reason: reason } : g,
            );
            router.push(`/account/admin/products/${id}`);
          });
        }}
      >
        <Card title={a.card.fields}>
          <CardFieldsForm
            value={f}
            form={form}
            brandName={brandName}
            disabled={pending}
            onChange={(next, name) => {
              setF(next);
              if (name !== undefined) setBrandName(name);
            }}
          />
        </Card>
        <Card title={a.card.attributes}>
          <fieldset disabled={pending}>
            <AttributeFields
              form={form}
              chosen={f.category_id > 0}
              values={f.characteristics}
              problems={{ ...fields, ...(checked ? wrong : {}) }}
              onChange={(characteristics) => setF({ ...f, characteristics })}
            />
          </fieldset>
        </Card>
        <Card title={a.card.gtinTitle}>
          <GtinChoice allowed={!!form.template?.gtin_optional} none={noGtin} reason={reason} onNone={setNoGtin} onReason={setReason}>
            <GtinFields value={g} onChange={setG} />
          </GtinChoice>
        </Card>
        {error ? <Alert>{error}</Alert> : invalid ? <Alert>{t.errors.invalid_characteristics}</Alert> : null}
        <Button type="submit" disabled={pending || !f.category_id || !form.ready}>{pending ? t.common.loading : a.products.create}</Button>
      </form>
    </div>
  );
}
