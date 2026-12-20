"use client";

// Fields of the company form, shared by the public business registration and
// the SA's forms (create and edit a company). The markup is the registration's:
// a change here changes the public page too (e2e visual snapshots).

import { useId, type ReactNode } from "react";
import { locationsApi } from "@/lib/api";
import { pick } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { legalLink } from "@/lib/legal";
import { useApiQuery, type QueryResult } from "@/hooks/useApiQuery";
import { CONTACT_POSITIONS, formatPhone, type FieldKey, type LocationRules, type RegistrationForm } from "@/lib/registration";
import type { LocationUnit, ReferenceOption } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Icon } from "@/components/ui/Icon";

const inputBase =
  "mt-1 h-11 w-full rounded-xl border bg-white px-3 text-base text-ink-900 placeholder:text-ink-400 focus:outline-none focus:ring-2 disabled:bg-ink-50 disabled:text-ink-500";
export const inputClass = (bad: boolean) =>
  `${inputBase} ${bad ? "border-red-500 focus:border-red-600 focus:ring-red-100" : "border-ink-300 focus:border-brand-700 focus:ring-brand-200"}`;

export function Mark({ required, optional }: { required?: string; optional?: string }) {
  if (required) return <span className="text-red-700" title={required}> *<span className="sr-only">{required}</span></span>;
  if (optional) return <span className="font-normal text-ink-500"> ({optional})</span>;
  return null;
}

export function Group({ legend, required, error, id, children }: { legend: string; required?: string; error?: string; id?: string; children: ReactNode }) {
  const errId = useId();
  return (
    <fieldset className="min-w-0" aria-describedby={error ? errId : undefined}>
      <legend className="text-sm font-semibold text-ink-900" id={id} tabIndex={id ? -1 : undefined}>
        {legend}
        <Mark required={required} />
      </legend>
      <div className="mt-2">{children}</div>
      {error ? <p id={errId} className="mt-1 text-sm text-red-700">{error}</p> : null}
    </fieldset>
  );
}

export type Places = {
  regions: QueryResult<LocationUnit[]>;
  districts: QueryResult<LocationUnit[]>;
  settlements: QueryResult<LocationUnit[]>;
  region?: LocationUnit;
  district?: LocationUnit;
  /** null: no classifier loaded, the city is typed as before. */
  rules: LocationRules;
};

const noUnits = () => Promise.resolve<LocationUnit[]>([]);

/** The lists of the location fields for the codes chosen so far. */
export function useLocationLists(region: string, district: string): Places {
  const regions = useApiQuery("loc-regions", (signal) => locationsApi.children("", signal));
  const regionUnit = regions.data?.find((u) => u.code === region);
  const districts = useApiQuery(`loc-children:${region}`, (signal) => (region ? locationsApi.children(region, signal) : noUnits()));
  const districtUnit = region ? districts.data?.find((u) => u.code === district) : undefined;
  const needSettlement = !!districtUnit && !districtUnit.is_settlement && districtUnit.has_settlements;
  const settlements = useApiQuery(`loc-settlements:${needSettlement ? district : ""}`,
    (signal) => (needSettlement ? locationsApi.settlements(district, signal) : noUnits()));
  const rules: LocationRules = regions.status === "success" && regions.data.length === 0
    ? null
    : { district: !regionUnit?.is_settlement, locality: needSettlement };
  return { regions, districts, settlements, region: regionUnit, district: districtUnit, rules };
}

/**
 * Region or city of republican significance → district or city → settlement.
 * The form keeps only codes, so a language switch shows the same choice in the
 * other language; a change of a field clears the fields below it.
 */
