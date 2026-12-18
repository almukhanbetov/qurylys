import type { ReactNode } from "react";
import { BrandLogo } from "@/components/layout/Logo";
import { getI18n } from "@/lib/i18n/server";

/** Account-only registration and password recovery: own light header, no marketplace menu, search or footer. Sign-in (/login) uses the marketplace layout. */
export default async function AuthLayout({ children }: { children: ReactNode }) {
  const { t } = await getI18n();
  return (
    <div className="flex min-h-screen flex-col bg-[color-mix(in_srgb,var(--color-accent-400)_5%,white)]">
      <header className="border-b border-ink-200 bg-white px-4 py-3 sm:px-8 lg:py-[18px]">
        <BrandLogo caption={t.auth.slogan} />
      </header>
      <main className="flex-1">{children}</main>
    </div>
  );
}
