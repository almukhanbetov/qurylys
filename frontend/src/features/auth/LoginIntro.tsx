import { getI18n } from "@/lib/i18n/server";

/** Left half of the sign-in page. Phones and tablets get only the short heading. */
export async function LoginIntro() {
  const { t } = await getI18n();
  return (
    <aside className="relative flex min-w-0 flex-col justify-between gap-8 overflow-hidden bg-linear-145 from-brand-100 to-[color-mix(in_srgb,var(--color-accent-400)_12%,var(--color-ink-50))] px-5 py-6 sm:px-8 lg:px-[min(52px,4vw)] lg:pb-8 lg:pt-[60px]">
      <Ornament />
      <div className="relative">
        <p className="flex items-center gap-2 text-[11px] font-extrabold tracking-[.13em] text-brand-700">
          <span className="h-[7px] w-[7px] rounded-full bg-brand-700" aria-hidden="true" />
          QURYLYS B2B
        </p>
        <h2 className="mt-3 text-2xl font-extrabold leading-[1.12] tracking-[-.04em] text-brand-900 sm:text-3xl lg:mt-[52px] lg:max-w-[420px] lg:text-[clamp(38px,3.3vw,50px)]">
          {t.auth.introTitle}
        </h2>
        <p className="mt-2 text-[13px] leading-relaxed text-ink-600 lg:mt-6 lg:max-w-[340px] lg:text-[15px] lg:leading-[1.75]">{t.auth.introText}</p>
        <div className="hidden lg:block">
          <div className="mb-[26px] mt-[34px] h-0.5 w-[42px] bg-brand-300" />
          <ol className="grid gap-3.5">
            {t.auth.introPoints.map((text, i) => (
              <li key={text} className="flex items-center gap-3 text-[13px] text-brand-900">
                <span className="grid h-[31px] w-[31px] shrink-0 place-items-center rounded-lg border border-brand-200 bg-white text-[11px] font-extrabold text-brand-700" aria-hidden="true">
                  0{i + 1}
                </span>
                {text}
              </li>
            ))}
          </ol>
        </div>
      </div>
      <p className="relative hidden justify-between gap-3 text-[11px] font-semibold tracking-[.03em] text-ink-500 lg:flex">
        <span>QURYLYS B2B</span>
        <span>BUSINESS PLATFORM / KZ</span>
      </p>
    </aside>
  );
}

/** The shanyrak ornament of the previous sign-in page. */
function Ornament() {
  return (
    <svg viewBox="0 0 160 160" fill="none" stroke="currentColor" strokeWidth={2} aria-hidden="true" className="pointer-events-none absolute left-0 top-0 hidden h-[407px] w-[407px] text-brand-700/10 lg:block">
      <path d="M80 18v124M18 80h124M36 36l88 88M124 36l-88 88" />
      <circle cx="80" cy="80" r="44" />
      <circle cx="80" cy="80" r="8" className="text-accent-400/40" stroke="currentColor" />
      <path d="M80 36v12m0 64v12M36 80h12m64 0h12M49 49l9 9m44 44 9 9m0-62-9 9m-44 44-9 9" />
    </svg>
  );
}
