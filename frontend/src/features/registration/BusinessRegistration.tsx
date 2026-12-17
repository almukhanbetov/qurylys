"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useId, useRef, useState, type ReactNode } from "react";
import { ApiError, authApi, companyApi, locationsApi, registrationApi, verificationApi } from "@/lib/api";
import { format, pick } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { hardNavigate } from "@/lib/redirect";
import { legalLink } from "@/lib/legal";
import { useApiQuery, type QueryResult } from "@/hooks/useApiQuery";
import {
  CONTACT_POSITIONS,
  MAX_DOCUMENTS,
  SERVER_FIELDS,
  fileProblem,
  formatPhone,
  requiredDocuments,
  requiredFields,
  validateForm,
  type FieldKey,
  type LocationRules,
  type RegistrationForm,
} from "@/lib/registration";
import type { CompanyDetails, LocationUnit, ReferenceOption, VerificationStatus } from "@/types/api";
import { Button } from "@/components/ui/Button";
import { Badge } from "@/components/ui/Badge";
import { Icon, type IconName } from "@/components/ui/Icon";
import { CodeForm } from "@/features/auth/CodeForm";
import { VerificationBadge } from "@/features/account/VerificationParts";

type Me = { full_name: string; email: string | null } | null;
type Files = { registration: File | null; authority: File | null; other: File[] };
type Phase = "checking" | "code" | "company" | "upload" | "submit";
/** "c:<client key>" or "s:<API error code>": translated at render, so a language switch keeps them. */
type Problems = Partial<Record<FieldKey, string>>;

const inputBase =
  "mt-1 h-11 w-full rounded-xl border bg-white px-3 text-base text-ink-900 placeholder:text-ink-400 focus:outline-none focus:ring-2 disabled:bg-ink-50 disabled:text-ink-500";
const inputClass = (bad: boolean) =>
  `${inputBase} ${bad ? "border-red-500 focus:border-red-600 focus:ring-red-100" : "border-ink-300 focus:border-brand-700 focus:ring-brand-200"}`;
const ACCEPT = ".pdf,.jpg,.jpeg,.png,application/pdf,image/jpeg,image/png";

