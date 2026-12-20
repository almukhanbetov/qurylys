/**
 * Sign-in role codes (docs/migration/didar-login.md). The server checks that
 * the account already holds the role; the code itself grants nothing.
 */
export const ROLE_CODES = ["MP", "SL", "MRX", "SA"] as const;
export type RoleCode = (typeof ROLE_CODES)[number];

/** Cabinet each role opens after sign-in. */
export const ROLE_CABINET: Record<RoleCode, string> = {
  MP: "/account",
  SL: "/account/offers",
  MRX: "/account/mrx",
  SA: "/account/admin",
};

/** Same normalisation as the API: trimmed, upper case. */
export function normalizeRoleCode(value: string): string {
  return value.trim().toUpperCase();
}

/**
 * Where to go after sign-in: an explicit ?next= wins, then the role's
 * cabinet, then the default cabinet.
 */
export function afterLogin(next: string, code: string): string {
  const c = normalizeRoleCode(code);
  if (next !== "/account" || !(ROLE_CODES as readonly string[]).includes(c)) return next;
  return ROLE_CABINET[c as RoleCode];
}
