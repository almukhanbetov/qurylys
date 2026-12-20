"use client";

import Link from "next/link";
import { usePathname, useSearchParams } from "next/navigation";
import type { ReactNode } from "react";
import { activeHref } from "@/lib/cabinet";
import { useI18n } from "@/lib/i18n/client";
import type { Dictionary } from "@/lib/i18n/types";
import type { Me, PlatformPermission } from "@/types/api";
import { Logo } from "@/components/layout/Logo";
import { Icon, type IconName } from "@/components/ui/Icon";
import { useMe } from "@/features/account/MeContext";

type Entry = { key: string; label: string; icon: IconName; href?: string; missing?: boolean; away?: boolean };
type Section = { key: string; title?: string; entries: Entry[] };

/**
 * The SA menu. An entry without `href` is a later stage: shown disabled with
 * «Жақында / Скоро». Catalogue sections need their own permission, which SA
 * grants explicitly (decision SA6): without it they are marked. Catalogue
 * moderation opens inside this frame (its cabinet route stays); MRX work opens
 * in the MRX cabinet.
 */
function buildMenu(t: Dictionary, me: Me): Section[] {
  const n = t.sa.nav;
  const has = (p: PlatformPermission) => me.platform_permissions.includes(p);
  const work: Entry[] = [
    ...(me.platform_roles.includes("mrx") ? [{ key: "mrx", label: n.mrx, icon: "check" as const, href: "/account/mrx", away: true }] : []),
  ];
  return [
    { key: "main", entries: [{ key: "home", label: n.home, icon: "home", href: "/account/admin" }] },
    {
      key: "people",
      title: t.sa.groups.people,
      entries: [
        { key: "users", label: n.users, icon: "users", href: "/account/admin/users" },
        { key: "staff", label: n.staff, icon: "user", href: "/account/admin/staff" },
        { key: "roles", label: n.roles, icon: "shield", href: "/account/admin/roles" },
        { key: "permissions", label: n.permissions, icon: "lock", href: "/account/admin/permissions" },
      ],
    },
    {
      key: "business",
      title: t.sa.groups.business,
      entries: [
        { key: "companies", label: n.companies, icon: "store", href: "/account/admin/companies" },
        { key: "verification", label: n.verification, icon: "clipboard", href: "/account/admin/verification" },
      ],
    },
    {
      key: "catalog",
      title: t.sa.groups.catalog,
      entries: [
        { key: "products", label: n.products, icon: "box", href: "/account/admin/products", missing: !has("catalog.moderate") },
        { key: "categories", label: n.categories, icon: "grid", href: "/account/admin/categories", missing: !has("catalog.categories") },
        { key: "brands", label: n.brands, icon: "tag", href: "/account/admin/brands", missing: !has("catalog.brands") },
        { key: "moderation", label: n.catalogModeration, icon: "layers", href: "/account/admin/catalog-moderation", missing: !has("catalog.moderate") },
      ],
    },
    ...(work.length > 0 ? [{ key: "work", title: t.sa.groups.work, entries: work }] : []),
    {
      key: "system",
      title: t.sa.groups.system,
      entries: [
        { key: "journal", label: n.journal, icon: "file", href: "/account/admin/audit" },
        { key: "settings", label: n.settings, icon: "settings", href: "/account/admin/settings" },
      ],
    },
  ];
}

