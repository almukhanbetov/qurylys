"use client";

// SA cards: a person's profile and links, the staff of a company, and logical
// deletion with a reason (migrations 00021 and 00022). Every change is
// journaled by the API.

import Link from "next/link";
import { useState } from "react";
import { adminApi } from "@/lib/api";
import { format } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { formatDate } from "@/lib/format";
import type { AdminCompanyCard, AdminDeletion, AdminUserDetail, CompanyRole } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";
import { Alert, Card, Field } from "@/components/ui/Field";
import { InviteList, useSaSubmit } from "./manage";
import { Select } from "./parts";

/** Name, email change and password reset by link; the SA never sees or sets a password. */
export function ProfileCard({ user: u, onChanged }: { user: AdminUserDetail; onChanged: () => void }) {
  const { t, locale } = useI18n();
  const m = t.manage;
  const { pending, error, run } = useSaSubmit();
  const [name, setName] = useState(u.full_name);
  const [email, setEmail] = useState("");
  const [note, setNote] = useState<{ tone: "success" | "info"; text: string } | null>(null);
  const deleted = u.status === "deleted";

  function act(action: () => Promise<string | null>) {
    setNote(null);
    void run(async () => {
      const text = await action();
      if (text) setNote({ tone: text === m.notSent ? "info" : "success", text });
    }).then((ok) => {
      if (ok) onChanged();
    });
  }

  return (
    <Card title={m.profile}>
      {error ? <div className="mb-3"><Alert>{error}</Alert></div> : null}
      {note ? <div className="mb-3"><Alert tone={note.tone}>{note.text}</Alert></div> : null}
      <fieldset disabled={pending || deleted} className="min-w-0 space-y-5">
        <form className="flex flex-wrap items-end gap-3"
          onSubmit={(e) => {
            e.preventDefault();
            act(async () => {
              await adminApi.updateUser(u.id, { full_name: name });
              return m.saved;
            });
          }}>
          <div className="min-w-0 flex-1 basis-72">
            <Field label={m.fullName} value={name} maxLength={120} required onChange={(e) => setName(e.target.value)} />
          </div>
          <Button type="submit" variant="secondary" disabled={name.trim() === "" || name.trim() === u.full_name}>{m.save}</Button>
        </form>
        <form className="space-y-2 border-t border-ink-100 pt-4"
          onSubmit={(e) => {
            e.preventDefault();
            const to = email.trim();
            act(async () => {
              const r = await adminApi.changeEmail(u.id, to);
              setEmail("");
              return r.sent ? format(m.emailSent, { email: to }) : m.notSent;
            });
          }}>
          <p className="font-semibold">{m.changeEmail}</p>
          <p className="text-sm text-ink-500">{m.changeEmailText}</p>
          <div className="flex flex-wrap items-end gap-3">
            <div className="min-w-0 flex-1 basis-72">
              <Field label={m.newEmail} type="email" value={email} maxLength={254} autoComplete="off" onChange={(e) => setEmail(e.target.value)} />
            </div>
            <Button type="submit" variant="secondary" disabled={email.trim() === ""}>{m.changeEmail}</Button>
          </div>
        </form>
        <div className="flex flex-wrap items-center justify-between gap-3 border-t border-ink-100 pt-4">
          <div className="min-w-0 flex-1 basis-72 text-sm">
            <p className="font-semibold">{m.resetPassword}</p>
            <p className="text-ink-500">{m.resetText}</p>
          </div>
          <Button variant="secondary" disabled={!u.email || u.status !== "active"}
            onClick={() => {
              if (!window.confirm(format(m.confirmReset, { name: u.full_name }))) return;
              act(async () => ((await adminApi.resetPassword(u.id)).sent ? m.resetSent : m.notSent));
            }}>
            {m.resetSend}
          </Button>
        </div>
        {u.phone && u.email ? (
          <div className="flex flex-wrap items-center justify-between gap-3 border-t border-ink-100 pt-4 text-sm">
            <p className="min-w-0 flex-1 basis-72 wrap-anywhere">{u.phone}</p>
            <Button variant="ghost"
              onClick={() => {
                if (!window.confirm(format(m.confirmRemovePhone, { name: u.full_name }))) return;
                act(async () => {
                  await adminApi.updateUser(u.id, { remove_phone: true });
                  return m.saved;
                });
              }}>
              {m.removePhone}
            </Button>
          </div>
        ) : null}
      </fieldset>
      {u.pending_links.length > 0 ? (
        <div className="mt-5 border-t border-ink-100 pt-4">
          <p className="font-semibold">{m.pendingLinks}</p>
          <ul className="mt-2 space-y-1 text-sm">
            {u.pending_links.map((l) => (
              <li key={l.id} className="wrap-anywhere">
                {format(m.linkPurpose[l.purpose], { email: l.email })}
                <span className="text-ink-500"> · {format(m.until, { date: formatDate(l.expires_at, locale) })}</span>
                {l.sent_at ? null : <span className="ml-2"><Badge tone="attention">{m.notSentYet}</Badge></span>}
              </li>
            ))}
          </ul>
        </div>
      ) : null}
    </Card>
  );
}

