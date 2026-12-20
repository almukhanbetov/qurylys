"use client";

import { useState, type ReactNode } from "react";
import type { Me } from "@/types/api";
import { MeProvider } from "@/features/account/MeContext";
import { SIDEBAR_COOKIE } from "@/lib/cabinet";
import { SASidebar } from "./SASidebar";
import { SAHeader } from "./SAHeader";
import { SAContent } from "./SAContent";

/**
 * The super administrator cabinet: used only in an SA session (signed in with
 * the SA code and the second factor). The sidebar and header stay, only the
 * content changes; the collapsed state comes from the same cookie as the
 * supplier cabinet, so the first render already has it.
 */
export function SAShell({ me, collapsed: initial, children }: { me: Me; collapsed: boolean; children: ReactNode }) {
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
          <SASidebar collapsed={collapsed} drawer={drawer} onClose={() => setDrawer(false)} />
        </div>
        <div className="flex min-w-0 flex-1 flex-col">
          <SAHeader collapsed={collapsed} onMenu={() => setDrawer(true)} onToggle={toggle} />
          <SAContent>{children}</SAContent>
        </div>
      </div>
    </MeProvider>
  );
}
