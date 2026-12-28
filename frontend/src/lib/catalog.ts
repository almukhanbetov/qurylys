// Input of the catalogue page: scanned codes and price limits.

export type ScannedCode = { gtin: string } | { productId: number };

/** GS1 check digit of an 8, 12, 13 or 14 digit code. */
export function validGtin(digits: string): boolean {
  if (!/^(\d{8}|\d{12}|\d{13}|\d{14})$/.test(digits)) return false;
  let sum = 0;
  for (let i = 0; i < digits.length - 1; i++) {
    sum += Number(digits[digits.length - 2 - i]) * (i % 2 === 0 ? 3 : 1);
  }
  return (10 - (sum % 10)) % 10 === Number(digits[digits.length - 1]);
}

/**
 * Reads what a person or a USB scanner types: barcode digits, a QR code with a
 * link to a QURYLYS product (host is this site's), or a GS1 Digital Link
 * ("…/01/<GTIN>"). Anything else is null: no other site is ever opened.
 */
export function parseCode(raw: string, host: string): ScannedCode | null {
  const text = raw.trim();
  const digits = text.replace(/[\s-]/g, "");
  if (validGtin(digits)) return { gtin: digits };
  let url: URL;
  try {
    url = new URL(text);
  } catch {
    return null;
  }
  if (url.protocol !== "https:" && url.protocol !== "http:") return null;
  const product = url.host === host ? /^\/products\/(\d{1,15})\/?$/.exec(url.pathname) : null;
  if (product) return { productId: Number(product[1]) };
  const gs1 = /\/01\/(\d{14})(?:\/|$)/.exec(url.pathname);
  return gs1 && validGtin(gs1[1]!) ? { gtin: gs1[1]! } : null;
}

/** Whole tenge to tiyn: "" is no limit (undefined), bad input is null. */
export function parseTenge(raw: string): number | undefined | null {
  const s = raw.replace(/\s/g, "");
  if (s === "") return undefined;
  if (!/^\d{1,12}$/.test(s)) return null;
  return Number(s) * 100 || undefined;
}

const NEW_DAYS = 30;

/** "New" badge: the card was added to the catalogue within the last 30 days. */
export function isNew(createdAt: string, now: number): boolean {
  return now - Date.parse(createdAt) < NEW_DAYS * 24 * 60 * 60 * 1000;
}
