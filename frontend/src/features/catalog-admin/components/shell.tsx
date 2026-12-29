"use client";

import {
  Building2,
  ChevronRight,
  Database,
  FolderTree,
  GitCompare,
  Home,
  LogOut,
  Layers,
  ListChecks,
  Menu,
  Package,
  Ruler,
  Settings,
  SlidersHorizontal,
  Store,
  Tag,
  Upload,
  UserRound,
} from "lucide-react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { createContext, useContext, useEffect, useState } from "react";
import { type Lang } from "@/features/catalog-admin/lib/api";
import { ADMIN } from "@/features/catalog-admin/lib/auth";
import { useSettings } from "./settings";
import { cx, useTr } from "./ui";

/** Разделы KASPIGOODS. ready: подключены к API QURYLYS на этом этапе; остальные — «Скоро» (этапы B2–B5). */
export const nav = [
  { href: ADMIN, key: "nav.home", icon: Home, ready: true },
  { href: `${ADMIN}/categories`, key: "nav.categories", icon: FolderTree, ready: true },
  { href: `${ADMIN}/attributes`, key: "nav.attributes", icon: SlidersHorizontal, ready: true },
  { href: `${ADMIN}/attribute-groups`, key: "nav.groups", icon: Layers, ready: false },
  { href: `${ADMIN}/options`, key: "nav.options", icon: ListChecks, ready: true },
  { href: `${ADMIN}/products`, key: "nav.products", icon: Package, ready: true },
  { href: `${ADMIN}/brands`, key: "nav.brands", icon: Tag, ready: true },
  { href: `${ADMIN}/manufacturers`, key: "nav.manufacturers", icon: Building2, ready: false },
  { href: `${ADMIN}/sellers`, key: "nav.sellers", icon: Store, ready: false },
  { href: `${ADMIN}/sources`, key: "nav.sources", icon: Database, ready: false },
  { href: `${ADMIN}/import`, key: "nav.import", icon: Upload, ready: false },
  { href: `${ADMIN}/mappings`, key: "nav.mappings", icon: GitCompare, ready: false },
  { href: `${ADMIN}/units`, key: "nav.units", icon: Ruler, ready: true },
  { href: "/account/security", key: "nav.settings", icon: Settings, ready: true },
] as const;

// ---------- breadcrumbs ----------

interface Crumb {
  label: string;
  href?: string;
}
const CrumbCtx = createContext<{ extra: Crumb[]; setExtra: (c: Crumb[]) => void }>({ extra: [], setExtra: () => {} });

/** Страница добавляет свои звенья хлебных крошек (например, название товара). */
export function useCrumbs(c: Crumb[]) {
  const { setExtra } = useContext(CrumbCtx);
  const key = JSON.stringify(c);
  useEffect(() => {
    setExtra(JSON.parse(key));
    return () => setExtra([]);
  }, [key, setExtra]);
}

function Breadcrumbs() {
  const path = usePathname();
  const t = useTr();
  const { extra } = useContext(CrumbCtx);
  const seg = path.slice(ADMIN.length).split("/").filter(Boolean);
  const crumbs: Crumb[] = [{ label: t("nav.home"), href: ADMIN }];
  if (seg.length > 0) {
    const item = nav.find((n) => n.href === `${ADMIN}/${seg[0]}`);
    if (item) crumbs.push({ label: t(item.key), href: item.href });
  }
  crumbs.push(...extra);
  return (
    <nav aria-label={t("nav.crumbs")} className="mb-3 flex flex-wrap items-center gap-1 text-xs text-ink-500">
      {crumbs.map((c, i) => (
        <span key={i} className="flex items-center gap-1">
          {i > 0 && <ChevronRight className="h-3 w-3 text-ink-300" />}
          {c.href && i < crumbs.length - 1 ? (
            <Link href={c.href} className="hover:text-brand-700">
              {c.label}
            </Link>
          ) : (
            <span className="text-ink-700">{c.label}</span>
          )}
        </span>
      ))}
    </nav>
  );
}

// ---------- layout ----------

/** Знак QURYLYS (здание), как в components/layout/Logo. */
function Mark() {
  return (
    <span className="grid h-7 w-7 shrink-0 place-items-center rounded-md bg-brand-900 text-accent-400">
      <svg viewBox="0 0 24 24" className="h-5 w-5" fill="none" stroke="currentColor" strokeWidth={1.7} aria-hidden="true">
        <path d="M2 21h20M4 21V11l5-2v12M9 21V5l5-2 2 1v17M16 10l4 2v9M12 8v1.5M12 12v1.5M12 16v1.5" strokeLinejoin="round" strokeLinecap="round" />
      </svg>
    </span>
  );
}

