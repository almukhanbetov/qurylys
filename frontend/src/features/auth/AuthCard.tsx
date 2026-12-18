import type { ReactNode } from "react";
import { LanguageSelect } from "@/components/layout/LanguageSwitcher";
import { LoginIntro } from "./LoginIntro";

/**
 * The approved two-column panel of the auth pages (sign-in, account sign-up,
 * password recovery): docs/design-system.md, «Вход». Changing it changes all three.
 */
export function AuthCard({ title, intro, children }: { title: string; intro?: string; children: ReactNode }) {
  return (
    <div className="px-3 py-4 sm:px-5 sm:py-8 lg:pb-14 lg:pt-[38px]">
      <div className="mx-auto grid w-full max-w-[560px] overflow-hidden rounded-[20px] border border-ink-200 bg-white shadow-[0_17px_45px] shadow-brand-900/[.07] lg:min-h-[700px] lg:max-w-[1126px] lg:grid-cols-[46fr_54fr]">
        <LoginIntro />
        <section className="flex min-w-0 flex-col justify-center p-5 sm:p-8 lg:px-[min(68px,5vw)] lg:py-10">
          <div className="mb-6 flex justify-end">
            <LanguageSelect />
          </div>
          <h1 className="text-[26px] font-extrabold leading-tight tracking-tight text-brand-900 lg:text-[29px]">{title}</h1>
          {intro ? <p className="mt-2 text-[13px] text-ink-500">{intro}</p> : null}
          <div className="mt-6">{children}</div>
        </section>
      </div>
    </div>
  );
}
