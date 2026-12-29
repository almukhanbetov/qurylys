import Link from "next/link";
import { getI18n } from "@/lib/i18n/server";

/** Вошедший пользователь без разрешения каталога: только сообщение, данных нет. */
export async function NoAccess() {
  const { t } = await getI18n();
  return (
    <main className="flex min-h-screen items-center justify-center bg-ink-50 p-6">
      <div className="max-w-md rounded-xl border border-ink-200 bg-white p-6 text-center">
        <h1 className="text-lg font-semibold">{t.catalogAdmin.noAccessTitle}</h1>
        <p className="mt-2 text-sm text-ink-600">{t.catalogAdmin.noAccessText}</p>
        <Link href="/account" className="mt-4 inline-block text-sm font-semibold text-brand-700 hover:underline">
          {t.catalogAdmin.toCabinet}
        </Link>
      </div>
    </main>
  );
}
