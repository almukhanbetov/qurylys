"use client";

import { useState } from "react";
import { registrationApi } from "@/lib/api";
import { pick } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useSubmit } from "@/hooks/useSubmit";
import { CONTACT_POSITIONS, LEGAL_FORMS } from "@/lib/registration";
import type { CompanyDetails } from "@/types/api";
import { Button } from "@/components/ui/Button";
import { Alert, Field } from "@/components/ui/Field";
import { Select } from "@/features/admin/parts";

/**
 * Covered by the verification; the API enforces the same list (trigger
 * companies_verification_guard, companies.keyChange, verification.keyChanged).
 */
const KEY_FIELDS = ["name", "bin", "legal_address", "representative_name", "legal_form", "vat_payer"] as const;

type TextKey = "name" | "bin" | "city" | "work_phone" | "legal_address" | "actual_address" | "representative_name" | "commercial_name" | "contact_email";

export function CompanyForm({
  initial,
  disabled = false,
  lockKeyFields = false,
  confirmKeyChange,
  submitLabel,
  onSubmit,
}: {
  initial: CompanyDetails;
  disabled?: boolean;
  /** Under review: details covered by the verification cannot change. */
  lockKeyFields?: boolean;
  /** Verified: asked before saving a change that drops the verification. */
  confirmKeyChange?: string;
  submitLabel: string;
  onSubmit: (d: CompanyDetails) => Promise<void>;
}) {
  const { t, locale } = useI18n();
  const { pending, error, run } = useSubmit();
  const options = useApiQuery("registration-options", (signal) => registrationApi.options(signal));
  const [d, setD] = useState(initial);
  const [saved, setSaved] = useState(false);

  function set(patch: Partial<CompanyDetails>) {
    setSaved(false);
    setD((prev) => ({ ...prev, ...patch }));
  }

  const a = t.account;
  const locked = (k: string) => lockKeyFields && (KEY_FIELDS as readonly string[]).includes(k);
  const text: { key: TextKey; label: string; max: number; tel?: boolean; optional?: boolean; email?: boolean }[] = [
    { key: "name", label: a.name, max: 200 },
    { key: "bin", label: a.bin, max: 12 },
    { key: "city", label: a.city, max: 100 },
    { key: "work_phone", label: a.workPhone, max: 24, tel: true },
    { key: "legal_address", label: a.legalAddress, max: 300 },
    { key: "actual_address", label: a.actualAddress, max: 300 },
    { key: "representative_name", label: a.representative, max: 120 },
    { key: "contact_email", label: a.contactEmail, max: 254, optional: true, email: true },
    { key: "commercial_name", label: a.commercialName, max: 200, optional: true },
  ];
  const okedList = options.data?.oked ?? [];
  const regimes = options.data?.tax_regimes ?? [];
  // Keep a stored code visible even if the list no longer offers it.
  const withCurrent = (list: { code: string; name_kk: string; name_ru: string }[], code: string | null | undefined) =>
    code && !list.some((o) => o.code === code) ? [{ code, name_kk: code, name_ru: code }, ...list] : list;

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault();
        const keyChanged =
          KEY_FIELDS.some((k) => {
            const now = d[k];
            return (typeof now === "string" ? now.trim() : now ?? null) !== (initial[k] ?? null);
          }) || (d.is_supplier && !initial.is_supplier);
        if (confirmKeyChange && keyChanged && !window.confirm(confirmKeyChange)) return;
        // C10: offers stay, published ones become hidden; the owner republishes them.
        if (initial.is_supplier && !d.is_supplier && !window.confirm(a.confirmSupplierRemoval)) return;
        void run(() => onSubmit(d)).then(setSaved);
      }}
    >
      <fieldset disabled={disabled || pending} className="space-y-4">
        <div className="grid gap-4 sm:grid-cols-2">
          {text.map((f) => (
            <Field
              key={f.key}
              name={f.key}
              label={f.label}
              value={d[f.key] ?? ""}
              maxLength={f.max}
              disabled={locked(f.key)}
              type={f.email ? "email" : undefined}
              inputMode={f.key === "bin" ? "numeric" : f.tel ? "tel" : undefined}
              // An old company without the field may leave it empty: the API keeps the stored value.
              onChange={(e) => set({ [f.key]: f.optional && e.target.value === "" && initial[f.key] == null ? null : e.target.value })}
              required={!f.optional}
            />
          ))}
          <Select label={a.legalForm} value={d.legal_form ?? ""} disabled={locked("legal_form")} onChange={(v) => set({ legal_form: v ? (v as "ip" | "too") : null })}>
            <option value="">{d.legal_form ? a.choose : a.notFilled}</option>
            {LEGAL_FORMS.map((f) => <option key={f} value={f}>{a.legalForms[f]}</option>)}
          </Select>
          <Select label={a.vatPayer} value={d.vat_payer == null ? "" : d.vat_payer ? "yes" : "no"} disabled={locked("vat_payer")}
            onChange={(v) => set({ vat_payer: v === "" ? null : v === "yes" })}>
            <option value="">{a.notFilled}</option>
            <option value="yes">{a.vat.yes}</option>
            <option value="no">{a.vat.no}</option>
          </Select>
          <Select label={a.oked} value={d.oked ?? ""} onChange={(v) => set({ oked: v || null })}>
            <option value="">{a.notFilled}</option>
            {withCurrent(okedList, initial.oked).map((o) => <option key={o.code} value={o.code}>{o.code} — {pick(locale, o.name_kk, o.name_ru)}</option>)}
          </Select>
          <Select label={a.taxRegime} value={d.tax_regime ?? ""} onChange={(v) => set({ tax_regime: v || null })}>
            <option value="">{a.notFilled}</option>
            {withCurrent(regimes, initial.tax_regime).map((o) => <option key={o.code} value={o.code}>{pick(locale, o.name_kk, o.name_ru)}</option>)}
          </Select>
          <Select label={a.contactPosition} value={d.contact_position ?? ""} onChange={(v) => set({ contact_position: v || null })}>
            <option value="">{a.notFilled}</option>
            {CONTACT_POSITIONS.map((p) => <option key={p} value={p}>{a.positions[p]}</option>)}
          </Select>
        </div>
        <fieldset>
          <legend className="text-sm font-medium">{a.companyType}</legend>
          <div className="mt-2 flex flex-wrap gap-4">
            <label className="flex min-h-11 items-center gap-2 text-sm">
              <input type="checkbox" className="h-5 w-5 accent-brand-700" checked={d.is_buyer} onChange={(e) => set({ is_buyer: e.target.checked })} />
              {a.buyer}
            </label>
            <label className="flex min-h-11 items-center gap-2 text-sm">
              <input type="checkbox" className="h-5 w-5 accent-brand-700" disabled={lockKeyFields && !initial.is_supplier} checked={d.is_supplier} onChange={(e) => set({ is_supplier: e.target.checked })} />
              {a.supplier}
            </label>
          </div>
        </fieldset>
        {error ? <Alert>{error}</Alert> : null}
        {saved ? <Alert tone="success">{a.saved}</Alert> : null}
        {disabled ? null : <Button type="submit">{pending ? t.common.loading : submitLabel}</Button>}
      </fieldset>
    </form>
  );
}