export function SASidebar({
  collapsed,
  drawer,
  onClose,
}: {
  collapsed: boolean;
  drawer: boolean;
  onClose: () => void;
}) {
  const { t } = useI18n();
  const me = useMe();
  const pathname = usePathname();
  const search = useSearchParams();
  const sections = buildMenu(t, me);
  const hrefs = sections.flatMap((s) => s.entries.flatMap((e) => (e.href && !e.away ? [e.href] : [])));
  const current = activeHref(hrefs, pathname, new URLSearchParams(search.toString()));
  // Labels hide only on wide screens: the phone drawer is always full width.
  const label = collapsed ? "lg:sr-only" : "";
  const wide = collapsed ? "lg:hidden" : "";

  return (
    <>
      {drawer ? <div className="fixed inset-0 z-40 bg-ink-900/50 lg:hidden" onClick={onClose} aria-hidden="true" /> : null}
      <aside
        aria-label={t.sa.navigation}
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

        <div className={`mx-3 shrink-0 rounded-2xl bg-white/5 p-3 ring-1 ring-white/10 ${collapsed ? "lg:p-2" : ""}`}>
          <div className="flex items-center gap-3" title={collapsed ? t.sa.cabinet : undefined}>
            <span className={`grid h-11 w-11 shrink-0 place-items-center rounded-xl bg-accent-400 text-sm font-extrabold text-brand-950 ${collapsed ? "lg:mx-auto" : ""}`}>
              SA
            </span>
            <div className={`min-w-0 ${wide}`}>
              <p className="truncate font-bold text-white">{t.sa.cabinet}</p>
              <p className="truncate text-xs text-brand-200">{me.full_name}</p>
            </div>
          </div>
        </div>

        <nav aria-label={t.sa.navigation} className="min-h-0 flex-1 overflow-y-auto overscroll-contain px-3 pb-3 [scrollbar-color:var(--color-brand-700)_transparent] [scrollbar-width:thin]">
          {sections.map((s) => (
            <div key={s.key} className="mt-3 first:mt-1">
              {s.title ? <p className={`px-3 pb-1 text-[11px] font-bold uppercase tracking-wider text-brand-300 ${wide}`}>{s.title}</p> : null}
              <ul className="space-y-0.5">
                {s.entries.map((e) => (
                  <li key={e.key}>
                    <Item href={e.href} active={!e.away && e.href === current} onNavigate={onClose} title={collapsed ? e.label : undefined}>
                      <Icon name={e.icon} className="h-5 w-5 shrink-0" />
                      <span className={`min-w-0 flex-1 truncate ${label}`}>{e.label}</span>
                      {e.href ? null : <Mark className={wide}>{t.supplier.soon}</Mark>}
                      {e.missing ? <Mark className={wide}>{t.admin.gate.badge}</Mark> : null}
                      {e.away ? <Icon name="chevronRight" className={`h-4 w-4 shrink-0 text-brand-300 ${wide}`} /> : null}
                    </Item>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </nav>

        <div className={`m-3 shrink-0 rounded-2xl bg-white/5 p-4 ring-1 ring-white/10 ${collapsed ? "lg:p-2" : ""}`}>
          <p className="flex items-center gap-3 font-semibold text-white" title={collapsed ? t.sa.security.title : undefined}>
            <Icon name="shield" className={`h-7 w-7 shrink-0 text-accent-400 ${collapsed ? "lg:mx-auto" : ""}`} />
            <span className={label}>{t.sa.security.title}</span>
          </p>
          <p className={`mt-2 text-xs text-brand-200 ${wide}`}>{t.sa.security.text}</p>
        </div>
      </aside>
    </>
  );
}

const row = "relative flex min-h-11 items-center gap-3 rounded-xl px-3 text-sm font-medium transition-colors";

function Item({ href, active, title, onNavigate, children }: { href?: string; active: boolean; title?: string; onNavigate: () => void; children: ReactNode }) {
  if (!href) {
    return (
      <span aria-disabled="true" title={title} className={`${row} cursor-default text-brand-300/70`}>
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
      className={`${row} focus-visible:outline-2 focus-visible:outline-accent-400 ${
        active
          ? "bg-brand-700 text-white before:absolute before:inset-y-2 before:left-0 before:w-1 before:rounded-full before:bg-accent-400"
          : "text-brand-100 hover:bg-white/5 hover:text-white"
      }`}
    >
      {children}
    </Link>
  );
}

function Mark({ className = "", children }: { className?: string; children: ReactNode }) {
  return (
    <span className={`shrink-0 rounded-full bg-white/10 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide text-brand-200 ${className}`}>
      {children}
    </span>
  );
}
