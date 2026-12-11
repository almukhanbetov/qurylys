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
export default async function Page() {
  const me = await getMeOrNull();
  return <BusinessRegistration me={me ? { full_name: me.full_name, email: me.email } : null} />;
}