/** Logical deletion with a reason, and restore. */
export function DeletionCard({
  name,
  text,
  deletion,
  canDelete,
  onDelete,
  onRestore,
  onChanged,
}: {
  name: string;
  text: string;
  deletion: AdminDeletion | null;
  canDelete: boolean;
  onDelete: (reason: string) => Promise<unknown>;
  onRestore: () => Promise<unknown>;
  onChanged: () => void;
}) {
  const { t, locale } = useI18n();
  const m = t.manage;
  const { pending, error, run } = useSaSubmit();
  const [reason, setReason] = useState("");
  const done = (ok: boolean) => {
    if (ok) onChanged();
  };

  return (
    <Card title={m.deletion}>
      {error ? <div className="mb-3"><Alert>{error}</Alert></div> : null}
      {deletion ? (
        <div className="flex flex-wrap items-center justify-between gap-3">
          <p className="min-w-0 flex-1 basis-72 text-sm wrap-anywhere">
            <Badge tone="danger">{m.deleted}</Badge>{" "}
            {format(m.deletedInfo, { date: formatDate(deletion.deleted_at, locale), name: deletion.deleted_by?.name ?? t.admin.user.operator, reason: deletion.reason })}
          </p>
          <Button variant="secondary" disabled={pending}
            onClick={() => {
              if (!window.confirm(format(m.confirmRestore, { name }))) return;
              void run(onRestore).then(done);
            }}>
            {m.restore}
          </Button>
        </div>
      ) : (
        <form className="space-y-3"
          onSubmit={(e) => {
            e.preventDefault();
            if (!window.confirm(format(m.confirmDelete, { name }))) return;
            void run(() => onDelete(reason.trim())).then(done);
          }}>
          <p className="text-sm text-ink-500">{text}</p>
          {canDelete ? (
            <div className="flex flex-wrap items-end gap-3">
              <div className="min-w-0 flex-1 basis-72">
                <Field label={m.reason} hint={m.reasonHint} value={reason} maxLength={2000} required onChange={(e) => setReason(e.target.value)} />
              </div>
              <Button type="submit" variant="secondary" disabled={pending || reason.trim() === ""}>{m.delete}</Button>
            </div>
          ) : null}
        </form>
      )}
    </Card>
  );
}

/**
 * The staff of a company for the SA: roles, removal (the company keeps an
 * owner), pending invitations of accounts and activation links of new people.
 */
