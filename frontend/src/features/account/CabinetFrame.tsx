import type { ReactNode } from "react";
import { cookies } from "next/headers";
import type { Me } from "@/types/api";
import { SIDEBAR_COOKIE } from "@/lib/cabinet";
import { MarketplaceFrame } from "@/components/layout/MarketplaceFrame";
import { AccountShell } from "@/features/account/AccountShell";
import { SupplierShell } from "@/features/supplier/SupplierShell";

/**
 * The cabinet frame by the active company: a supplier company (owner or
 * employee) works in the supplier layout; buyers, MRX and catalogue staff keep
 * the marketplace layout. The SA cabinet has its own frame (SAShell).
 */
export async function CabinetFrame({ me, children }: { me: Me; children: ReactNode }) {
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
