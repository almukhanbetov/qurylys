"use client";

import { useParams } from "next/navigation";
import { useEffect, useState } from "react";
import { ProductEditor } from "@/features/catalog-admin/components/product-editor";
import { useSettings } from "@/features/catalog-admin/components/settings";
import { useCrumbs } from "@/features/catalog-admin/components/shell";
import { Code, ErrorBox, Notice, PageHeader, Spinner } from "@/features/catalog-admin/components/ui";
import { api } from "@/features/catalog-admin/lib/api";
import { useLoad } from "@/features/catalog-admin/lib/hooks";
import type { ProductCard } from "@/features/catalog-admin/lib/types";
import { useApiQuery } from "@/hooks/useApiQuery";
import { cardApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";

/**
 * The card page of KASPIGOODS (app/admin/products/[id]): the panel card and the
 * editor. A moderator (catalog.moderate) also gets the card of internal/cards,
 * which the editor saves; anyone else sees the same editor for reading.
 */
export default function ProductPage() {
  const { id } = useParams<{ id: string }>();
  const { lang, can } = useSettings();
  const { t } = useI18n();
  const e = t.catalogAdmin.editor;
  const card = useLoad(() => api.get<ProductCard>(`/admin/products/${id}`).then((r) => r.data), [id, lang]);
  const write = can("product:write");
  const admin = useApiQuery(`admin-card:${id}:${write}`, (signal) => (write ? cardApi.get(Number(id), signal) : Promise.resolve(null)));
  const [flash, setFlash] = useState<string>();
  useEffect(() => {
    const p = new URLSearchParams(window.location.search);
    // eslint-disable-next-line react-hooks/set-state-in-effect -- the message of the page that published the card
    if (p.get("saved")) setFlash(e.published);
    if (p.has("saved")) window.history.replaceState(null, "", `/account/catalog-admin/products/${id}`);
  }, [id, e.published]);
  useCrumbs(card.data ? [{ label: card.data.name ?? card.data.slug }] : [{ label: `#${id}` }]);

  if (card.error) return <ErrorBox error={card.error} onRetry={card.reload} />;
  if (admin.status === "error") return <ErrorBox error={t.common.errorText} onRetry={admin.retry} />;
  if (!card.data || (admin.status === "loading" && !admin.data)) return <Spinner />;
  const c = card.data;
  const reload = (message: string) => {
    setFlash(message);
    card.reload();
    admin.retry();
  };
  return (
    <div>
      <PageHeader
        title={c.name ?? c.slug}
        sub={
          <span>
            ID {c.id} · <Code>{c.sku ?? c.slug}</Code> · {c.primary_category.path}
          </span>
        }
      />
      {flash && (
        <div className="mb-3">
          <Notice tone="green">{flash}</Notice>
        </div>
      )}
      {admin.data ? (
        <ProductEditor key={`${admin.data.id}:${admin.data.version}`} mode={{ kind: "card", card: admin.data, view: c }} onSaved={reload} />
      ) : (
        <ProductEditor key={`${c.id}:${c.version}`} mode={{ kind: "view", view: c }} />
      )}
    </div>
  );
}
