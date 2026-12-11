"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { ApiError, authApi } from "@/lib/api";
import { hardNavigate } from "@/lib/redirect";
import { useI18n } from "@/lib/i18n/client";
import { Icon } from "@/components/ui/Icon";

const focus = "focus-visible:outline-2 focus-visible:outline-accent-400";

/**
 * Ends the session through POST /auth/logout and reloads the home page, so the
 * server-rendered header shows the guest actions at once. A session that has
 * already expired (401) counts as signed out.
 */
function useLogout() {
  const { t } = useI18n();
  const [pending, setPending] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function logout() {
    setPending(true);
    setError(null);
    try {
      await authApi.logout();
    } catch (err) {
      if (!(err instanceof ApiError && err.status === 401)) {
        setError(t.header.logoutFailed);
        setPending(false);
        return;
      }
    }
    hardNavigate("/");
  }

  return { pending, error, logout };
}

/** Desktop header: «Регистрация» and «Вход» for a guest, the account menu otherwise. */
export function HeaderAccount({ signedIn }: { signedIn: boolean }) {
  const { t } = useI18n();
  if (!signedIn) {
    return (
      <div className="hidden items-center gap-2 md:flex">
        <Link
          href="/register"
          className={`flex min-h-11 items-center rounded-xl bg-white px-3 text-sm font-semibold text-brand-900 hover:bg-brand-100 lg:px-4 ${focus}`}
        >
          {t.header.register}
        </Link>
        <Link
          href="/login"
          className={`flex min-h-11 items-center gap-2 rounded-xl bg-white/10 px-3 text-sm font-semibold hover:bg-white/20 ${focus}`}
        >
          {/* Tablets keep the room for the search field. */}
          <Icon name="user" className="hidden h-4 w-4 lg:block" />
          {t.header.signIn}
        </Link>
      </div>
    );
  }
  return <AccountMenu />;
}

function AccountMenu() {
  const { t } = useI18n();
  const { pending, error, logout } = useLogout();
  const [open, setOpen] = useState(false);
  const box = useRef<HTMLDivElement>(null);

  // Close on a click outside the menu.
  useEffect(() => {
    if (!open) return;
    const onDown = (e: MouseEvent) => {
      if (box.current && !box.current.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("mousedown", onDown);
    return () => document.removeEventListener("mousedown", onDown);
  }, [open]);

  return (
    <div ref={box} className="relative hidden md:block" onKeyDown={(e) => e.key === "Escape" && setOpen(false)}>
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        aria-controls="account-menu"
        aria-label={`${t.header.account} — ${t.header.accountMenu}`}
        className={`flex min-h-11 cursor-pointer items-center gap-2 rounded-xl bg-white/10 px-3 text-sm font-semibold hover:bg-white/20 ${focus}`}
      >
        <Icon name="user" className="h-4 w-4" />
        {t.header.account}
        <Icon name="chevronDown" className={`h-4 w-4 transition-transform ${open ? "rotate-180" : ""}`} />
      </button>
      <div
        id="account-menu"
        hidden={!open}
        className="absolute right-0 top-full z-40 mt-2 w-60 rounded-xl border border-ink-100 bg-white p-1.5 text-ink-900 shadow-lg"
      >
        <Link
          href="/account"
          onClick={() => setOpen(false)}
          className={`flex items-center gap-2 rounded-lg px-3 py-2.5 text-sm font-medium hover:bg-ink-50 ${focus}`}
        >
          <Icon name="user" className="h-4 w-4 text-brand-700" />
          {t.header.account}
        </Link>
        <button
          type="button"
          disabled={pending}
          onClick={() => void logout()}
          className={`flex w-full cursor-pointer items-center gap-2 rounded-lg px-3 py-2.5 text-left text-sm font-medium text-red-700 hover:bg-red-50 disabled:cursor-wait disabled:opacity-60 ${focus}`}
        >
          <Icon name="logout" className="h-4 w-4" />
          {t.header.logout}
        </button>
        {error ? (
          <p role="alert" className="px-3 pb-1.5 text-xs text-red-700">
            {error}
          </p>
        ) : null}
      </div>
    </div>
  );
}

/** Phone menu: the same actions as full-width rows. */
export function MobileAccountActions({ signedIn, onNavigate }: { signedIn: boolean; onNavigate: () => void }) {
  const { t } = useI18n();
  const { pending, error, logout } = useLogout();
  const row = "flex min-h-12 items-center gap-2 rounded-lg px-3 text-base font-semibold";

  if (!signedIn) {
    return (
      <div className="mt-1 grid grid-cols-2 gap-2 border-t border-white/10 pt-3 pb-1">
        <Link href="/register" onClick={onNavigate} className={`${row} justify-center bg-white text-brand-900 ${focus}`}>
          {t.header.register}
        </Link>
        <Link href="/login" onClick={onNavigate} className={`${row} justify-center bg-white/10 text-white ${focus}`}>
          <Icon name="user" className="h-5 w-5" />
          {t.header.signIn}
        </Link>
      </div>
    );
  }
  return (
    <div className="mt-1 border-t border-white/10 pt-1">
      <Link href="/account" onClick={onNavigate} className={`${row} text-accent-400 ${focus}`}>
        <Icon name="user" className="h-5 w-5" />
        {t.header.account}
      </Link>
      <button
        type="button"
        disabled={pending}
        onClick={() => void logout()}
        className={`${row} w-full cursor-pointer text-left text-white hover:bg-white/10 disabled:cursor-wait disabled:opacity-60 ${focus}`}
      >
        <Icon name="logout" className="h-5 w-5" />
        {t.header.logout}
      </button>
      {error ? (
        <p role="alert" className="px-3 pb-2 text-sm text-red-200">
          {error}
        </p>
      ) : null}
    </div>
  );
}
