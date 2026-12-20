"use client";

import Link from "next/link";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import type { Dictionary } from "@/lib/i18n/types";
import { Badge } from "@/components/ui/Badge";
import { ButtonLink } from "@/components/ui/Button";
import { Alert, Card } from "@/components/ui/Field";
import { useActiveCompany, useMe } from "./MeContext";
import { VerificationBadge } from "./VerificationParts";

function roleName(t: Dictionary, code: string): string {
  if (code === "MP") return t.account.buyer;
  if (code === "SL") return t.account.supplier;
  if (code === "MRX") return t.account.mrx;
  if (code === "SA") return t.account.saRole;
  return code;
}

export function Overview() {
  const { t } = useI18n();
  const me = useMe();
  const company = useActiveCompany();

  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-bold wrap-anywhere">{format(t.account.hello, { name: me.full_name })}</h1>
      <p className="text-sm text-ink-600">{t.account.stageText}</p>
      {me.platform_roles.length + me.platform_permissions.length > 0 ? (
        <p className="flex flex-wrap gap-2">
          {me.platform_roles.map((r) => (
            <Badge key={r}>{r === "mrx" ? t.account.mrx : t.account.saRole}</Badge>
          ))}
          {me.platform_permissions.includes("catalog.moderate") ? <Badge>{t.catalogRequests.moderator}</Badge> : null}
        </p>
      ) : null}
      {me.role_codes.length > 0 ? (
        <Card title={t.account.roleCodes}>
          <ul className="flex flex-wrap gap-2">
            {me.role_codes.map((code) => (
              <li key={code} className="rounded-xl border border-ink-200 px-3 py-1.5 text-sm">
                <span className="font-mono font-bold text-brand-700">{code}</span>{" "}
                <span className="text-ink-600">— {roleName(t, code)}</span>
              </li>
            ))}
          </ul>
          <p className="mt-2 text-sm text-ink-600">{t.account.roleCodesText}</p>
        </Card>
      ) : null}
      {me.pending_invitations > 0 ? (
        <Alert tone="success">
          <Link href="/account/invitations" className="font-semibold underline">
            {format(t.account.pendingInvitations, { count: me.pending_invitations })}
          </Link>
        </Alert>
      ) : null}
      {company ? (
        <Card title={company.name}>
          <p className="flex flex-wrap gap-2">
            {company.is_buyer ? <Badge>{t.account.buyer}</Badge> : null}
            {company.is_supplier ? <Badge>{t.account.supplier}</Badge> : null}
            {company.status === "suspended" ? <Badge tone="danger">{t.account.suspended}</Badge> : null}
            <VerificationBadge status={company.verification} />
          </p>
          <p className="mt-3 text-sm text-ink-600">
            {t.account.yourRole}: {t.account[company.role]}
          </p>
          <p className="mt-1 text-sm text-ink-600">{t.verification.hint[company.verification]}</p>
          <Link href="/account/verification" className="mt-3 inline-block text-sm font-semibold text-brand-700 hover:underline">
            {t.verification.title}
          </Link>
        </Card>
      ) : (
        <Card title={me.companies.length ? t.account.chooseCompany : t.account.noCompany}>
          {me.companies.length ? null : <p className="text-sm text-ink-600">{t.account.noCompanyText}</p>}
        </Card>
      )}
      <ButtonLink href="/account/company/new" variant={me.companies.length ? "secondary" : "primary"}>
        {t.account.createCompany}
      </ButtonLink>
    </div>
  );
}