export function BusinessRegistration({ me, role }: { me: Me; role: RegistrationForm["role"] }) {
  const { t, locale } = useI18n();
  const r = t.registration;
  const a = t.account;
  const router = useRouter();
  const options = useApiQuery("registration-options", (signal) => registrationApi.options(signal));
  const [f, setF] = useState<RegistrationForm>(() => ({
    role, legalForm: "too", bin: "", name: "", oked: "", vat: "", taxRegime: "", commercialName: "", city: "", region: "", district: "", locality: "",
    legalAddress: "", actualAddress: "", fullName: me?.full_name ?? "", position: "", phone: "", email: me?.email ?? "",
    password: "", consentData: false, consentTerms: false,
  }));
  const [files, setFiles] = useState<Files>({ registration: null, authority: null, other: [] });
  const [problems, setProblems] = useState<Problems>({});
  const [general, setGeneral] = useState<string | null>(null);
  const [phase, setPhase] = useState<Phase | null>(null);
  const [uploads, setUploads] = useState({ done: 0, total: 0 });
  const [challenge, setChallenge] = useState<string | null>(null);
  const [signedIn, setSignedIn] = useState(me !== null);
  const [done, setDone] = useState<VerificationStatus | null>(null);
  // What already exists on the server: a retry continues instead of creating it again.
  const progress = useRef<{ companyId: number | null; requestReady: boolean; uploaded: Set<File>; accountCreated: boolean }>({
    companyId: null, requestReady: false, uploaded: new Set(), accountCreated: false,
  });

  const places = useLocationLists(f.region, f.district);

  const set = (patch: Partial<RegistrationForm>) => {
    setF((x) => ({ ...x, ...patch }));
    setProblems((p) => {
      const next = { ...p };
      for (const k of Object.keys(patch)) delete next[k as FieldKey];
      return next;
    });
  };

  const text = (code: string | undefined, field?: FieldKey): string | undefined => {
    if (!code) return undefined;
    const fe = r.fieldErrors;
    if (code.startsWith("s:")) return (t.errors as Record<string, string>)[code.slice(2)] ?? t.common.errorText;
    switch (code.slice(2)) {
      case "required":
        if (field === "consentData" || field === "consentTerms") return fe.consent;
        if (field === "registrationDoc" || field === "authorityDoc") return fe.file;
        return fe.required;
      case "invalid":
        return field === "phone" ? fe.phone : field === "email" ? fe.email : field === "bin" ? fe.binDigits : fe.invalid;
      case "checksum":
        return fe.checksum;
      case "short":
        return fe.short;
      case "type":
        return r.fileType;
      case "size":
        return r.fileSize;
      case "many":
        return format(r.tooMany, { max: MAX_DOCUMENTS });
      case "errorsTitle":
        return r.errorsTitle;
      case "resume":
        return r.resumeHint;
    }
    return fe.invalid;
  };

  function details(): CompanyDetails {
    return {
      name: f.name, bin: f.bin, legal_address: f.legalAddress, actual_address: f.actualAddress,
      // By КАТО the server writes the city from the classifier.
      ...(places.rules === null
        ? { city: f.city }
        : { city: "", location: { region: f.region, district: f.district, locality: f.locality } }),
      work_phone: f.phone, representative_name: f.fullName, is_buyer: f.role === "buyer", is_supplier: f.role === "supplier",
      legal_form: f.legalForm || null, oked: f.oked || null, vat_payer: f.vat === "" ? null : f.vat === "yes",
      tax_regime: f.taxRegime || null, commercial_name: f.commercialName, contact_position: f.position || null, contact_email: f.email,
    };
  }
  const consents = { personal_data: f.consentData, terms: f.consentTerms };

  function focusFirst(keys: FieldKey[]) {
    const first = keys[0];
    if (first) setTimeout(() => document.getElementById(`reg-${first}`)?.focus(), 0);
  }

  /** An API error goes next to its field when it names one, otherwise above the button. */
  function fail(err: unknown) {
    setPhase(null);
    const code = err instanceof ApiError ? err.code : "";
    const field: FieldKey | undefined =
      code === "bin_taken" ? "bin"
      : code === "document_required" ? "registrationDoc"
      : code === "authority_document_required" ? "authorityDoc"
      : code.startsWith("invalid_") ? SERVER_FIELDS[code.slice(8)] : undefined;
    if (field) {
      setProblems((p) => ({ ...p, [field]: "s:" + code }));
      // The account was created on this page: say that a retry will not create it again.
      setGeneral(progress.current.accountCreated ? "c:resume" : null);
      focusFirst([field]);
    } else {
      setGeneral("s:" + code);
    }
  }

  async function finish() {
    const p = progress.current;
    setGeneral(null);
    setPhase("company");
    if (p.companyId === null) {
      p.companyId = (await companyApi.create(details(), consents)).id;
    } else {
      await companyApi.update(p.companyId, details());
    }
    const id = p.companyId;
    if (!p.requestReady) {
      try {
        await verificationApi.create(id);
      } catch (err) {
        if (!(err instanceof ApiError && err.code === "verification_exists")) throw err;
      }
      p.requestReady = true;
    }
    const queue: [File, "registration" | "authority" | "other"][] = [];
    if (files.registration) queue.push([files.registration, "registration"]);
    if (files.authority) queue.push([files.authority, "authority"]);
    for (const o of files.other) queue.push([o, "other"]);
    setPhase("upload");
    setUploads({ done: queue.filter(([file]) => p.uploaded.has(file)).length, total: queue.length });
    for (const [file, kind] of queue) {
      if (p.uploaded.has(file)) continue;
      await verificationApi.upload(id, kind, file);
      p.uploaded.add(file);
      setUploads((u) => ({ ...u, done: u.done + 1 }));
    }
    setPhase("submit");
    await verificationApi.submit(id);
    const v = await verificationApi.get(id);
    setPhase(null);
    setDone(v.status);
    window.scrollTo({ top: 0 });
  }

  async function submit() {
    if (phase) return;
    const found = validateForm(f, files, !signedIn, places.rules);
    const keys = Object.keys(found) as FieldKey[];
    if (keys.length > 0) {
      setProblems(Object.fromEntries(keys.map((k) => [k, "c:" + found[k]])));
      setGeneral("c:errorsTitle");
      focusFirst(keys);
      return;
    }
    setProblems({});
    setGeneral(null);
    try {
      if (!signedIn) {
        setPhase("checking");
        await registrationApi.check(details(), consents);
        setPhase("code");
        const c = await authApi.register({ full_name: f.fullName, contact: f.email, password: f.password });
        setPhase(null);
        setChallenge(c.challenge);
        return;
      }
      await finish();
    } catch (err) {
      fail(err);
    }
  }

  function pickFile(slot: "registration" | "authority" | "other", list: FileList | null) {
    const chosen = Array.from(list ?? []);
    if (chosen.length === 0) return;
    const key: FieldKey = slot === "registration" ? "registrationDoc" : slot === "authority" ? "authorityDoc" : "otherDocs";
    const bad = chosen.map(fileProblem).find(Boolean);
    if (bad) {
      setProblems((p) => ({ ...p, [key]: "c:" + bad }));
      return;
    }
    const count = (files.registration ? 1 : 0) + (files.authority ? 1 : 0) + files.other.length;
    const adding = slot === "other" ? chosen.length : (files[slot] ? 0 : 1);
    if (count + adding > MAX_DOCUMENTS) {
      setProblems((p) => ({ ...p, [key]: "c:many" }));
      return;
    }
    setProblems((p) => {
      const next = { ...p };
      delete next[key];
      return next;
    });
    setFiles((x) => (slot === "other" ? { ...x, other: [...x.other, ...chosen] } : { ...x, [slot]: chosen[0] }));
  }

  const companyReady = requiredFields(places.rules).every((k) => String(f[k]).trim() !== "");
  const needDocs = requiredDocuments(f.legalForm);
  const docsReady = needDocs.every((k) => files[k] !== null);
  const steps: { label: string; state: "done" | "current" | "next" }[] = done
    ? [{ label: r.steps.company, state: "done" }, { label: r.steps.documents, state: "done" }, { label: r.steps.verification, state: "current" }]
    : [
        { label: r.steps.company, state: companyReady ? "done" : "current" },
        { label: r.steps.documents, state: docsReady ? "done" : companyReady ? "current" : "next" },
        { label: r.steps.verification, state: "next" },
      ];

  const okedList = options.data?.oked ?? [];
  const regimes = options.data?.tax_regimes ?? [];
  const optionsLoaded = options.data !== undefined;
  const err = (k: FieldKey) => text(problems[k], k);
  const busy = phase !== null;
  const binLabel = f.legalForm === "ip" ? r.binLabel.ip : f.legalForm === "too" ? r.binLabel.too : r.binLabel.any;

  return (
    <div className="bg-linear-to-br from-brand-900 via-brand-900 to-brand-800">
      <div className="mx-auto grid max-w-7xl gap-6 px-4 py-6 sm:py-10 lg:grid-cols-[minmax(0,19rem)_minmax(0,1fr)] lg:gap-10">
        <Aside />
        <section className="min-w-0 rounded-2xl bg-white p-4 shadow-xl sm:p-8" aria-labelledby="reg-title">
          <Stepper steps={steps} />
          {done ? (
            <Done status={done} />
          ) : challenge ? (
            <div className="mx-auto max-w-md space-y-4 py-4">
              <h2 id="reg-title" className="text-2xl font-bold">{r.codeTitle}</h2>
              <CodeForm
                contact={f.email}
                onBack={() => setChallenge(null)}
                onConfirm={async (code) => {
                  await authApi.confirmRegistration({ challenge, code });
                  progress.current.accountCreated = true;
                  setChallenge(null);
                  // Server components (the header) see the new session; this form keeps its state.
                  router.refresh();
                  setSignedIn(true);
                  // The account exists now; the rest continues on the form, errors show next to the fields.
                  void finish().catch(fail);
                }}
              >
                <p className="text-sm text-ink-600">{r.codeExisting}</p>
              </CodeForm>
            </div>
          ) : (
            <form
              noValidate
              onSubmit={(e) => {
                e.preventDefault();
                void submit();
              }}
            >
              <fieldset disabled={busy} className="min-w-0 space-y-6">
                <header>
                  <h1 id="reg-title" className="text-2xl font-bold sm:text-3xl">{r.title}</h1>
                  <p className="mt-1 text-sm text-ink-600">{r.subtitle}</p>
                </header>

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

                <div>
                  <h2 className="text-xl font-bold">{r.documentsTitle}</h2>
                  <p className="mt-1 text-xs text-ink-500">{r.filesPrivate}</p>
                  <div className="mt-3 grid gap-4 md:grid-cols-3">
                    <DocumentCard slot="registration" required={needDocs.includes("registration") ? r.required : undefined} files={files.registration ? [files.registration] : []}
                      error={err("registrationDoc")} onPick={(l) => pickFile("registration", l)}
                      onRemove={() => setFiles((x) => ({ ...x, registration: null }))} />
                    <DocumentCard slot="authority" required={needDocs.includes("authority") ? r.required : undefined} files={files.authority ? [files.authority] : []}
                      error={err("authorityDoc")} onPick={(l) => pickFile("authority", l)}
                      onRemove={() => setFiles((x) => ({ ...x, authority: null }))} />
                    <DocumentCard slot="other" files={files.other} multiple error={err("otherDocs")} onPick={(l) => pickFile("other", l)}
                      onRemove={(i) => setFiles((x) => ({ ...x, other: x.other.filter((_, j) => j !== i) }))} />
                  </div>
                </div>

                {signedIn ? (
                  me ? <p className="rounded-xl bg-ink-50 p-3 text-sm text-ink-700">{format(r.signedInAs, { name: me.full_name })}</p> : null
                ) : (
                  <div className="rounded-2xl border border-ink-200 p-4">
                    <h2 className="text-lg font-bold">{r.accountTitle}</h2>
                    <p className="mt-1 text-sm text-ink-600">{r.accountText}</p>
                    <div className="mt-3 grid gap-4 md:grid-cols-2">
                      <Input id="password" label={t.auth.password} required={r.required} error={err("password")} hint={t.auth.passwordHint}>
                        {(p) => (
                          <input {...p} className={inputClass(!!err("password"))} type="password" value={f.password} autoComplete="new-password"
                            maxLength={128} onChange={(e) => set({ password: e.target.value })} />
                        )}
                      </Input>
                      <div className="space-y-1 text-sm md:pt-7">
                        <p>
                          {r.haveAccount}{" "}
                          <Link href="/login?next=/register" className="font-semibold text-brand-700 hover:underline">{r.login}</Link>
                        </p>
                        <p className="text-ink-600">
                          {r.personalOnly}{" "}
                          <Link href="/register/account" className="font-semibold text-brand-700 hover:underline">{r.personalLink}</Link>
                        </p>
                      </div>
                    </div>
                  </div>
                )}

                <div className="space-y-3">
                  <Consent id="consentData" checked={f.consentData} onChange={(v) => set({ consentData: v })} label={r.consentData}
                    link={r.privacyLink} target={legalLink("privacy", locale)} soon={r.soon} error={err("consentData")} />
                  <Consent id="consentTerms" checked={f.consentTerms} onChange={(v) => set({ consentTerms: v })} label={r.consentTerms}
                    link={r.termsLink} target={legalLink("terms", locale)} soon={r.soon} error={err("consentTerms")} />
                </div>

                {general && !(general === "c:errorsTitle" && Object.keys(problems).length === 0) ? (
                  <p role="alert" className="rounded-xl bg-red-50 p-3 text-sm font-medium text-red-800">{text(general)}</p>
                ) : null}
                <Button type="submit" disabled={busy} className="h-14 w-full text-base">
                  {busy ? t.common.loading : r.submit}
                  {busy ? null : <Icon name="chevronRight" className="h-5 w-5" />}
                </Button>
                <p aria-live="polite" className="min-h-5 text-center text-sm text-ink-600">
                  {phase === "upload" ? format(r.phases.upload, uploads) : phase ? r.phases[phase] : ""}
                </p>
              </fieldset>
            </form>
          )}
        </section>
      </div>
    </div>
  );
}