export function LocationFields({
  f,
  set,
  err,
  places,
}: {
  f: RegistrationForm;
  set: (patch: Partial<RegistrationForm>) => void;
  err: (k: FieldKey) => string | undefined;
  places: Places;
}) {
  const { t, locale } = useI18n();
  const r = t.registration;
  const name = (u: LocationUnit) => pick(locale, u.name_kk, u.name_ru);
  const cityChosen = !!places.region?.is_settlement;
  const showDistrict = f.region !== "" && !(cityChosen && places.districts.status === "success" && places.districts.data.length === 0);

  function select(
    id: "region" | "district" | "locality",
    q: QueryResult<LocationUnit[]>,
    placeholder: string,
    label: (u: LocationUnit) => string,
    onPick: (code: string) => void,
  ) {
    const units = q.status === "loading" ? [] : (q.data ?? []);
    return function LocationSelect(p: { id: string; "aria-invalid"?: true; "aria-describedby"?: string; name: string }) {
      return (
        <>
          <select {...p} className={inputClass(!!err(id))} value={f[id]} disabled={q.status !== "success"}
            onChange={(e) => onPick(e.target.value)}>
            <option value="">{q.status === "loading" ? t.common.loading : placeholder}</option>
            {units.map((u) => <option key={u.code} value={u.code}>{label(u)}</option>)}
          </select>
          {q.status === "error" ? (
            <p className="mt-1 flex flex-wrap items-center gap-2 text-sm text-red-700" role="alert">
              {r.locationError}
              <button type="button" className="font-semibold text-brand-700 underline" onClick={q.retry}>{t.common.retry}</button>
            </p>
          ) : null}
        </>
      );
    };
  }

  return (
    <>
      <Input id="region" label={r.region} required={r.required} error={err("region")} hint={r.locationHint}>
        {select("region", places.regions, r.regionPlaceholder, name, (code) => set({ region: code, district: "", locality: "" }))}
      </Input>
      {showDistrict ? (
        <Input id="district" label={cityChosen ? r.cityDistrict : r.district}
          required={cityChosen ? undefined : r.required} optional={cityChosen ? r.optional : undefined} error={err("district")}>
          {select("district", places.districts, cityChosen ? r.cityDistrictPlaceholder : r.districtPlaceholder, name,
            (code) => set({ district: code, locality: "" }))}
        </Input>
      ) : null}
      {places.rules?.locality ? (
        <Input id="locality" label={r.locality} required={r.required} error={err("locality")}>
          {select("locality", places.settlements, r.localityPlaceholder,
            (u) => {
              const within = pick(locale, u.within_kk ?? "", u.within_ru ?? "");
              return within ? `${name(u)} (${within})` : name(u);
            },
            (code) => set({ locality: code }))}
        </Input>
      ) : null}
    </>
  );
}

export function Input({
  id,
  label,
  required,
  optional,
  hint,
  error,
  children,
}: {
  id: string;
  label: string;
  required?: string;
  optional?: string;
  hint?: string;
  error?: string;
  children: (props: { id: string; "aria-invalid"?: true; "aria-describedby"?: string; name: string }) => ReactNode;
}) {
  const fullId = `reg-${id}`;
  const desc = [error ? `${fullId}-error` : "", hint ? `${fullId}-hint` : ""].filter(Boolean).join(" ");
  return (
    <div className="min-w-0">
      <label htmlFor={fullId} className="text-sm font-semibold text-ink-900">
        {label}
        <Mark required={required} optional={optional} />
      </label>
      {children({ id: fullId, name: id, "aria-invalid": error ? true : undefined, "aria-describedby": desc || undefined })}
      {error ? <p id={`${fullId}-error`} className="mt-1 text-sm text-red-700">{error}</p> : null}
      {hint ? <p id={`${fullId}-hint`} className="mt-1 text-xs text-ink-500">{hint}</p> : null}
    </div>
  );
}

export function Consent({
  id,
  checked,
  onChange,
  label,
  link,
  target,
  soon,
  error,
}: {
  id: string;
  checked: boolean;
  onChange: (v: boolean) => void;
  label: string;
  link: string;
  target: ReturnType<typeof legalLink>;
  soon: string;
  error?: string;
}) {
  return (
    <div>
      <div className="flex flex-wrap items-start justify-between gap-x-6 gap-y-1">
        <label className="flex min-h-11 flex-1 basis-72 cursor-pointer items-start gap-3 text-sm">
          <input id={`reg-${id}`} type="checkbox" className="mt-0.5 h-5 w-5 shrink-0 accent-brand-700" checked={checked}
            aria-invalid={error ? true : undefined} onChange={(e) => onChange(e.target.checked)} />
          <span>
            {label}
            <span className="text-red-700"> *</span>
          </span>
        </label>
        {/* An approved text is linked in lib/legal.ts; until then the link is shown disabled, not as a working page. */}
        {target ? (
          <a href={target.href} className="text-sm font-semibold text-brand-700 hover:underline"
            {...(target.external ? { target: "_blank", rel: "noopener noreferrer" } : {})}>
            {link}
          </a>
        ) : (
          <span aria-disabled="true" className="flex items-center gap-2 text-sm text-ink-500 underline decoration-dotted">
            {link}
            <Badge tone="muted">{soon}</Badge>
          </span>
        )}
      </div>
      {error ? <p className="ml-8 text-sm text-red-700">{error}</p> : null}
    </div>
  );
}

