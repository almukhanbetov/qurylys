"use client";

import { useSearchParams } from "next/navigation";
import { useI18n } from "@/lib/i18n/client";
import { Icon } from "@/components/ui/Icon";
import { Button } from "@/components/ui/Button";
import { PROMOTION_TABS, readTab, type PromotionTab } from "./types";

/**
 * Promotion types. There is no promotions API yet, so every type shows its
 * empty state; the list will replace it. The type is kept in the URL.
 */
export function PromotionTabs() {
  const { t } = useI18n();
  const p = t.promotionsPage;
  const tab = readTab(useSearchParams().get("type"));

  // Next.js keeps useSearchParams in step with the history, without a request.
  const select = (type: PromotionTab) => {
    if (type !== tab) window.history.pushState(null, "", type === "all" ? "/promotions" : `/promotions?type=${type}`);
  };

  return (
    <section aria-label={p.typesLabel} className="space-y-4">
      <div role="group" aria-label={p.typesLabel} className="-mx-4 flex gap-2 overflow-x-auto px-4 pb-1 sm:mx-0 sm:flex-wrap sm:px-0">
        {PROMOTION_TABS.map((it) => (
          <button
            key={it.type}
            type="button"
            aria-pressed={tab === it.type}
            onClick={() => select(it.type)}
            className={`flex h-11 shrink-0 cursor-pointer items-center gap-2 rounded-xl px-4 text-sm font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-brand-600 ${
              tab === it.type
                ? "bg-brand-700 text-white"
                : "bg-white text-ink-700 ring-1 ring-inset ring-ink-200 hover:bg-brand-50 hover:text-brand-800"
            }`}
          >
            <Icon name={it.icon} className="h-4 w-4" />
            {p.types[it.type]}
          </button>
        ))}
      </div>
      <div aria-live="polite" className="flex min-h-56 flex-col items-center justify-center gap-3 rounded-2xl border border-ink-200 bg-white px-6 py-10 text-center">
        <span className="grid h-14 w-14 place-items-center rounded-full bg-brand-100 text-brand-700">
          <Icon name={PROMOTION_TABS.find((it) => it.type === tab)!.icon} className="h-7 w-7" />
        </span>
        <h2 className="text-lg font-bold">{p.empty[tab]}</h2>
        <p className="max-w-lg text-sm text-ink-600">{p.emptyText}</p>
        {tab !== "all" ? (
          <Button variant="secondary" onClick={() => select("all")}>{p.showAll}</Button>
        ) : null}
      </div>
    </section>
  );
}
