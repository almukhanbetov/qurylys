"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useRef, useState } from "react";
import { ApiError, authApi, companyApi, registrationApi, verificationApi } from "@/lib/api";
import { format } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { hardNavigate } from "@/lib/redirect";
import { legalLink } from "@/lib/legal";
import { useApiQuery } from "@/hooks/useApiQuery";
import {
  MAX_DOCUMENTS,
  SERVER_FIELDS,
  companyDetails,
  fileProblem,
  requiredDocuments,
  requiredFields,
  validateForm,
  type FieldKey,
  type RegistrationForm,
} from "@/lib/registration";
import type { CompanyDetails, VerificationStatus } from "@/types/api";
import { Button } from "@/components/ui/Button";
import { Icon, type IconName } from "@/components/ui/Icon";
import { CodeForm } from "@/features/auth/CodeForm";
import { VerificationBadge } from "@/features/account/VerificationParts";
import { CompanyFields, Consent, Input, Mark, inputClass, useLocationLists } from "./fields";

type Me = { full_name: string; email: string | null } | null;
type Files = { registration: File | null; authority: File | null; other: File[] };
type Phase = "checking" | "code" | "company" | "upload" | "submit";
/** "c:<client key>" or "s:<API error code>": translated at render, so a language switch keeps them. */
type Problems = Partial<Record<FieldKey, string>>;

const ACCEPT = ".pdf,.jpg,.jpeg,.png,application/pdf,image/jpeg,image/png";

export function BusinessRegistration({ me, role }: { me: Me; role: RegistrationForm["role"] }) {
  const { t, locale } = useI18n();
  const r = t.registration;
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

  const details = (): CompanyDetails => companyDetails(f, places.rules);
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

                <CompanyFields f={f} set={set} err={err} places={places} okedList={okedList} regimes={regimes} optionsLoaded={optionsLoaded} />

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
