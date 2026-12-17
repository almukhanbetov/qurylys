import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getI18n } from "@/lib/i18n/server";
import { getMeOrNull } from "@/lib/session";
import { safeNext } from "@/lib/redirect";
import { LanguageSelect } from "@/components/layout/LanguageSwitcher";
import { LoginForm } from "@/features/auth/LoginForm";
import { LoginIntro } from "@/features/auth/LoginIntro";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: t.auth.loginTitle };
}

export default async function Page({ searchParams }: { searchParams: Promise<{ next?: string | string[] }> }) {
  const { t } = await getI18n();
  const next = safeNext((await searchParams).next);
  if (await getMeOrNull()) redirect(next);
  return (
    <div className="px-3 py-4 sm:px-5 sm:py-8 lg:pb-14 lg:pt-[38px]">
      <div className="mx-auto grid w-full max-w-[560px] overflow-hidden rounded-[20px] border border-ink-200 bg-white shadow-[0_17px_45px] shadow-brand-900/[.07] lg:min-h-[700px] lg:max-w-[1126px] lg:grid-cols-[46fr_54fr]">
        <LoginIntro />
        <section className="flex min-w-0 flex-col justify-center p-5 sm:p-8 lg:px-[min(68px,5vw)] lg:py-10">
          <div className="mb-6 flex justify-end">
            <LanguageSelect />
          </div>
          <h1 className="text-[26px] font-extrabold leading-tight tracking-tight text-brand-900 lg:text-[29px]">{t.auth.loginTitle}</h1>
          <p className="mb-6 mt-2 text-[13px] text-ink-500">{t.auth.loginIntro}</p>
          <LoginForm next={next} />
        </section>
      </div>
    </div>
  );
}
