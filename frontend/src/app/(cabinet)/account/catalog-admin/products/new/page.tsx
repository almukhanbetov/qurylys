"use client";

import { useSearchParams } from "next/navigation";
import { Suspense } from "react";
import { ProductEditor } from "@/features/catalog-admin/components/product-editor";
import { useCrumbs } from "@/features/catalog-admin/components/shell";
import { ErrorBox, PageHeader, Spinner } from "@/features/catalog-admin/components/ui";
import { useApiQuery } from "@/hooks/useApiQuery";
import { draftApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";

/** A new card, or the draft ?draft=ID of one (00029). */
function NewProduct() {
  const { t } = useI18n();
  const e = t.catalogAdmin.editor;
  const id = Number(useSearchParams().get("draft")) || 0;
  const draft = useApiQuery(`card-draft:${id}`, (signal) => (id ? draftApi.get(id, signal) : Promise.resolve(null)));
  useCrumbs([{ label: id ? e.draftTitle : e.newTitle }]);
  if (draft.status === "error") return <ErrorBox error={t.common.errorText} onRetry={draft.retry} />;
  if (draft.status === "loading" && !draft.data) return <Spinner />;
  const d = draft.data;
  return (
    <div>
      <PageHeader title={d ? d.name || t.catalogRequests.unnamed : e.newTitle} sub={e.newSub} />
      {d ? (
        <ProductEditor key={`${d.id}:${d.version}`} mode={{ kind: "draft", draft: d }} />
      ) : (
        <ProductEditor key="new" mode={{ kind: "new" }} />
      )}
    </div>
  );
}

export default function NewProductPage() {
  return (
    <Suspense fallback={<Spinner />}>
      <NewProduct />
    </Suspense>
  );
}