/** Kind of company, requisites, location and the contact person, as on the registration page. */
export function CompanyFields({
  f,
  set,
  err,
  places,
  okedList,
  regimes,
  optionsLoaded,
}: {
  f: RegistrationForm;
  set: (patch: Partial<RegistrationForm>) => void;
  err: (k: FieldKey) => string | undefined;
  places: Places;
  okedList: ReferenceOption[];
  regimes: ReferenceOption[];
  optionsLoaded: boolean;
}) {
  const { t, locale } = useI18n();
  const r = t.registration;
  const a = t.account;
  const binLabel = f.legalForm === "ip" ? r.binLabel.ip : f.legalForm === "too" ? r.binLabel.too : r.binLabel.any;
  return (
    <>
      <Group legend={r.role} required={r.required}>
        <div className="grid gap-3 md:grid-cols-2">
          {(["buyer", "supplier"] as const).map((role) => (
            <label
              key={role}
              className="flex min-h-20 cursor-pointer items-start gap-3 rounded-2xl border border-ink-200 p-4 transition-colors hover:border-brand-300 has-checked:border-brand-600 has-checked:bg-brand-50 has-focus-visible:ring-2 has-focus-visible:ring-brand-300"
            >
              <Icon name={role === "buyer" ? "cart" : "box"} className="mt-0.5 h-7 w-7 shrink-0 text-brand-700" />
              <span className="min-w-0 flex-1">
                <span className="block font-semibold">{r.roles[role].title}</span>
                <span className="block text-sm text-ink-600">{r.roles[role].text}</span>
              </span>
              <input type="radio" name="role" className="mt-1 h-5 w-5 shrink-0 accent-brand-700" checked={f.role === role} onChange={() => set({ role })} />
            </label>
          ))}
        </div>
        <p className="mt-2 text-xs text-ink-500">{r.roleHint}</p>
      </Group>

      <Group legend={a.legalForm} required={r.required} error={err("legalForm")} id="reg-legalForm">
        <div className="flex flex-wrap gap-x-8 gap-y-2">
          {(["ip", "too"] as const).map((lf) => (
            <label key={lf} className="flex min-h-11 cursor-pointer items-center gap-2 text-sm">
              <input type="radio" name="legal_form" className="h-5 w-5 accent-brand-700" checked={f.legalForm === lf} onChange={() => set({ legalForm: lf })} />
              {a.legalForms[lf]}
            </label>
          ))}
        </div>
      </Group>

      <div className="grid gap-x-6 gap-y-4 md:grid-cols-2">
        <Input id="bin" label={binLabel} required={r.required} error={err("bin")}>
          {(p) => (
            <input {...p} className={inputClass(!!err("bin"))} value={f.bin} inputMode="numeric" autoComplete="off" maxLength={12}
              placeholder={r.binPlaceholder} onChange={(e) => set({ bin: e.target.value.replace(/\D/g, "").slice(0, 12) })} />
          )}
        </Input>
        <Input id="name" label={r.nameLabel} required={r.required} error={err("name")}>
          {(p) => (
            <input {...p} className={inputClass(!!err("name"))} value={f.name} maxLength={200} autoComplete="organization"
              placeholder={r.namePlaceholder} onChange={(e) => set({ name: e.target.value })} />
          )}
        </Input>
        <Input id="oked" label={a.oked} required={r.required} error={err("oked")}
          hint={optionsLoaded && okedList.length === 0 ? r.referenceMissing : undefined}>
          {(p) => (
            <select {...p} className={inputClass(!!err("oked"))} value={f.oked} disabled={okedList.length === 0} onChange={(e) => set({ oked: e.target.value })}>
              <option value="">{r.okedPlaceholder}</option>
              {okedList.map((o: ReferenceOption) => (
                <option key={o.code} value={o.code}>{o.code} — {pick(locale, o.name_kk, o.name_ru)}</option>
              ))}
            </select>
          )}
        </Input>
        <Group legend={a.vatPayer} required={r.required} error={err("vat")} id="reg-vat">
          <div className="flex min-h-11 flex-wrap items-center gap-x-8 gap-y-2">
            {(["yes", "no"] as const).map((v) => (
              <label key={v} className="flex min-h-11 cursor-pointer items-center gap-2 text-sm">
                <input type="radio" name="vat" className="h-5 w-5 accent-brand-700" checked={f.vat === v} onChange={() => set({ vat: v })} />
                {a.vat[v]}
              </label>
            ))}
          </div>
        </Group>
        <Input id="taxRegime" label={a.taxRegime} required={r.required} error={err("taxRegime")}
          hint={optionsLoaded && regimes.length === 0 ? r.referenceMissing : undefined}>
          {(p) => (
            <select {...p} className={inputClass(!!err("taxRegime"))} value={f.taxRegime} disabled={regimes.length === 0} onChange={(e) => set({ taxRegime: e.target.value })}>
              <option value="">{r.regimePlaceholder}</option>
              {regimes.map((o: ReferenceOption) => (
                <option key={o.code} value={o.code}>{pick(locale, o.name_kk, o.name_ru)}</option>
              ))}
            </select>
          )}
        </Input>
        <Input id="commercialName" label={a.commercialName} required={r.required} error={err("commercialName")}>
          {(p) => (
            <input {...p} className={inputClass(!!err("commercialName"))} value={f.commercialName} maxLength={200}
              placeholder={r.commercialPlaceholder} onChange={(e) => set({ commercialName: e.target.value })} />
          )}
        </Input>
        <Input id="legalAddress" label={r.legalAddressLabel} required={r.required} error={err("legalAddress")}>
          {(p) => (
            <input {...p} className={inputClass(!!err("legalAddress"))} value={f.legalAddress} maxLength={300}
              placeholder={r.legalAddressPlaceholder} onChange={(e) => set({ legalAddress: e.target.value })} />
          )}
        </Input>
        <Input id="actualAddress" label={r.actualAddressLabel} required={r.required} error={err("actualAddress")}>
          {(p) => (
            <input {...p} className={inputClass(!!err("actualAddress"))} value={f.actualAddress} maxLength={300}
              placeholder={r.actualAddressPlaceholder} onChange={(e) => set({ actualAddress: e.target.value })} />
          )}
        </Input>
        {places.rules === null ? (
          <Input id="city" label={r.city} required={r.required} error={err("city")} hint={r.cityHint}>
            {(p) => (
              <input {...p} className={inputClass(!!err("city"))} value={f.city} maxLength={100} autoComplete="address-level2"
                onChange={(e) => set({ city: e.target.value })} />
            )}
          </Input>
        ) : (
          <LocationFields f={f} set={set} err={err} places={places} />
        )}
      </div>

      <div>
        <h2 className="text-xl font-bold">{r.contactTitle}</h2>
        <div className="mt-3 grid gap-x-6 gap-y-4 md:grid-cols-2">
          <Input id="fullName" label={r.fullName} required={r.required} error={err("fullName")}>
            {(p) => (
              <input {...p} className={inputClass(!!err("fullName"))} value={f.fullName} maxLength={120} autoComplete="name"
                placeholder={r.fullNamePlaceholder} onChange={(e) => set({ fullName: e.target.value })} />
            )}
          </Input>
          <Input id="position" label={a.contactPosition} required={r.required} error={err("position")}>
            {(p) => (
              <select {...p} className={inputClass(!!err("position"))} value={f.position}
                onChange={(e) => set({ position: e.target.value as RegistrationForm["position"] })}>
                <option value="">{a.choose}</option>
                {CONTACT_POSITIONS.map((pos) => <option key={pos} value={pos}>{a.positions[pos]}</option>)}
              </select>
            )}
          </Input>
          <Input id="phone" label={r.phone} required={r.required} error={err("phone")}>
            {(p) => (
              <input {...p} className={inputClass(!!err("phone"))} value={f.phone} type="tel" inputMode="tel" autoComplete="tel"
                placeholder={r.phonePlaceholder} onChange={(e) => set({ phone: formatPhone(e.target.value) })} />
            )}
          </Input>
          <Input id="email" label={a.contactEmail} required={r.required} error={err("email")}>
            {(p) => (
              <input {...p} className={inputClass(!!err("email"))} value={f.email} type="email" autoComplete="email" maxLength={254}
                placeholder={r.emailPlaceholder} onChange={(e) => set({ email: e.target.value.trim() })} />
            )}
          </Input>
        </div>
      </div>
    </>
  );
}
