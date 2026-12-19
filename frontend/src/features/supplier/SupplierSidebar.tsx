"use client";

import Link from "next/link";
import { usePathname, useSearchParams } from "next/navigation";
import { useState, type ReactNode } from "react";
import { accountApi } from "@/lib/api";
import { activeHref } from "@/lib/cabinet";
import { hardNavigate } from "@/lib/redirect";
import { useI18n } from "@/lib/i18n/client";
import type { Dictionary } from "@/lib/i18n/types";
import { useSubmit } from "@/hooks/useSubmit";
import type { Me, Membership } from "@/types/api";
import { Logo } from "@/components/layout/Logo";
import { Icon, type IconName } from "@/components/ui/Icon";
import { Alert } from "@/components/ui/Field";
import { adminSections } from "@/features/admin/access";
import { useMe } from "@/features/account/MeContext";

type Leaf = { key: string; label: string; href?: string };
type Entry = Leaf & { icon: IconName; children?: Leaf[] };
type Section = { key: string; title?: string; entries: Entry[] };

/**
 * The supplier menu. A section without `href` is not built yet: it is shown
 * disabled with «Жақында / Скоро», never as a working page. Owner-only work
 * (new offers, catalogue requests) is listed for the owner only; the API
 * enforces the same rule.
 */
function buildMenu(t: Dictionary, me: Me, company: Membership): Section[] {
  const n = t.supplier.nav;
  const owner = company.role === "owner";
  const products: Leaf[] = [
    { key: "all", label: n.allProducts, href: "/account/offers" },
    ...(owner ? [{ key: "add", label: n.addProduct, href: "/account/offers/new" }] : []),
    { key: "import", label: n.import },
    { key: "published", label: n.published, href: "/account/offers?filter=published" },
    { key: "drafts", label: n.drafts, href: "/account/offers?filter=draft" },
    { key: "hidden", label: n.hidden, href: "/account/offers?filter=hidden" },
    { key: "archive", label: n.archive },
    ...(owner
      ? [
          { key: "requests", label: n.requests, href: "/account/catalog-requests" },
          { key: "moderation", label: n.moderation, href: "/account/catalog-requests?status=in_review" },
          { key: "rejected", label: n.rejected, href: "/account/catalog-requests?status=rejected" },
        ]
      : []),
  ];
  const platform: Entry[] = [
    ...(me.platform_roles.includes("mrx") ? [{ key: "mrx", label: t.verification.mrxTitle, icon: "shield" as const, href: "/account/mrx" }] : []),
    ...(me.platform_permissions.includes("catalog.moderate")
      ? [{ key: "moderation", label: t.catalogRequests.moderationTitle, icon: "layers" as const, href: "/account/catalog-moderation" }]
      : []),
    ...(adminSections(me).length > 0 ? [{ key: "admin", label: t.admin.title, icon: "settings" as const, href: "/account/admin" }] : []),
  ];
  return [
    {
      key: "main",
      entries: [
        { key: "home", label: n.home, icon: "home", href: "/account" },
        { key: "products", label: n.products, icon: "box", children: products },
        { key: "stock", label: n.stock, icon: "warehouse" },
      ],
    },
    {
      key: "orders",
      title: t.supplier.groups.orders,
      entries: [
        {
          key: "orders",
          label: t.supplier.groups.orders,
          icon: "cart",
          children: [
            { key: "new", label: n.ordersNew },
            { key: "processing", label: n.ordersProcessing },
            { key: "warehouse", label: n.ordersWarehouse },
            { key: "delivered", label: n.ordersDelivered },
          ],
        },
        { key: "closed", label: n.closedOrders, icon: "archive" },
        { key: "returns", label: n.returns, icon: "undo" },
        { key: "complaints", label: n.complaints, icon: "alert" },
        { key: "analytics", label: n.analytics, icon: "chart" },
        { key: "top", label: n.topProducts, icon: "star" },
      ],
    },
    {
      key: "company",
      title: t.supplier.groups.company,
      entries: [
        { key: "company", label: n.company, icon: "store", href: "/account/company" },
        { key: "verification", label: t.verification.title, icon: "shield", href: "/account/verification" },
        { key: "members", label: n.members, icon: "users", href: "/account/members" },
        ...(owner
          ? [
              { key: "settings", label: n.companySettings, icon: "settings" as const },
              { key: "subscription", label: n.subscription, icon: "card" as const },
            ]
          : []),
      ],
    },
    {
      key: "account",
      title: t.supplier.groups.account,
      entries: [
        {
          key: "invitations",
          label: t.account.invitations + (me.pending_invitations ? ` (${me.pending_invitations})` : ""),
          icon: "send",
          href: "/account/invitations",
        },
        { key: "profile", label: t.account.profile, icon: "user", href: "/account/profile" },
        { key: "security", label: t.account.security, icon: "lock", href: "/account/security" },
      ],
    },
    ...(platform.length > 0 ? [{ key: "platform", title: t.supplier.groups.platform, entries: platform }] : []),
  ];
}

