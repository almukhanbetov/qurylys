"use client";

// The SA creates people and companies (docs/plans/sa-user-company-management.md,
// stage 2). A new person gets an activation link by email and sets the password
// and consents alone; an existing account gets an invitation and accepts it.
// The company form is the registration's (features/registration/fields.tsx).

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { ApiError, adminApi, registrationApi } from "@/lib/api";
import { format } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { formatDate } from "@/lib/format";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useSubmit } from "@/hooks/useSubmit";
import {
  SERVER_FIELDS,
  companyDetails,
  emptyForm,
  formFromCompany,
  isEmail,
  validateCompany,
  type FieldKey,
  type RegistrationForm,
} from "@/lib/registration";
import type { AdminCompanyItem, AdminCreated, AdminInvite, AdminPerson, AdminScenario, CompanyRole } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Button, ButtonLink } from "@/components/ui/Button";
import { Alert, Card } from "@/components/ui/Field";
import { EmptyState } from "@/components/ui/StateMessage";
import { QueryState } from "@/features/account/QueryState";
import { useMe } from "@/features/account/MeContext";
import { CompanyFields, Input, inputClass, useLocationLists } from "@/features/registration/fields";

type Dict = ReturnType<typeof useI18n>["t"];

/**
 * An SA who is also MRX may not review a company they create or edit as SA
 * (verification conflictSQL, docs/verification.md): said before the action.
 */
function MrxConflictNotice() {
  const { t } = useI18n();
  const me = useMe();
  if (!me.platform_roles.includes("mrx")) return null;
  return (
    <p role="note" className="max-w-4xl rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-900 ring-1 ring-amber-200">
      {t.manage.mrxConflict}
    </p>
  );
}

/** API error text, with the SA's own wording first. */
function message(t: Dict, code: string): string {
  const own: Record<string, string> = t.manage.errors;
  const all: Record<string, string> = t.errors;
  return own[code] ?? all[code] ?? t.common.errorText;
}

/** useSubmit with the SA's wording of the errors. */
export function useSaSubmit() {
  const { t } = useI18n();
  return useSubmit(t.manage.errors);
}

/** The company part of the registration form, with its checks and error texts. */
function useCompanyForm(initial: RegistrationForm) {
  const { t } = useI18n();
  const fe = t.registration.fieldErrors;
  const options = useApiQuery("registration-options", (signal) => registrationApi.options(signal));
  const [f, setF] = useState(initial);
  const [problems, setProblems] = useState<Partial<Record<FieldKey, string>>>({});
  const places = useLocationLists(f.region, f.district);

  const set = (patch: Partial<RegistrationForm>) => {
    setF((x) => ({ ...x, ...patch }));
    setProblems((p) => {
      const next = { ...p };
      for (const k of Object.keys(patch)) delete next[k as FieldKey];
      return next;
    });
  };
  const err = (k: FieldKey): string | undefined => {
    const code = problems[k];
    if (!code) return undefined;
    if (code.startsWith("s:")) return message(t, code.slice(2));
    switch (code.slice(2)) {
      case "required":
        return fe.required;
      case "checksum":
        return fe.checksum;
      case "invalid":
        return k === "phone" ? fe.phone : k === "email" ? fe.email : k === "bin" ? fe.binDigits : fe.invalid;
    }
    return fe.invalid;
  };
  const focus = (k: FieldKey) => setTimeout(() => document.getElementById(`reg-${k}`)?.focus(), 0);

  return {
    f,
    set,
    fields: (
      <CompanyFields f={f} set={set} err={err} places={places} okedList={options.data?.oked ?? []}
        regimes={options.data?.tax_regimes ?? []} optionsLoaded={options.data !== undefined} />
    ),
    /** Client checks; false and the first bad field focused when something is wrong. */
    check(): boolean {
      const found = validateCompany(f, places.rules);
      const keys = Object.keys(found) as FieldKey[];
      setProblems(Object.fromEntries(keys.map((k) => [k, "c:" + found[k]])));
      if (keys[0]) focus(keys[0]);
      return keys.length === 0;
    },
    details: () => companyDetails(f, places.rules),
    /** Puts an API error next to its field; false when it names no company field. */
    serverError(code: string): boolean {
      const field: FieldKey | undefined = code === "bin_taken" ? "bin" : code.startsWith("invalid_") ? SERVER_FIELDS[code.slice(8)] : undefined;
      if (!field) return false;
      setProblems((p) => ({ ...p, [field]: "s:" + code }));
      focus(field);
      return true;
    },
  };
}

const PERSON_CODES = ["invalid_email", "invalid_full_name", "contact_taken", "already_invited", "already_member", "user_deleted"];

