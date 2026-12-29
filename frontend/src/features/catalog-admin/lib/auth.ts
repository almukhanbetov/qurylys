// Чистые функции входа администратора (проверяются unit-тестами).
import type { Me } from "@/types/api";

/** Корень админки каталога в кабинете QURYLYS. */
export const ADMIN = "/account/catalog-admin";

/** Учётная запись в виде, который ждут экраны админки KASPIGOODS. */
export interface Principal {
  login: string;
  name: string;
  role: string;
  permissions: string[];
}

/**
 * Полномочия экранов (коды KASPIGOODS) из разрешений QURYLYS. Этап B1 — только чтение: любое
 * разрешение каталога (catalog.moderate, catalog.categories, catalog.brands) открывает просмотр,
 * как и на сервере (internal/catalogadmin). Права на изменение появятся вместе с их API (B2–B5).
 */
/**
 * The rights of the panel from the QURYLYS permissions: any catalogue
 * permission opens it for reading; catalog.moderate creates and edits cards
 * (internal/cards, R11). The server checks each action again.
 */
export function permissionsOf(platform: readonly string[]): string[] {
  const out = platform.some((p) => p === "catalog.moderate" || p === "catalog.categories" || p === "catalog.brands") ? ["catalog:read"] : [];
  if (platform.includes("catalog.moderate")) out.push("product:write");
  return out;
}

export function principalOf(me: Me): Principal {
  return {
    login: me.email ?? me.phone ?? `#${me.id}`,
    name: me.full_name,
    role: me.platform_roles.includes("sa") ? "sa" : me.platform_roles.includes("mrx") ? "mrx" : "user",
    permissions: permissionsOf(me.platform_permissions),
  };
}

/** Проверка полномочия; catalog:write включает product:write (то же правило в backend). */
export function allows(permissions: string[] | undefined, perm: string): boolean {
  if (!permissions) return false;
  return permissions.includes(perm) || (perm === "product:write" && permissions.includes("catalog:write"));
}

/** Куда вернуться после входа: только страницы админки этого же сайта, иначе её главная. */
export function safeNext(next: string | null | undefined): string {
  const root = new RegExp(`^${ADMIN}(/|\\?|$)`);
  if (!next || !root.test(next) || /[\\\u0000-\u001f]/.test(next)) return ADMIN;
  const u = new URL(next, "http://local");
  if (u.origin !== "http://local" || !new RegExp(`^${ADMIN}(/|$)`).test(u.pathname)) return ADMIN;
  return u.pathname + u.search;
}

/** Вход — общая страница входа QURYLYS. */
export function loginPath(path: string): string {
  return `/login?${new URLSearchParams({ next: safeNext(path) })}`;
}