function hrefsOf(sections: Section[]): string[] {
  const out: string[] = [];
  for (const s of sections)
    for (const e of s.entries) {
      if (e.href) out.push(e.href);
      for (const c of e.children ?? []) if (c.href) out.push(c.href);
    }
  return out;
}

export function SupplierSidebar({
  collapsed,
  drawer,
  onClose,
  onToggle,
}: {
  collapsed: boolean;
  drawer: boolean;
  onClose: () => void;
  onToggle: () => void;
}) {
  const { t } = useI18n();
  const me = useMe();
  const pathname = usePathname();
  const search = useSearchParams();
  const company = me.companies.find((c) => c.id === me.active_company_id);
  const [closed, setClosed] = useState<Record<string, boolean>>({});
  if (!company) return null;

  const sections = buildMenu(t, me, company);
  const current = activeHref(hrefsOf(sections), pathname, new URLSearchParams(search.toString()));
  // Labels hide only on wide screens: the phone drawer is always full width.
  const label = collapsed ? "lg:sr-only" : "";
  const wide = collapsed ? "lg:hidden" : "";

  function openGroup(key: string) {
    if (collapsed) onToggle();
    setClosed((c) => ({ ...c, [key]: collapsed ? false : !c[key] }));
  }

  return (
    <>
      {drawer ? <div className="fixed inset-0 z-40 bg-ink-900/50 lg:hidden" onClick={onClose} aria-hidden="true" /> : null}
      <aside
        aria-label={t.supplier.sidebar.navigation}
        className={`fixed inset-y-0 left-0 z-50 flex w-[280px] max-w-[85vw] shrink-0 flex-col bg-brand-950 text-brand-100 transition-[transform,width] duration-200 lg:sticky lg:top-0 lg:z-auto lg:h-dvh lg:max-w-none lg:translate-x-0 ${
          drawer ? "visible translate-x-0" : "invisible -translate-x-full lg:visible"
        } ${collapsed ? "lg:w-[84px]" : "lg:w-[280px]"}`}
      >
        <div className="flex h-16 shrink-0 items-center justify-between gap-2 overflow-hidden px-6">
          {/* Collapsed: only the building mark shows; the shared logo itself is unchanged. */}
          <div className={collapsed ? "lg:w-9 lg:shrink-0 lg:overflow-hidden lg:*:w-max" : "min-w-0"}>
            <Logo suffix={t.header.logoSuffix} />
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label={t.supplier.sidebar.close}
            className="grid h-10 w-10 shrink-0 cursor-pointer place-items-center rounded-xl text-brand-100 hover:bg-white/10 lg:hidden"
          >
            <Icon name="close" />
          </button>
        </div>

        <CompanyCard company={company} collapsed={collapsed} />

        <nav aria-label={t.supplier.sidebar.navigation} className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-3 pb-3 [scrollbar-color:var(--color-brand-700)_transparent] [scrollbar-width:thin]">
          {sections.map((s) => (
            <div key={s.key} className="mt-3 first:mt-1">
              {s.title ? (
                <p className={`px-3 pb-1 text-[11px] font-bold uppercase tracking-wider text-brand-300 ${wide}`}>{s.title}</p>
              ) : null}
              <ul className="space-y-0.5">
                {s.entries.map((e) => {
                  const childActive = (e.children ?? []).some((c) => c.href && c.href === current);
                  const open = !closed[e.key] && !collapsed;
                  return (
                    <li key={e.key}>
                      {e.children ? (
                        <>
                          <button
                            type="button"
                            onClick={() => openGroup(e.key)}
                            aria-expanded={open}
                            title={collapsed ? e.label : undefined}
                            className={`${row} w-full cursor-pointer ${childActive ? "text-white" : "text-brand-100 hover:bg-white/5"}`}
                          >
                            <Icon name={e.icon} className="h-5 w-5 shrink-0" />
                            <span className={`min-w-0 flex-1 truncate text-left ${label}`}>{e.label}</span>
                            {e.children.every((c) => !c.href) ? <Soon className={wide} /> : null}
                            <Icon name="chevronDown" className={`h-4 w-4 shrink-0 transition-transform ${open ? "" : "-rotate-90"} ${wide}`} />
                          </button>
                          {open ? (
                            <ul className="mb-1 ml-5 space-y-0.5 border-l border-white/10 pl-3">
                              {e.children.map((c) => (
                                <li key={c.key}>
                                  <Item href={c.href} active={c.href === current} onNavigate={onClose} small>
                                    <span className="min-w-0 flex-1 truncate">{c.label}</span>
                                    {c.href || e.children!.every((x) => !x.href) ? null : <Soon />}
                                  </Item>
                                </li>
                              ))}
                            </ul>
                          ) : null}
                        </>
                      ) : (
                        <Item href={e.href} active={e.href === current} onNavigate={onClose} title={collapsed ? e.label : undefined}>
                          <Icon name={e.icon} className="h-5 w-5 shrink-0" />
                          <span className={`min-w-0 flex-1 truncate ${label}`}>{e.label}</span>
                          {e.href ? null : <Soon className={wide} />}
                        </Item>
                      )}
                    </li>
                  );
                })}
              </ul>
            </div>
          ))}
        </nav>

        <div className={`m-3 shrink-0 rounded-2xl bg-white/5 p-4 ring-1 ring-white/10 ${collapsed ? "lg:p-2" : ""}`}>
          <p className="flex items-center gap-3 font-semibold text-white" title={collapsed ? t.supplier.support.title : undefined}>
            <Icon name="support" className={`h-7 w-7 shrink-0 text-accent-400 ${collapsed ? "lg:mx-auto" : ""}`} />
            <span className={label}>{t.supplier.support.title}</span>
          </p>
          <div className={wide}>
            <p className="mt-2 text-xs text-brand-200">{t.supplier.support.text}</p>
            <button
              type="button"
              disabled
              aria-disabled="true"
              className="mt-3 flex w-full cursor-not-allowed items-center justify-center gap-2 rounded-xl bg-white/10 px-3 py-2.5 text-sm font-semibold text-brand-200"
            >
              <Icon name="send" className="h-4 w-4" />
              {t.supplier.support.chat}
              <Soon />
            </button>
          </div>
        </div>
      </aside>
    </>
  );
}