/** Name and email of the person the SA adds. */
function usePerson() {
  const { t } = useI18n();
  const m = t.manage;
  const [p, setP] = useState<AdminPerson>({ full_name: "", email: "" });
  const [problem, setProblem] = useState<{ field: "full_name" | "email"; text: string } | null>(null);
  return {
    person: p,
    check(): boolean {
      if (!isEmail(p.email)) {
        setProblem({ field: "email", text: t.errors.invalid_email });
        return false;
      }
      setProblem(null);
      return true;
    },
    serverError(code: string): boolean {
      if (!PERSON_CODES.includes(code)) return false;
      setProblem({ field: code === "invalid_full_name" ? "full_name" : "email", text: message(t, code) });
      return true;
    },
    fields: (
      <div className="grid gap-x-6 gap-y-4 md:grid-cols-2">
        <Input id="person-name" label={m.fullName} hint={m.fullNameHint} error={problem?.field === "full_name" ? problem.text : undefined}>
          {(props) => (
            <input {...props} className={inputClass(problem?.field === "full_name")} value={p.full_name} maxLength={120} autoComplete="off"
              onChange={(e) => setP({ ...p, full_name: e.target.value })} />
          )}
        </Input>
        <Input id="person-email" label={m.email} required={m.required} hint={m.emailHint} error={problem?.field === "email" ? problem.text : undefined}>
          {(props) => (
            <input {...props} className={inputClass(problem?.field === "email")} value={p.email} type="email" maxLength={254} autoComplete="off"
              onChange={(e) => setP({ ...p, email: e.target.value.trim() })} />
          )}
        </Input>
      </div>
    ),
  };
}

function RolePicker({ value, onChange }: { value: CompanyRole; onChange: (r: CompanyRole) => void }) {
  const { t } = useI18n();
  const m = t.manage;
  return (
    <fieldset className="min-w-0">
      <legend className="text-sm font-semibold text-ink-900">{m.role}</legend>
      <div className="mt-2 flex flex-wrap gap-x-8 gap-y-2">
        {(["employee", "owner"] as const).map((r) => (
          <label key={r} className="flex min-h-11 cursor-pointer items-center gap-2 text-sm">
            <input type="radio" name="member-role" className="h-5 w-5 accent-brand-700" checked={value === r} onChange={() => onChange(r)} />
            {m.roles[r]}
          </label>
        ))}
      </div>
    </fieldset>
  );
}

/** What the creation made: an activation link or an invitation, and whether the email went out. */
function CreatedNotice({ made, email, onAgain }: { made: AdminCreated; email: string; onAgain: () => void }) {
  const { t } = useI18n();
  const d = t.manage.done;
  return (
    <div className="space-y-4" role="status">
      {made.company_id ? <Alert tone="success">{d.company}</Alert> : null}
      <Alert tone="success">{format(made.outcome === "activation" ? d.activation : d.invitation, { email })}</Alert>
      {made.sent ? null : <Alert tone="info">{d.notSent}</Alert>}
      <div className="flex flex-wrap gap-3">
        {made.company_id ? <ButtonLink href={`/account/admin/companies/${made.company_id}`}>{d.openCompany}</ButtonLink> : null}
        {made.user_id ? <ButtonLink href={`/account/admin/users/${made.user_id}`} variant="secondary">{t.admin.open}</ButtonLink> : null}
        {made.outcome === "activation" ? <ButtonLink href="/account/admin/users/invites" variant="secondary">{d.openInvites}</ButtonLink> : null}
        <Button variant="ghost" onClick={onAgain}>{d.another}</Button>
      </div>
    </div>
  );
}

