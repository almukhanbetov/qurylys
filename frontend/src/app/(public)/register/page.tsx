import type { Metadata } from "next";
import { getI18n } from "@/lib/i18n/server";
import { getMeOrNull } from "@/lib/session";
import { BusinessRegistration } from "@/features/registration/BusinessRegistration";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: t.registration.pageTitle };
}

/**
 * Business registration (docs/registration/company-registration.md). A guest
 * creates the account here too (email code); a signed-in user registers one
 * more company on the existing account.
 */
export default async function Page({ searchParams }: { searchParams: Promise<{ role?: string | string[] }> }) {
  // Only preselects the form field; the visitor can change it.
  const role = (await searchParams).role === "supplier" ? "supplier" : "buyer";
  const me = await getMeOrNull();
  return <BusinessRegistration key={role} role={role} me={me ? { full_name: me.full_name, email: me.email } : null} />;
}
