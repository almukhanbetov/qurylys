import type { Metadata } from "next";
import type { ReactNode } from "react";
import { redirect } from "next/navigation";
import { getI18n } from "@/lib/i18n/server";
import { getMe } from "@/lib/session";
import { AdminGate } from "@/features/catalog-admin/components/admin-gate";
import { NoAccess } from "@/features/catalog-admin/components/no-access";
import { SettingsProvider } from "@/features/catalog-admin/components/settings";
import { ADMIN, permissionsOf } from "@/features/catalog-admin/lib/auth";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: { default: t.catalogAdmin.title, template: `%s · ${t.catalogAdmin.title} · QURYLYS` }, robots: { index: false, follow: false } };
}

/**
 * Админка каталога (вариант B): интерфейс KASPIGOODS в кабинете QURYLYS. Вход — сессия QURYLYS;
 * без разрешения каталога — отказ. Данные проверяет сервер (internal/catalogadmin).
 */
export default async function CatalogAdminLayout({ children }: { children: ReactNode }) {
  const me = await getMe();
  if (!me) redirect(`/login?next=${ADMIN}`);
  if (permissionsOf(me.platform_permissions).length === 0) return <NoAccess />;
  return (
    <SettingsProvider initial={me}>
      <AdminGate>{children}</AdminGate>
    </SettingsProvider>
  );
}
