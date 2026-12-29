"use client";

import { createContext, useCallback, useContext, useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { authApi, ApiError, pricesApi } from "@/lib/api";
import { setLocale } from "@/lib/i18n/actions";
import { useI18n } from "@/lib/i18n/client";
import { hardNavigate } from "@/lib/redirect";
import type { Me } from "@/types/api";
import { onSignedOut, setLang as setApiLang, type Lang } from "@/features/catalog-admin/lib/api";
import { allows, principalOf, type Principal } from "@/features/catalog-admin/lib/auth";

export type { Principal };

/** in — вход выполнен; ended — сессия закончилась во время работы; error — backend недоступен. */
export type AuthStatus = "in" | "ended" | "error";

interface Settings {
  lang: Lang;
  setLang: (l: Lang) => void;
  me: Principal | null;
  auth: AuthStatus;
  can: (perm: string) => boolean;
  refreshMe: () => Promise<void>;
  signOut: () => Promise<void>;
}

const Ctx = createContext<Settings | null>(null);

/**
 * Язык и вход. В QURYLYS админка каталога работает в обычной сессии QURYLYS (HttpOnly-cookie):
 * своего входа и своих паролей у неё нет. Язык — общий язык сайта (cookie qurylys_locale).
 * Сервер проверяет разрешения на каждом запросе; здесь — только удобство интерфейса.
 */
export function SettingsProvider({ initial, children }: { initial: Me; children: React.ReactNode }) {
  const { locale } = useI18n();
  const router = useRouter();
  const lang: Lang = locale === "ru" ? "ru" : "kk";
  setApiLang(lang);
  const [me, setMe] = useState<Principal | null>(() => principalOf(initial));
  const [auth, setAuth] = useState<AuthStatus>("in");

  useEffect(
    () =>
      onSignedOut(() => {
        setMe(null);
        setAuth("ended");
      }),
    [],
  );

  const refreshMe = useCallback(async () => {
    try {
      setMe(principalOf(await pricesApi.me()));
      setAuth("in");
    } catch (e) {
      setAuth(e instanceof ApiError && e.status === 401 ? "ended" : "error");
    }
  }, []);

  const signOut = useCallback(async () => {
    try {
      await authApi.logout();
    } catch (e) {
      if (!(e instanceof ApiError && e.status === 401)) throw e;
    }
    hardNavigate("/login");
  }, []);

  const setLang = (l: Lang) => {
    void setLocale(l).then(() => router.refresh());
  };
  const can = (perm: string) => allows(me?.permissions, perm);

  return <Ctx.Provider value={{ lang, setLang, me, auth, can, refreshMe, signOut }}>{children}</Ctx.Provider>;
}

export function useSettings(): Settings {
  const v = useContext(Ctx);
  if (!v) throw new Error("SettingsProvider missing");
  return v;
}
