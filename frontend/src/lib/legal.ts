// Approved legal texts linked from the registration consents. Until a text is
// approved its link stays null: the form shows the link disabled with «Жақында /
// Скоро», and no page imitates a legal text.
//
// To publish a text: put the approved URL for each language here (an external
// document, or a QURYLYS page added for it, e.g. "/legal/privacy"), and change the
// matching version in backend/internal/companies/model.go (PersonalDataVersion,
// TermsVersion) so user_consents records which text was accepted.
// See docs/registration/company-registration.md.
import type { Locale } from "@/lib/i18n/types";

export type LegalDocument = "privacy" | "terms";

export const LEGAL_LINKS: Record<LegalDocument, Record<Locale, string | null>> = {
  privacy: { kk: null, ru: null },
  terms: { kk: null, ru: null },
};

/** The link for the language; an external URL opens in a new tab. */
export function legalLink(doc: LegalDocument, locale: Locale): { href: string; external: boolean } | null {
  const href = LEGAL_LINKS[doc][locale];
  if (!href) return null;
  return { href, external: /^https?:\/\//.test(href) };
}
