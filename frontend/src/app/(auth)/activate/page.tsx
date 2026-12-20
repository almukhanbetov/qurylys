import type { Metadata } from "next";
import { getI18n } from "@/lib/i18n/server";
import { ActivateView } from "@/features/auth/ActivateView";
import { AuthCard } from "@/features/auth/AuthCard";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: t.manage.activate.pageTitle, robots: { index: false } };
}

/** Opens the links of the SA's emails: activation, password reset, email change. The token is in the fragment. */
export default async function Page() {
  const { t } = await getI18n();
  return (
    <AuthCard title={t.manage.activate.pageTitle}>
      <ActivateView />
    </AuthCard>
  );
}
