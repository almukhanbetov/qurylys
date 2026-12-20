import type { ReactNode } from "react";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { getMe } from "@/lib/session";
import { SIDEBAR_COOKIE } from "@/lib/cabinet";
import { CabinetFrame } from "@/features/account/CabinetFrame";
import { AdminNav } from "@/features/admin/AdminNav";
import { SAShell } from "@/features/super-admin/SAShell";

/**
 * Administration. In an SA session (signed in with the SA code and the second
 * factor, so the API lists "sa") it is the SA cabinet with its own frame.
 * Otherwise catalogue staff see their sections inside their usual cabinet.
 */
export default async function AdminLayout({ children }: { children: ReactNode }) {
  const me = await getMe();
  if (!me) redirect("/login?next=/account/admin");
  if (me.platform_roles.includes("sa")) {
    const collapsed = (await cookies()).get(SIDEBAR_COOKIE)?.value === "collapsed";
    return (
      <SAShell me={me} collapsed={collapsed}>
        {children}
      </SAShell>
    );
  }
  return (
    <CabinetFrame me={me}>
      <div className="space-y-4">
        <AdminNav />
        {children}
      </div>
    </CabinetFrame>
  );
}
