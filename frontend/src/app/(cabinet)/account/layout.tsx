import type { Metadata } from "next";
import type { ReactNode } from "react";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { getI18n } from "@/lib/i18n/server";
import { getMe } from "@/lib/session";
import { SIDEBAR_COOKIE } from "@/lib/cabinet";
import { MarketplaceFrame } from "@/components/layout/MarketplaceFrame";
import { AccountShell } from "@/features/account/AccountShell";
import { SupplierShell } from "@/features/supplier/SupplierShell";

export const dynamic = "force-dynamic";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: t.account.title, robots: { index: false } };
}

/**
 * Hides the cabinet from anonymous visitors; every permission is enforced by the API.
 * A supplier company (owner or employee) works in the supplier cabinet layout;
 * buyers, MRX and administration keep the marketplace layout.
 */
export default async function AccountLayout({ children }: { children: ReactNode }) {
  const me = await getMe();
  if (!me) redirect("/login?next=/account");
  const active = me.companies.find((c) => c.id === me.active_company_id);
  if (active?.is_supplier) {
    const collapsed = (await cookies()).get(SIDEBAR_COOKIE)?.value === "collapsed";
    return (
      <SupplierShell me={me} collapsed={collapsed}>
        {children}
      </SupplierShell>
    );
  }
  return (
    <MarketplaceFrame>
      <AccountShell me={me}>{children}</AccountShell>
    </MarketplaceFrame>
  );
}