function Header({ onMenu }: { onMenu: () => void }) {
  const { lang, setLang, me, signOut } = useSettings();
  const t = useTr();
  const [leaving, setLeaving] = useState(false);
  const [health, setHealth] = useState<"ok" | "down" | "?">("?");
  useEffect(() => {
    const check = () =>
      fetch(`${process.env.NEXT_PUBLIC_API_BASE_URL || "/api/v1"}/ready`, { cache: "no-store", signal: AbortSignal.timeout(10_000) })
        .then((r) => setHealth(r.ok ? "ok" : "down"))
        .catch(() => setHealth("down"));
    check();
    const timer = setInterval(check, 30_000);
    return () => clearInterval(timer);
  }, []);
  return (
    <header className="sticky top-0 z-30 flex h-12 items-center gap-3 border-b border-ink-200 bg-white px-3">
      <button type="button" className="rounded p-1 text-ink-500 hover:bg-ink-100 lg:hidden" onClick={onMenu} aria-label={t("nav.menu")}>
        <Menu className="h-5 w-5" />
      </button>
      <Link href={ADMIN} className="flex items-center gap-2 font-extrabold tracking-tight text-brand-900">
        <Mark />
        QURYLYS
        <span className="hidden text-xs font-normal text-ink-400 sm:inline">{t("nav.sub")}</span>
      </Link>
      <div className="ml-auto flex items-center gap-3 text-xs">
        <Link href="/" className="flex items-center gap-1 rounded px-2 py-1 text-brand-700 hover:bg-brand-50">
          <Store className="h-3.5 w-3.5" />
          <span className="hidden sm:inline">{t("nav.store")}</span>
        </Link>
        <span className="flex items-center gap-1.5 text-ink-500">
          <span className={cx("h-2 w-2 rounded-full", health === "ok" ? "bg-brand-500" : health === "down" ? "bg-red-500" : "bg-ink-300")} />
          <span className="hidden sm:inline">{health === "ok" ? t("nav.health.ok") : health === "down" ? t("nav.health.down") : "…"}</span>
        </span>
        <div className="flex overflow-hidden rounded-md border border-ink-300" role="group" aria-label={t("nav.lang")}>
          {(["kk", "ru"] as Lang[]).map((l) => (
            <button
              key={l}
              type="button"
              onClick={() => setLang(l)}
              aria-pressed={lang === l}
              className={cx("px-2 py-0.5 uppercase", lang === l ? "bg-brand-600 text-white" : "bg-white text-ink-600 hover:bg-ink-50")}
            >
              {l}
            </button>
          ))}
        </div>
        {me && (
          <>
            <Link
              href="/account"
              className="flex min-w-0 items-center gap-1.5 rounded px-2 py-1 text-ink-700 hover:bg-ink-100"
              title={`${me.login} · ${t.maybe(`role.${me.role}`) ?? me.role}`}
              data-testid="account"
            >
              <UserRound className="h-4 w-4 shrink-0 text-brand-600" />
              <span className="hidden max-w-40 truncate font-medium sm:inline">{me.name}</span>
              <span className="hidden rounded bg-ink-100 px-1.5 py-px text-[11px] text-ink-600 md:inline">{t.maybe(`role.${me.role}`) ?? me.role}</span>
            </Link>
            <button
              type="button"
              disabled={leaving}
              onClick={() => {
                setLeaving(true);
                signOut().catch(() => setLeaving(false));
              }}
              className="flex items-center gap-1 rounded border border-ink-300 px-2 py-1 text-ink-600 hover:bg-ink-50 disabled:opacity-50"
              aria-label={t("auth.logout")}
              title={t("auth.logout")}
            >
              <LogOut className="h-3.5 w-3.5" />
              <span className="hidden sm:inline">{t("auth.logout")}</span>
            </button>
          </>
        )}
      </div>
    </header>
  );
}

function Sidebar({ open, onClose }: { open: boolean; onClose: () => void }) {
  const path = usePathname();
  const t = useTr();
  return (
    <>
      {open && <div className="fixed inset-0 z-30 bg-ink-900/30 lg:hidden" onClick={onClose} />}
      <aside
        className={cx(
          "fixed bottom-0 left-0 top-12 z-40 w-60 overflow-y-auto border-r border-ink-200 bg-white py-2 transition-transform lg:sticky lg:z-0 lg:h-[calc(100vh-3rem)] lg:translate-x-0",
          open ? "translate-x-0" : "-translate-x-full",
        )}
      >
        <nav className="space-y-0.5 px-2">
          {nav.map((n) => {
            const active = n.href === ADMIN ? path === ADMIN : path === n.href || path.startsWith(n.href + "/");
            const Icon = n.icon;
            if (!n.ready)
              return (
                <span key={n.href} aria-disabled="true" className="flex cursor-default items-center gap-2.5 rounded-md px-2.5 py-1.5 text-sm text-ink-400">
                  <Icon className="h-4 w-4 text-ink-300" />
                  <span className="min-w-0 flex-1 truncate">{t(n.key)}</span>
                  <span className="rounded bg-ink-100 px-1.5 py-px text-[10px] font-medium text-ink-500">{t("nav.soon")}</span>
                </span>
              );
            return (
              <Link
                key={n.href}
                href={n.href}
                onClick={onClose}
                className={cx(
                  "flex items-center gap-2.5 rounded-md px-2.5 py-1.5 text-sm",
                  active ? "bg-brand-50 font-medium text-brand-800" : "text-ink-600 hover:bg-ink-50 hover:text-ink-900",
                )}
              >
                <Icon className={cx("h-4 w-4", active ? "text-brand-600" : "text-ink-400")} />
                {t(n.key)}
              </Link>
            );
          })}
        </nav>
      </aside>
    </>
  );
}

function Footer() {
  const t = useTr();
  return <footer className="border-t border-ink-200 bg-white px-6 py-3 text-xs text-ink-400">{t("nav.footer")}</footer>;
}

export function Shell({ children }: { children: React.ReactNode }) {
  const [menu, setMenu] = useState(false);
  const [extra, setExtra] = useState<Crumb[]>([]);
  return (
    <CrumbCtx.Provider value={{ extra, setExtra }}>
      <div className="min-h-screen bg-ink-50 text-ink-800">
        <Header onMenu={() => setMenu((v) => !v)} />
        <div className="flex">
          <Sidebar open={menu} onClose={() => setMenu(false)} />
          <div className="flex min-h-[calc(100vh-3rem)] min-w-0 flex-1 flex-col">
            <main className="flex-1 p-4 lg:p-6">
              <Breadcrumbs />
              {children}
            </main>
            <Footer />
          </div>
        </div>
      </div>
    </CrumbCtx.Provider>
  );
}
