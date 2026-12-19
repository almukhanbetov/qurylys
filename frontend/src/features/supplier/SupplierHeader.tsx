"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { authApi } from "@/lib/api";
import { hardNavigate } from "@/lib/redirect";
import { useI18n } from "@/lib/i18n/client";
import { useSubmit } from "@/hooks/useSubmit";
import { Icon } from "@/components/ui/Icon";
import { LanguageSwitcher } from "@/components/layout/LanguageSwitcher";
import { useActiveCompany, useMe } from "@/features/account/MeContext";

/** Top bar of the supplier cabinet: menu, search in the company's offers, language, profile. */
export function SupplierHeader({ collapsed, onMenu, onToggle }: { collapsed: boolean; onMenu: () => void; onToggle: () => void }) {
  const { t } = useI18n();
  const s = t.supplier;
  const router = useRouter();
  const params = useSearchParams();

  return (
    <header className="sticky top-0 z-30 flex h-16 shrink-0 items-center gap-3 border-b border-ink-200 bg-white/95 px-3 backdrop-blur sm:px-6 lg:px-8">
      <button type="button" onClick={onMenu} aria-label={s.sidebar.open} className={`${iconButton} lg:hidden`}>
        <Icon name="menu" className="h-6 w-6" />
      </button>
      <button
        type="button"
        onClick={onToggle}
        aria-label={collapsed ? s.sidebar.expand : s.sidebar.collapse}
        aria-pressed={collapsed}
        className={`${iconButton} hidden lg:grid`}
      >
        <Icon name="sidebar" className="h-6 w-6" />
      </button>

      <form
        role="search"
        className="flex h-11 min-w-0 flex-1 items-center rounded-xl border border-ink-200 bg-ink-50 focus-within:border-brand-600 focus-within:ring-2 focus-within:ring-brand-200 lg:max-w-xl"
        onSubmit={(e) => {
          e.preventDefault();
          const q = String(new FormData(e.currentTarget).get("q") ?? "").trim();
          router.push(q ? `/account/offers?q=${encodeURIComponent(q)}` : "/account/offers");
        }}
      >
        <Icon name="search" className="ml-3 h-5 w-5 shrink-0 text-ink-500" />
        <input
          // A new search on the offers page re-fills the box.
          key={params.get("q") ?? ""}
          name="q"
          type="search"
          defaultValue={params.get("q") ?? ""}
          placeholder={s.header.search}
          aria-label={s.header.search}
          maxLength={200}
          className="h-full min-w-0 flex-1 bg-transparent px-3 text-sm text-ink-900 placeholder:text-ink-500 focus:outline-none"
        />
      </form>

      <div className="ml-auto flex shrink-0 items-center gap-1 sm:gap-2">
        <div className="hidden rounded-xl bg-brand-900 sm:block">
          <LanguageSwitcher />
        </div>
        <SoonIcon icon="bell" label={s.header.notifications} />
        <SoonIcon icon="help" label={s.header.help} className="hidden md:grid" />
        <ProfileMenu />
      </div>
    </header>
  );
}

const iconButton =
  "grid h-10 w-10 shrink-0 cursor-pointer place-items-center rounded-xl text-ink-700 hover:bg-ink-100 focus-visible:outline-2 focus-visible:outline-brand-600";

/** Not built yet: shown disabled with the «soon» note in its name. */
function SoonIcon({ icon, label, className = "grid" }: { icon: "bell" | "help"; label: string; className?: string }) {
  const { t } = useI18n();
  const text = `${label} — ${t.supplier.soon}`;
  return (
    <span role="img" aria-label={text} title={text} className={`${className} h-10 w-10 shrink-0 place-items-center rounded-xl text-ink-400`}>
      <Icon name={icon} className="h-6 w-6" />
    </span>
  );
}

function ProfileMenu() {
  const { t } = useI18n();
  const me = useMe();
  const company = useActiveCompany();
  const [open, setOpen] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  const { pending, run } = useSubmit();

  useEffect(() => {
    if (!open) return;
    const outside = (e: MouseEvent) => {
      if (box.current && !box.current.contains(e.target as Node)) setOpen(false);
    };
    const escape = (e: KeyboardEvent) => {
      if (e.key === "Escape") setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    document.addEventListener("keydown", escape);
    return () => {
      document.removeEventListener("mousedown", outside);
      document.removeEventListener("keydown", escape);
    };
  }, [open]);

  const initial = me.full_name.trim().charAt(0).toUpperCase() || "?";
  const role = company?.role === "owner" ? t.account.owner : t.account.employee;
  const link = "flex min-h-10 items-center gap-3 rounded-lg px-3 text-sm text-ink-700 hover:bg-ink-50";

  return (
    <div ref={box} className="relative">
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        aria-haspopup="menu"
        aria-label={t.supplier.header.profileMenu}
        className="flex h-11 cursor-pointer items-center gap-2 rounded-xl px-1.5 hover:bg-ink-100 focus-visible:outline-2 focus-visible:outline-brand-600 sm:px-2"
      >
        <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-brand-800 text-sm font-bold text-white">{initial}</span>
        <span className="hidden max-w-40 text-left leading-tight xl:block">
          <span className="block truncate text-sm font-semibold text-ink-900">{me.full_name}</span>
          <span className="block truncate text-xs text-ink-500">{role}</span>
        </span>
        <Icon name="chevronDown" className="hidden h-4 w-4 text-ink-500 sm:block" />
      </button>
      {open ? (
        <div role="menu" className="absolute right-0 top-full z-40 mt-2 w-72 rounded-2xl border border-ink-200 bg-white p-2 shadow-xl">
          <div className="border-b border-ink-100 px-3 pb-2 pt-1">
            <p className="truncate font-semibold text-ink-900">{me.full_name}</p>
            <p className="truncate text-xs text-ink-500">{me.email ?? me.phone}</p>
          </div>
          <div className="mt-1 sm:hidden">
            <div className="rounded-xl bg-brand-900 p-1">
              <LanguageSwitcher />
            </div>
          </div>
          <Link role="menuitem" href="/account/profile" className={link} onClick={() => setOpen(false)}>
            <Icon name="user" /> {t.account.profile}
          </Link>
          <Link role="menuitem" href="/account/company" className={link} onClick={() => setOpen(false)}>
            <Icon name="store" /> {t.supplier.nav.company}
          </Link>
          <Link role="menuitem" href="/account/security" className={link} onClick={() => setOpen(false)}>
            <Icon name="lock" /> {t.account.security}
          </Link>
          <Link role="menuitem" href="/" className={link}>
            <Icon name="home" /> {t.supplier.nav.marketplace}
          </Link>
          <button
            role="menuitem"
            type="button"
            disabled={pending}
            onClick={() =>
              void run(async () => {
                await authApi.logout();
                hardNavigate("/");
              })
            }
            className={`${link} w-full cursor-pointer text-red-700 hover:bg-red-50`}
          >
            <Icon name="logout" /> {t.account.logout}
          </button>
        </div>
      ) : null}
    </div>
  );
}