export function CompanyStaff({ c, onChanged }: { c: AdminCompanyCard; onChanged: () => void }) {
  const { t, locale } = useI18n();
  const a = t.admin;
  const m = t.manage;
  const { pending, error, run } = useSaSubmit();
  const usable = c.status === "active" && !c.is_demo;
  const editable = c.status !== "deleted" && !c.is_demo;
  const [round, setRound] = useState(0);
  const changed = (ok: boolean) => {
    if (!ok) return;
    onChanged();
    setRound((n) => n + 1);
  };

  return (
    <Card title={format(a.companies.members, { count: c.members.length })}>
      {error ? <div className="mb-3"><Alert>{error}</Alert></div> : null}
      {c.members.length === 0 ? (
        <p className="text-sm text-ink-500">{a.companies.noMembers}</p>
      ) : (
        <ul className="divide-y divide-ink-100">
          {c.members.map((p) => (
            <li key={p.user_id} className="flex flex-wrap items-center justify-between gap-3 py-3 text-sm">
              <span className="min-w-0 flex-1 basis-60 wrap-anywhere">
                <Link href={`/account/admin/users/${p.user_id}`} className="font-semibold text-brand-700 hover:underline">{p.full_name}</Link>
                <span className="block text-ink-500">{[p.email, p.phone].filter(Boolean).join(" · ")}</span>
                <span className="block text-ink-500">{format(a.user.joined, { date: formatDate(p.joined_at, locale) })}</span>
              </span>
              <span className="flex flex-wrap items-end gap-2">
                {p.user_status === "blocked" ? <Badge tone="danger">{t.sa.companies.blocked}</Badge> : null}
                {usable ? (
                  <>
                    <div className="w-40">
                      <Select label={m.changeRole} value={p.role} disabled={pending}
                        onChange={(v) => {
                          const role = v as CompanyRole;
                          if (!window.confirm(format(m.confirmRole, { name: p.full_name, role: m.roles[role] }))) return;
                          void run(() => adminApi.setMemberRole(c.id, p.user_id, role)).then(changed);
                        }}>
                        <option value="owner">{m.roles.owner}</option>
                        <option value="employee">{m.roles.employee}</option>
                      </Select>
                    </div>
                    <Button variant="ghost" className="h-11" disabled={pending}
                      onClick={() => {
                        if (!window.confirm(format(m.confirmRemove, { name: p.full_name }))) return;
                        void run(() => adminApi.removeMember(c.id, p.user_id)).then(changed);
                      }}>
                      {m.removeMember}
                    </Button>
                  </>
                ) : (
                  <Badge>{p.role === "owner" ? t.account.owner : t.account.employee}</Badge>
                )}
              </span>
            </li>
          ))}
        </ul>
      )}
      {usable ? <AddMember companyId={c.id} onAdded={() => changed(true)} /> : null}
      {editable ? (
        <>
          <div className="mt-5 border-t border-ink-100 pt-4">
            <p className="font-semibold">{m.pendingInvitations}</p>
            {c.invitations.length === 0 ? (
              <p className="mt-2 text-sm text-ink-500">{m.noPending}</p>
            ) : (
              <ul className="mt-2 divide-y divide-ink-100">
                {c.invitations.map((i) => (
                  <li key={i.id} className="flex flex-wrap items-center justify-between gap-3 py-2 text-sm">
                    <span className="min-w-0 flex-1 basis-60 wrap-anywhere">
                      {i.contact} · {m.roles[i.role]}
                      <span className="block text-ink-500">
                        {i.invited_by_sa ? m.fromSA : i.invited_by ? format(m.invitedBy, { name: i.invited_by }) : ""}
                        {" · "}
                        {format(m.until, { date: formatDate(i.expires_at, locale) })}
                      </span>
                    </span>
                    <Button variant="ghost" disabled={pending}
                      onClick={() => {
                        if (!window.confirm(format(m.confirmCancelInvite, { email: i.contact }))) return;
                        void run(() => adminApi.cancelInvitation(c.id, i.id)).then(changed);
                      }}>
                      {m.cancel}
                    </Button>
                  </li>
                ))}
              </ul>
            )}
          </div>
          <div className="mt-5 border-t border-ink-100 pt-4">
            <p className="mb-1 font-semibold">{m.pendingActivations}</p>
            <InviteList key={round} company={c.id} onChanged={onChanged} />
          </div>
        </>
      ) : null}
    </Card>
  );
}

function AddMember({ companyId, onAdded }: { companyId: number; onAdded: () => void }) {
  const { t } = useI18n();
  const m = t.manage;
  const { pending, error, run } = useSaSubmit();
  const [open, setOpen] = useState(false);
  const [person, setPerson] = useState({ full_name: "", email: "" });
  const [role, setRole] = useState<CompanyRole>("employee");
  const [note, setNote] = useState<{ tone: "success" | "info"; text: string } | null>(null);

  if (!open) {
    return (
      <div className="mt-4 space-y-3">
        {note ? <Alert tone={note.tone}>{note.text}</Alert> : null}
        <Button variant="secondary" onClick={() => { setOpen(true); setNote(null); }}>{m.addMember}</Button>
      </div>
    );
  }
  return (
    <form className="mt-4 space-y-3 rounded-2xl border border-ink-200 p-4"
      onSubmit={(e) => {
        e.preventDefault();
        void run(async () => {
          const made = await adminApi.addMember(companyId, { ...person, email: person.email.trim(), role });
          const d = m.done;
          const text = format(made.outcome === "activation" ? d.activation : d.invitation, { email: person.email.trim() });
          setNote(made.sent ? { tone: "success", text } : { tone: "info", text: `${text} ${d.notSent}` });
        }).then((ok) => {
          if (!ok) return;
          setOpen(false);
          setPerson({ full_name: "", email: "" });
          onAdded();
        });
      }}>
      <p className="font-semibold">{m.addMember}</p>
      <div className="grid gap-3 md:grid-cols-2">
        <Field label={m.fullName} hint={m.fullNameHint} value={person.full_name} maxLength={120} autoComplete="off"
          onChange={(e) => setPerson({ ...person, full_name: e.target.value })} />
        <Field label={m.email} hint={m.emailHint} type="email" value={person.email} maxLength={254} autoComplete="off" required
          onChange={(e) => setPerson({ ...person, email: e.target.value })} />
      </div>
      <div className="max-w-xs">
        <Select label={m.role} value={role} onChange={(v) => setRole(v as CompanyRole)}>
          <option value="employee">{m.roles.employee}</option>
          <option value="owner">{m.roles.owner}</option>
        </Select>
      </div>
      {error ? <Alert>{error}</Alert> : null}
      <div className="flex flex-wrap gap-2">
        <Button type="submit" disabled={pending || person.email.trim() === ""}>{pending ? t.common.loading : m.submitUser}</Button>
        <Button variant="ghost" onClick={() => setOpen(false)}>{m.cancel}</Button>
      </div>
    </form>
  );
}
