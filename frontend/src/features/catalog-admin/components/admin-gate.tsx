"use client";

import { usePathname, useRouter } from "next/navigation";
import { useEffect } from "react";
import { Shell } from "@/features/catalog-admin/components/shell";
import { ErrorBox, UiLang } from "@/features/catalog-admin/components/ui";
import { loginPath } from "@/features/catalog-admin/lib/auth";
import { translator } from "@/features/catalog-admin/lib/i18n";
import { useSettings } from "./settings";

/**
 * Рамка админки после входа. Это удобство, а не защита: данные закрыты в backend,
 * который проверяет сессию и разрешения на каждом запросе.
 */
export function AdminGate({ children }: { children: React.ReactNode }) {
  const path = usePathname();
  const router = useRouter();
  const { auth, refreshMe, lang } = useSettings();

  useEffect(() => {
    if (auth === "ended") router.replace(loginPath(path + window.location.search));
  }, [auth, path, router]);

  return (
    <UiLang lang={lang}>
      {auth === "error" ? (
        <div className="flex min-h-screen items-center justify-center bg-ink-50">
          <ErrorBox error={translator(lang)("err.offline")} onRetry={() => void refreshMe()} />
        </div>
      ) : (
        <Shell>{children}</Shell>
      )}
    </UiLang>
  );
}
