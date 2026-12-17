import type { Metadata } from "next";
import { getI18n } from "@/lib/i18n/server";
import { Breadcrumbs } from "@/features/public/Breadcrumbs";
import { CardArt } from "@/features/home/CardArt";
import { Icon } from "@/components/ui/Icon";
import { Badge } from "@/components/ui/Badge";
import { ButtonLink, UnavailableButton } from "@/components/ui/Button";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: t.assistantPage.title };
}

/** There is no AI module: the chat field is disabled and nothing imitates an answer. */
export default async function AssistantPage() {
  const { t } = await getI18n();
  const a = t.assistantPage;
  return (
    <div className="mx-auto max-w-[1600px] space-y-6 px-4 py-6 sm:px-6">
      <Breadcrumbs items={[{ href: "/", label: t.product.breadcrumbHome }, { label: a.title }]} />
      <div>
        <div className="flex flex-wrap items-center gap-3">
          <h1 className="text-2xl font-bold sm:text-3xl">{a.title}</h1>
          <Badge tone="muted">{t.common.soon}</Badge>
        </div>
        <p className="mt-1 text-sm text-ink-500 sm:text-base">{a.intro}</p>
      </div>
      <div className="grid gap-4 lg:grid-cols-[minmax(0,1fr)_380px]">
        <section aria-labelledby="assistant-status" className="flex min-h-96 flex-col rounded-2xl border border-ink-200 bg-white p-5 sm:p-6">
          <div className="flex flex-1 flex-col items-center justify-center gap-3 py-6 text-center">
            <CardArt name="robot" className="h-28 w-36" />
            <h2 id="assistant-status" className="text-lg font-bold">{a.statusTitle}</h2>
            <p className="max-w-md text-sm text-ink-600">{a.statusText}</p>
            <ButtonLink href="/catalog">{t.common.toCatalog}</ButtonLink>
          </div>
          <div className="flex flex-col gap-2 border-t border-ink-100 pt-4 sm:flex-row">
            <input
              type="text"
              disabled
              aria-label={a.inputPlaceholder}
              placeholder={a.inputPlaceholder}
              className="h-11 min-w-0 flex-1 cursor-not-allowed rounded-xl border border-ink-200 bg-ink-50 px-3 text-base text-ink-500 placeholder:text-ink-500 md:text-sm"
            />
            <UnavailableButton soonLabel={t.common.soon} title={t.common.stageNotice}>{a.send}</UnavailableButton>
          </div>
        </section>
        <section aria-labelledby="assistant-examples" className="rounded-2xl border border-ink-200 bg-white p-5 sm:p-6">
          <h2 id="assistant-examples" className="text-lg font-bold">{a.examplesTitle}</h2>
          <ul className="mt-4 space-y-3">
            {a.examples.map((e) => (
              <li key={e} className="flex items-start gap-2.5 text-sm text-ink-700">
                <Icon name="sparkle" className="mt-0.5 h-4 w-4 shrink-0 text-brand-700" />
                {e}
              </li>
            ))}
          </ul>
        </section>
      </div>
    </div>
  );
}
