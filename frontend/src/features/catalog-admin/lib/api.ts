import { createClient, HttpError } from "./http";
import { translator } from "./i18n";

/** The admin speaks the languages of QURYLYS; the language is the qurylys_locale cookie (settings.tsx). */
export type Lang = "ru" | "kk";

let current: Lang = "kk";
export function setLang(l: Lang) {
  current = l;
}
export function getLang(): Lang {
  return current;
}

/**
 * Client of the catalog admin API of the QURYLYS backend (/api/v1/catalog-admin), with the
 * interface the KASPIGOODS screens expect. The session is the HttpOnly cookie of QURYLYS; every
 * state-changing request carries the QURYLYS CSRF header (http.ts).
 */
export const api = createClient({ baseURL: (process.env.NEXT_PUBLIC_API_BASE_URL || "/api/v1") + "/catalog-admin", timeout: 120_000 });

const signedOut = new Set<() => void>();
/** Подписка на ответ 401 «сессии нет». Возвращает функцию отписки. */
export function onSignedOut(fn: () => void): () => void {
  signedOut.add(fn);
  return () => {
    signedOut.delete(fn);
  };
}

api.beforeRequest((cfg) => {
  const p = cfg.params ?? {};
  return p.lang === undefined ? { ...cfg, params: { ...p, lang: getLang() } } : cfg;
});

api.afterError((e) => {
  if (e.response?.status === 401) signedOut.forEach((fn) => fn());
});

export interface ApiErrorBody {
  error?: string;
  message?: string;
  code?: string;
  detail?: string;
  missing_permission?: string;
}

/** Человекочитаемое сообщение об ошибке API (с кодом правила БД, если он есть). */
export function errorMessage(e: unknown, lang: Lang = getLang()): string {
  const t = translator(lang);
  if (e instanceof HttpError) {
    const b = e.response?.data as ApiErrorBody | undefined;
    if (e.response?.status === 401) return t(b?.error === "invalid_credentials" ? "err.invalid_credentials" : "err.token");
    if (e.response?.status === 403) return `${t("err.forbidden")}${b?.missing_permission ? `: ${b.missing_permission}` : ""}.`;
    // известные коды API переводятся; исходный текст сервера остаётся в errorDetail
    const known = b?.error ? t.maybe(`err.${b.error}`) : undefined;
    if (known) return known;
    if (b?.message) return b.code ? `${b.message} [${b.code}]` : b.message;
    if (b?.error) return b.error;
    if (e.code === "ECONNABORTED") return t("err.timeout");
    if (!e.response) return t("err.offline");
    return `HTTP ${e.response.status}`;
  }
  return e instanceof Error ? e.message : String(e);
}

/** Подробности нарушения правил БД (detail из catalog_raise), если они есть. */
export function errorDetail(e: unknown): string | undefined {
  if (e instanceof HttpError) {
    const b = e.response?.data as ApiErrorBody | undefined;
    return b?.detail ?? (b?.error && translator(getLang()).maybe(`err.${b.error}`) ? b.message : undefined);
  }
  return undefined;
}

export interface Page<T> {
  items: T[];
  total: number;
}