function Aside() {
  const { t } = useI18n();
  const r = t.registration;
  const items: [IconName, string][] = [
    ["lock", r.benefits.wholesale],
    ["layers", r.benefits.suppliers],
    ["shield", r.benefits.catalog],
    ["chart", r.benefits.growth],
  ];
  return (
    <aside className="min-w-0 text-white">
      <p className="text-3xl font-bold leading-tight sm:text-4xl">{r.pageTitle}</p>
      <p className="mt-3 text-base text-brand-100 sm:text-lg">{r.lead}</p>
      <ul className="mt-6 grid gap-4 sm:grid-cols-2 lg:grid-cols-1">
        {items.map(([icon, label]) => (
          <li key={icon} className="flex items-start gap-3">
            <Icon name={icon} className="h-8 w-8 shrink-0 text-accent-400" />
            <span className="pt-1 font-medium">{label}</span>
          </li>
        ))}
      </ul>
      <p className="mt-6 flex gap-3 rounded-2xl border border-white/40 p-4 text-sm text-brand-50">
        <Icon name="eyeOff" className="h-7 w-7 shrink-0" />
        <span>{r.access}</span>
      </p>
    </aside>
  );
}

function Stepper({ steps }: { steps: { label: string; state: "done" | "current" | "next" }[] }) {
  const { t } = useI18n();
  return (
    <ol className="mb-6 flex items-center gap-2 overflow-hidden text-sm sm:gap-3">
      {steps.map((s, i) => (
        <li key={s.label} className="flex min-w-0 flex-1 items-center gap-2 last:flex-none sm:gap-3" aria-current={s.state === "current" ? "step" : undefined}>
          <span
            className={`flex h-8 w-8 shrink-0 items-center justify-center rounded-full text-sm font-bold ${
              s.state === "next" ? "bg-ink-200 text-ink-600" : "bg-brand-700 text-white"
            }`}
          >
            {s.state === "done" ? <Icon name="check" className="h-4 w-4" /> : i + 1}
          </span>
          {/* Narrow screens: only the current step is named; the others keep the name for screen readers. */}
          <span className={`min-w-0 truncate ${s.state === "current" ? "font-bold text-ink-900" : "sr-only text-ink-600 sm:not-sr-only"}`}>
            {s.label}
            <span className="sr-only"> — {t.registration.stepState[s.state]}</span>
          </span>
          {i < steps.length - 1 ? (
            <span aria-hidden className={`hidden h-0.5 min-w-4 flex-1 sm:block ${s.state === "done" ? "bg-brand-600" : "bg-ink-200"}`} />
          ) : null}
        </li>
      ))}
    </ol>
  );
}

