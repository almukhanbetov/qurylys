"use client";

import { accountApi } from "@/lib/api";
import { hardNavigate } from "@/lib/redirect";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { formatDate } from "@/lib/format";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useState } from "react";
import { useSubmit } from "@/hooks/useSubmit";
import { Button } from "@/components/ui/Button";
import { Alert, Card } from "@/components/ui/Field";
import { EmptyState } from "@/components/ui/StateMessage";
import { QueryState } from "./QueryState";
import { Consent } from "@/features/registration/fields";
import { legalLink } from "@/lib/legal";
import type { MyInvitation, RegistrationConsents } from "@/types/api";

export function InvitationsView() {
  const { t, locale } = useI18n();
  const result = useApiQuery("my-invitations", (signal) => accountApi.invitations(signal));
  const { pending, error, run } = useSubmit();
  const answer = (id: number, accept: boolean, consents?: RegistrationConsents) =>
    void run(async () => {
      await accountApi.answerInvitation(id, accept, consents);
      hardNavigate("/account");
    });

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-bold">{t.account.invitations}</h1>
      {error ? <Alert>{error}</Alert> : null}
      <QueryState result={result}>
        {(list) =>
          list.length === 0 ? (
            <EmptyState title={t.account.invitationsEmpty} />
          ) : (
            <div className="space-y-3">
              {list.map((i) => (
                <Card key={i.id} title={i.company_name}>
                  <p className="text-sm text-ink-600 wrap-anywhere">
                    {i.bin ? `${t.account.bin}: ${i.bin} · ` : ""}
                    {i.invited_by ? `${format(t.account.invitedBy, { name: i.invited_by })} · ` : ""}
                    {format(t.account.until, { date: formatDate(i.expires_at, locale) })}
                  </p>
                  {i.role === "owner" ? <p className="mt-1 text-sm font-semibold">{format(t.manage.invitation.role, { role: t.manage.roles.owner })}</p> : null}
                  <Answer invitation={i} pending={pending} onAnswer={answer} />
                </Card>
              ))}
            </div>
          )
        }
      </QueryState>
    </div>
  );
}

/**
 * An owner invitation from the SA needs the person's own consents (decision
 * Q9): the same checkboxes as on the registration page.
 */
function Answer({
  invitation: i,
  pending,
  onAnswer,
}: {
  invitation: MyInvitation;
  pending: boolean;
  onAnswer: (id: number, accept: boolean, consents?: RegistrationConsents) => void;
}) {
  const { t, locale } = useI18n();
  const r = t.registration;
  const [consents, setConsents] = useState({ personal_data: false, terms: false });
  const ready = !i.needs_consents || (consents.personal_data && consents.terms);
  return (
    <>
      {i.needs_consents ? (
        <div className="mt-4 space-y-3">
          <p className="text-sm text-ink-700">{t.manage.invitation.ownerConsents}</p>
          <Consent id={`consentData-${i.id}`} checked={consents.personal_data} onChange={(x) => setConsents((c) => ({ ...c, personal_data: x }))}
            label={r.consentData} link={r.privacyLink} target={legalLink("privacy", locale)} soon={r.soon} />
          <Consent id={`consentTerms-${i.id}`} checked={consents.terms} onChange={(x) => setConsents((c) => ({ ...c, terms: x }))}
            label={r.consentTerms} link={r.termsLink} target={legalLink("terms", locale)} soon={r.soon} />
        </div>
      ) : null}
      <div className="mt-4 flex gap-2">
        <Button disabled={pending || !ready} onClick={() => onAnswer(i.id, true, i.needs_consents ? consents : undefined)}>{t.account.accept}</Button>
        <Button variant="secondary" disabled={pending} onClick={() => onAnswer(i.id, false)}>{t.account.decline}</Button>
      </div>
    </>
  );
}
