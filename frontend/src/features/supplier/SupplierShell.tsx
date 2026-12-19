"use client";

import { useState, type ReactNode } from "react";
import type { Me } from "@/types/api";
import { MeProvider } from "@/features/account/MeContext";
import { SIDEBAR_COOKIE } from "@/lib/cabinet";
import { SupplierSidebar } from "./SupplierSidebar";
import { SupplierHeader } from "./SupplierHeader";

/**
 * Layout of the supplier cabinet (owner and employees of a supplier company):
 * the sidebar and the header stay, only the page content changes. The
 * collapsed state comes from a cookie, so the first render already has it.
 */
export function SupplierShell({ me, collapsed: initial, children }: { me: Me; collapsed: boolean; children: ReactNode }) {
  const [collapsed, setCollapsed] = useState(initial);
  const [drawer, setDrawer] = useState(false);

  function toggle() {
    const next = !collapsed;
    setCollapsed(next);
    document.cookie = `${SIDEBAR_COOKIE}=${next ? "collapsed" : "open"}; path=/; max-age=31536000; samesite=lax`;
  }

  return (
    <MeProvider me={me}>
      <div className="min-h-dvh bg-ink-50 lg:flex">
        {/* The dark column runs the full page height; the menu itself stays in view (sticky). */}
        <div className="lg:shrink-0 lg:bg-brand-950">
          <SupplierSidebar collapsed={collapsed} drawer={drawer} onClose={() => setDrawer(false)} onToggle={toggle} />
        </div>
        <div className="flex min-w-0 flex-1 flex-col">
          <SupplierHeader collapsed={collapsed} onMenu={() => setDrawer(true)} onToggle={toggle} />
          <main className="min-w-0 flex-1 px-4 py-5 sm:px-6 lg:px-8 lg:py-6">{children}</main>
        </div>
      </div>
    </MeProvider>
  );
}