function Mark({ required, optional }: { required?: string; optional?: string }) {
  if (required) return <span className="text-red-700" title={required}> *<span className="sr-only">{required}</span></span>;
  if (optional) return <span className="font-normal text-ink-500"> ({optional})</span>;
  return null;
}

function Group({ legend, required, error, id, children }: { legend: string; required?: string; error?: string; id?: string; children: ReactNode }) {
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

type Places = {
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
function useLocationLists(region: string, district: string): Places {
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
function LocationFields({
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

function Input({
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

function DocumentCard({
  slot,
  required,
  files,
  multiple = false,
  error,
  onPick,
  onRemove,
}: {
  slot: "registration" | "authority" | "other";
  required?: string;
  files: File[];
  multiple?: boolean;
  error?: string;
  onPick: (l: FileList | null) => void;
  onRemove: (index: number) => void;
}) {
  const { t } = useI18n();
  const r = t.registration;
  const d = r.documents[slot];
  const id = `reg-${slot === "registration" ? "registrationDoc" : slot === "authority" ? "authorityDoc" : "otherDocs"}`;
  const label = files.length === 0 ? r.upload : multiple ? r.uploadMore : r.replace;
  return (
    <div className={`flex min-w-0 flex-col rounded-2xl border p-4 ${error ? "border-red-400" : "border-ink-200"}`}>
      <div className="flex gap-3">
        <Icon name="file" className="h-7 w-7 shrink-0 text-ink-500" />
        <div className="min-w-0">
          <p className="font-semibold">
            {d.title}
            <Mark required={required} optional={required ? undefined : r.optional} />
          </p>
          <p className="text-xs text-ink-600">{d.text}</p>
        </div>
      </div>
      {files.length > 0 ? (
        <ul className="mt-3 space-y-1">
          {files.map((file, i) => (
            <li key={`${file.name}:${i}`} className="flex items-center gap-2 rounded-lg bg-ink-50 px-2 py-1 text-sm">
              <Icon name="check" className="h-4 w-4 shrink-0 text-brand-700" />
              <span className="min-w-0 flex-1 truncate" title={file.name}>{file.name}</span>
              <span className="shrink-0 text-xs text-ink-500">{size(file.size)}</span>
              <button type="button" onClick={() => onRemove(i)} className="shrink-0 rounded px-1 text-xs font-semibold text-red-700 hover:bg-red-50">
                {r.removeFile}
              </button>
            </li>
          ))}
        </ul>
      ) : null}
      <label
        className="mt-auto flex min-h-14 cursor-pointer items-center justify-center gap-3 rounded-xl border border-dashed border-brand-300 bg-brand-50 px-3 py-2 text-center hover:bg-brand-100 has-focus-visible:ring-2 has-focus-visible:ring-brand-300 [&:not(:first-child)]:mt-3"
      >
        <Icon name="upload" className="h-6 w-6 shrink-0 text-brand-700" />
        <span>
          <span className="block font-semibold text-brand-900">{label}</span>
          <span className="block text-xs text-ink-600">{r.fileRule}</span>
        </span>
        <input
          id={id}
          type="file"
          accept={ACCEPT}
          multiple={multiple}
          className="sr-only"
          aria-invalid={error ? true : undefined}
          onChange={(e) => {
            onPick(e.target.files);
            e.target.value = "";
          }}
        />
      </label>
      {error ? <p className="mt-1 text-sm text-red-700">{error}</p> : null}
    </div>
  );
}

function size(bytes: number): string {
  return bytes < 1024 * 1024 ? `${Math.max(1, Math.round(bytes / 1024))} КБ` : `${(bytes / 1024 / 1024).toFixed(1)} МБ`;
}

function Consent({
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

function Done({ status }: { status: VerificationStatus }) {
  const { t } = useI18n();
  const r = t.registration.done;
  return (
    <div className="space-y-5 py-2">
      <h1 id="reg-title" className="text-2xl font-bold sm:text-3xl">{r.title}</h1>
      <div className="flex flex-wrap items-center gap-3">
        <span className="text-sm text-ink-600">{r.status}:</span>
        <VerificationBadge status={status} />
      </div>
      <p className="text-sm text-ink-700">{t.verification.hint[status]}</p>
      <div className="rounded-2xl bg-ink-50 p-4">
        <h2 className="font-semibold">{r.next}</h2>
        <p className="mt-1 text-sm text-ink-700">{r.nextText}</p>
        <p className="mt-2 text-sm text-ink-700">{r.rights}</p>
      </div>
      <div className="flex flex-wrap gap-3">
        {/* Full page loads: the header and the cabinet must see the new session and company. */}
        <Button onClick={() => hardNavigate("/account/verification")}>{r.toVerification}</Button>
        <Button variant="secondary" onClick={() => hardNavigate("/account")}>{r.toAccount}</Button>
      </div>
    </div>
  );
}