/** Find a company to add the person to: the real, working companies only. */
function CompanyPicker({ value, onChange }: { value: AdminCompanyItem | null; onChange: (c: AdminCompanyItem | null) => void }) {
  const { t } = useI18n();
  const m = t.manage;
  const [q, setQ] = useState("");
  const query = q.trim();
  const found = useApiQuery(`sa-company-pick:${query}`, (signal) =>
    query.length < 2
      ? Promise.resolve({ items: [] as AdminCompanyItem[], page: 1, total: 0, total_pages: 0 })
      : adminApi.companies({ q: query, type: "", status: "active", verification: "", demo: "real", page: 1 }, signal));
  if (value) {
    return (
      <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-brand-300 bg-brand-50 p-3 text-sm">
        <span className="min-w-0 font-semibold wrap-anywhere">
          {value.name}
          {value.bin ? <span className="ml-2 font-normal text-ink-600">{`${t.account.bin}: ${value.bin}`}</span> : null}
        </span>
        <Button variant="ghost" onClick={() => onChange(null)}>{t.auth.back}</Button>
      </div>
    );
  }
  const items = found.data?.items ?? [];
  return (
    <div className="space-y-2">
      <Input id="company-search" label={m.companySearch} required={m.required}>
        {(props) => (
          <input {...props} className={inputClass(false)} value={q} maxLength={100} autoComplete="off" onChange={(e) => setQ(e.target.value)} />
        )}
      </Input>
      {query.length >= 2 && found.status === "success" && items.length === 0 ? <p className="text-sm text-ink-500">{m.companyNone}</p> : null}
      {items.length > 0 ? (
        <ul className="divide-y divide-ink-100 rounded-xl border border-ink-200">
          {items.slice(0, 8).map((c) => (
            <li key={c.id}>
              <button type="button" className="flex min-h-11 w-full flex-wrap items-center justify-between gap-2 px-3 py-2 text-left text-sm hover:bg-brand-50"
                onClick={() => onChange(c)}>
                <span className="font-semibold wrap-anywhere">{c.name}</span>
                <span className="text-ink-500">{c.bin ?? ""}</span>
              </button>
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
}

const SCENARIOS: AdminScenario[] = ["standalone", "existing_company", "new_company"];

/** /account/admin/users/new: a person alone, into a company, or with a new company. */
export function NewUserView() {
  const [round, setRound] = useState(0);
  return <NewUserForm key={round} onAgain={() => setRound((n) => n + 1)} />;
}

function NewUserForm({ onAgain }: { onAgain: () => void }) {
  const { t } = useI18n();
  const m = t.manage;
  const [scenario, setScenario] = useState<AdminScenario>("standalone");
  const [company, setCompany] = useState<AdminCompanyItem | null>(null);
  const [role, setRole] = useState<CompanyRole>("employee");
  const [companyProblem, setCompanyProblem] = useState(false);
  const person = usePerson();
  const form = useCompanyForm(emptyForm("buyer"));
  const [pending, setPending] = useState(false);
  const [general, setGeneral] = useState<string | null>(null);
  const [made, setMade] = useState<AdminCreated | null>(null);

  async function submit() {
    if (pending) return;
    setGeneral(null);
    const okPerson = person.check();
    const okCompany = scenario === "new_company" ? form.check() : scenario === "existing_company" ? company !== null : true;
    setCompanyProblem(scenario === "existing_company" && company === null);
    if (!okPerson || !okCompany) return;
    setPending(true);
    try {
      setMade(await adminApi.createUser({
        scenario, ...person.person,
        ...(scenario === "existing_company" && company ? { company_id: company.id, role } : {}),
        ...(scenario === "new_company" ? { company: form.details() } : {}),
      }));
      window.scrollTo({ top: 0 });
    } catch (err) {
      const code = err instanceof ApiError ? err.code : "";
      if (!person.serverError(code) && !(scenario === "new_company" && form.serverError(code))) setGeneral(message(t, code));
    } finally {
      setPending(false);
    }
  }

  return (
    <div className="space-y-4">
      <Link href="/account/admin/users" className="text-sm font-semibold text-brand-700 hover:underline">{t.admin.back}</Link>
      <h1 className="text-2xl font-bold">{m.newUser}</h1>
      <p className="max-w-4xl text-sm text-ink-600">{m.newUserIntro}</p>
      {scenario === "new_company" && !made ? <MrxConflictNotice /> : null}
      {made ? (
        <Card>
          <CreatedNotice made={made} email={person.person.email} onAgain={onAgain} />
        </Card>
      ) : (
        <form noValidate onSubmit={(e) => { e.preventDefault(); void submit(); }}>
          <fieldset disabled={pending} className="min-w-0 space-y-4">
            <Card title={m.scenario}>
              <div className="grid gap-3 md:grid-cols-3">
                {SCENARIOS.map((s) => (
                  <label key={s}
                    className="flex min-h-20 cursor-pointer items-start gap-3 rounded-2xl border border-ink-200 p-4 transition-colors hover:border-brand-300 has-checked:border-brand-600 has-checked:bg-brand-50 has-focus-visible:ring-2 has-focus-visible:ring-brand-300">
                    <input type="radio" name="scenario" className="mt-1 h-5 w-5 shrink-0 accent-brand-700" checked={scenario === s} onChange={() => setScenario(s)} />
                    <span className="min-w-0">
                      <span className="block font-semibold">{m.scenarios[s].title}</span>
                      <span className="block text-sm text-ink-600">{m.scenarios[s].text}</span>
                    </span>
                  </label>
                ))}
              </div>
            </Card>
            <Card title={scenario === "new_company" ? m.ownerTitle : m.person}>
              {scenario === "new_company" ? <p className="mb-4 text-sm text-ink-600">{m.ownerText}</p> : null}
              {person.fields}
            </Card>
            {scenario === "existing_company" ? (
              <Card title={m.company}>
                <div className="space-y-4">
                  <CompanyPicker value={company} onChange={(c) => { setCompany(c); setCompanyProblem(false); }} />
                  {companyProblem ? <p className="text-sm text-red-700" role="alert">{m.companyPick}</p> : null}
                  <RolePicker value={role} onChange={setRole} />
                </div>
              </Card>
            ) : null}
            {scenario === "new_company" ? (
              <Card title={m.company}>
                <div className="space-y-6">{form.fields}</div>
              </Card>
            ) : null}
            {general ? <Alert>{general}</Alert> : null}
            <Button type="submit" disabled={pending} className="h-12 w-full sm:w-auto">
              {pending ? t.common.loading : scenario === "new_company" ? m.submitCompany : m.submitUser}
            </Button>
          </fieldset>
        </form>
      )}
    </div>
  );
}

/** /account/admin/companies/new: a company with its owner (decision Q11). */
export function NewCompanyView() {
  const [round, setRound] = useState(0);
  return <NewCompanyForm key={round} onAgain={() => setRound((n) => n + 1)} />;
}

function NewCompanyForm({ onAgain }: { onAgain: () => void }) {
  const { t } = useI18n();
  const m = t.manage;
  const form = useCompanyForm(emptyForm("buyer"));
  const owner = usePerson();
  const [pending, setPending] = useState(false);
  const [general, setGeneral] = useState<string | null>(null);
  const [made, setMade] = useState<AdminCreated | null>(null);

  async function submit() {
    if (pending) return;
    setGeneral(null);
    const okCompany = form.check();
    const okOwner = owner.check();
    if (!okCompany || !okOwner) return;
    setPending(true);
    try {
      setMade(await adminApi.createCompany(form.details(), owner.person));
      window.scrollTo({ top: 0 });
    } catch (err) {
      const code = err instanceof ApiError ? err.code : "";
      if (!owner.serverError(code) && !form.serverError(code)) setGeneral(message(t, code));
    } finally {
      setPending(false);
    }
  }

  return (
    <div className="space-y-4">
      <Link href="/account/admin/companies" className="text-sm font-semibold text-brand-700 hover:underline">{t.admin.back}</Link>
      <h1 className="text-2xl font-bold">{m.newCompany}</h1>
      <p className="max-w-4xl text-sm text-ink-600">{m.newCompanyIntro}</p>
      {made ? null : <MrxConflictNotice />}
      {made ? (
        <Card>
          <CreatedNotice made={made} email={owner.person.email} onAgain={onAgain} />
        </Card>
      ) : (
        <form noValidate onSubmit={(e) => { e.preventDefault(); void submit(); }}>
          <fieldset disabled={pending} className="min-w-0 space-y-4">
            <Card title={m.company}>
              <div className="space-y-6">{form.fields}</div>
            </Card>
            <Card title={m.ownerTitle}>
              <p className="mb-4 text-sm text-ink-600">{m.ownerText}</p>
              {owner.fields}
            </Card>
            {general ? <Alert>{general}</Alert> : null}
            <Button type="submit" disabled={pending} className="h-12 w-full sm:w-auto">{pending ? t.common.loading : m.submitCompany}</Button>
          </fieldset>
        </form>
      )}
    </div>
  );
}

/** /account/admin/companies/[id]/edit: the owner's form, with the same rules (key details frozen during a review). */
export function EditCompanyView({ id }: { id: number }) {
  const { t } = useI18n();
  const result = useApiQuery(`sa-company-details:${id}`, (signal) => adminApi.companyDetails(id, signal));
  return (
    <div className="space-y-4">
      <Link href={`/account/admin/companies/${id}`} className="text-sm font-semibold text-brand-700 hover:underline">{t.admin.back}</Link>
      <QueryState result={result}>{(c) => <EditCompanyForm id={id} name={c.name} initial={formFromCompany(c)} />}</QueryState>
    </div>
  );
}

function EditCompanyForm({ id, name, initial }: { id: number; name: string; initial: RegistrationForm }) {
  const { t } = useI18n();
  const m = t.manage;
  const router = useRouter();
  const form = useCompanyForm(initial);
  const [pending, setPending] = useState(false);
  const [general, setGeneral] = useState<string | null>(null);

  async function submit() {
    if (pending || !form.check()) return;
    setGeneral(null);
    setPending(true);
    try {
      await adminApi.updateCompany(id, form.details());
      router.push(`/account/admin/companies/${id}`);
    } catch (err) {
      const code = err instanceof ApiError ? err.code : "";
      if (!form.serverError(code)) setGeneral(message(t, code));
      setPending(false);
    }
  }

  return (
    <>
      <h1 className="text-2xl font-bold wrap-anywhere">{m.editCompany}: {name}</h1>
      <p className="max-w-4xl text-sm text-ink-600">{m.editIntro}</p>
      <MrxConflictNotice />
      <form noValidate onSubmit={(e) => { e.preventDefault(); void submit(); }}>
        <fieldset disabled={pending} className="min-w-0 space-y-4">
          <Card>
            <div className="space-y-6">{form.fields}</div>
          </Card>
          {general ? <Alert>{general}</Alert> : null}
          <Button type="submit" disabled={pending} className="h-12 w-full sm:w-auto">{pending ? t.common.loading : m.save}</Button>
        </fieldset>
      </form>
    </>
  );
}

/** Open activation links: all (company 0) or of one company. */
export function InviteList({ company, onChanged }: { company: number; onChanged?: () => void }) {
  const { t, locale } = useI18n();
  const m = t.manage;
  const result = useApiQuery(`sa-invites:${company}`, (signal) => adminApi.invites(company, signal));
  const { pending, error, run } = useSaSubmit();
  const [note, setNote] = useState<string | null>(null);

  function act(i: AdminInvite, resend: boolean) {
    if (!resend && !window.confirm(format(m.confirmCancelInvite, { email: i.email }))) return;
    setNote(null);
    void run(async () => {
      if (resend) {
        const r = await adminApi.resendInvite(i.id);
        setNote(r.sent ? m.resent : m.notSent);
      } else {
        await adminApi.cancelInvite(i.id);
      }
    }).then((ok) => {
      if (!ok) return;
      result.retry();
      onChanged?.();
    });
  }

  return (
    <div className="space-y-3">
      {error ? <Alert>{error}</Alert> : null}
      {note ? <Alert tone={note === m.resent ? "success" : "info"}>{note}</Alert> : null}
      <QueryState result={result}>
        {(list) =>
          list.length === 0 ? (
            company ? <p className="text-sm text-ink-500">{m.noPending}</p> : <EmptyState title={m.invitesEmpty} />
          ) : (
            <ul className="divide-y divide-ink-100">
              {list.map((i) => (
                <li key={i.id} className="flex flex-wrap items-center justify-between gap-3 py-3 text-sm">
                  <div className="min-w-0 flex-1 basis-72 space-y-1">
                    <p className="font-semibold wrap-anywhere">{i.full_name} · {i.email}</p>
                    <p className="text-ink-500 wrap-anywhere">
                      {i.company ? (
                        <>
                          {company ? null : (
                            <Link href={`/account/admin/companies/${i.company.id}`} className="font-medium text-brand-700 hover:underline">{i.company.name}</Link>
                          )}
                          {i.company_role ? `${company ? "" : " · "}${m.roles[i.company_role]}` : ""}
                        </>
                      ) : m.noCompany}
                      {i.created_by ? ` · ${format(m.invitedBy, { name: i.created_by.name })}` : ""}
                    </p>
                    <p className="text-ink-500">
                      {i.sent_at ? format(m.sentAt, { date: formatDate(i.sent_at, locale), count: i.send_count }) : m.notSentYet}
                      {" · "}
                      {i.expired ? <Badge tone="danger">{m.expired}</Badge> : format(m.until, { date: formatDate(i.expires_at, locale) })}
                    </p>
                  </div>
                  <span className="flex flex-wrap gap-2">
                    <Button variant="secondary" disabled={pending} onClick={() => act(i, true)}>{m.resend}</Button>
                    <Button variant="ghost" disabled={pending} onClick={() => act(i, false)}>{m.cancel}</Button>
                  </span>
                </li>
              ))}
            </ul>
          )
        }
      </QueryState>
    </div>
  );
}

/** /account/admin/users/invites */
export function InvitesView() {
  const { t } = useI18n();
  const m = t.manage;
  return (
    <div className="space-y-4">
      <Link href="/account/admin/users" className="text-sm font-semibold text-brand-700 hover:underline">{t.admin.back}</Link>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-2xl font-bold">{m.invites}</h1>
        <ButtonLink href="/account/admin/users/new">{m.newUser}</ButtonLink>
      </div>
      <p className="max-w-4xl text-sm text-ink-600">{m.invitesIntro}</p>
      <Card>
        <InviteList company={0} />
      </Card>
    </div>
  );
}