const row = "relative flex min-h-11 items-center gap-3 rounded-xl px-3 text-sm font-medium transition-colors";

function Item({
  href,
  active,
  small,
  title,
  onNavigate,
  children,
}: {
  href?: string;
  active: boolean;
  small?: boolean;
  title?: string;
  onNavigate: () => void;
  children: ReactNode;
}) {
  const size = small ? "min-h-9 text-[13px]" : "";
  if (!href) {
    return (
      <span aria-disabled="true" title={title} className={`${row} ${size} cursor-default text-brand-300/70`}>
        {children}
      </span>
    );
  }
  return (
    <Link
      href={href}
      onClick={onNavigate}
      title={title}
      aria-current={active ? "page" : undefined}
      className={`${row} ${size} focus-visible:outline-2 focus-visible:outline-accent-400 ${
        active
          ? "bg-brand-700 text-white before:absolute before:inset-y-2 before:left-0 before:w-1 before:rounded-full before:bg-accent-400"
          : "text-brand-100 hover:bg-white/5 hover:text-white"
      }`}
    >
      {children}
    </Link>
  );
}

function Soon({ className = "" }: { className?: string }) {
  const { t } = useI18n();
  return (
    <span className={`shrink-0 rounded-full bg-white/10 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide text-brand-200 ${className}`}>
      {t.supplier.soon}
    </span>
  );
}

/** Active company: name, verification, the user's role; a switch when there are several companies. */
function CompanyCard({ company, collapsed }: { company: Membership; collapsed: boolean }) {
  const { t } = useI18n();
  const me = useMe();
  const { pending, error, run } = useSubmit();
  const verified = company.verification === "approved";
  return (
    <div className={`mx-3 shrink-0 rounded-2xl bg-white/5 p-3 ring-1 ring-white/10 ${collapsed ? "lg:p-2" : ""}`}>
      <div className="flex items-center gap-3" title={collapsed ? company.name : undefined}>
        <span className={`grid h-11 w-11 shrink-0 place-items-center rounded-xl bg-brand-800 text-accent-400 ${collapsed ? "lg:mx-auto" : ""}`}>
          <Icon name="store" className="h-6 w-6" />
        </span>
        <div className={`min-w-0 ${collapsed ? "lg:hidden" : ""}`}>
          <p className="flex items-center gap-1.5 font-bold text-white">
            <span className="truncate" title={company.name}>{company.name}</span>
            {verified ? (
              <span className="grid h-4 w-4 shrink-0 place-items-center rounded-full bg-accent-400 text-brand-950" title={t.verification.status.approved}>
                <Icon name="check" className="h-3 w-3" strokeWidth={3} />
                <span className="sr-only">{t.verification.status.approved}</span>
              </span>
            ) : null}
          </p>
          <p className="truncate text-xs text-brand-200">
            {company.role === "owner" ? t.account.owner : t.account.employee} · {t.supplier.cabinet}
          </p>
        </div>
      </div>
      {verified ? null : (
        <p className={`mt-2 rounded-lg bg-white/5 px-2 py-1 text-xs text-brand-200 ${collapsed ? "lg:hidden" : ""}`}>
          {t.verification.title}: <b className="text-white">{t.verification.status[company.verification]}</b>
        </p>
      )}
      {me.companies.length > 1 ? (
        <label className={`mt-2 block ${collapsed ? "lg:hidden" : ""}`}>
          <span className="sr-only">{t.account.activeCompany}</span>
          <select
            value={me.active_company_id ?? ""}
            disabled={pending}
            onChange={(e) => {
              const id = Number(e.target.value);
              void run(async () => {
                await accountApi.setActiveCompany(id);
                // Full load drops everything cached for the previous company and picks its layout.
                hardNavigate("/account");
              });
            }}
            className="h-10 w-full rounded-xl border border-white/15 bg-brand-900 px-3 text-sm text-white focus:outline-none focus:ring-2 focus:ring-accent-400"
          >
            {me.companies.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
      ) : null}
      {error ? <div className="mt-2"><Alert>{error}</Alert></div> : null}
    </div>
  );
}
