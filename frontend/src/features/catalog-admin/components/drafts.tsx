"use client";

import Link from "next/link";
import { useApiQuery } from "@/hooks/useApiQuery";
import { draftApi } from "@/lib/api";
import { pick } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import { fmtDate } from "@/features/catalog-admin/lib/format";
import { Card, CardHeader, ErrorBox, Spinner, Table, Td } from "./ui";

/** Drafts of new cards (00029), for holders of catalog.moderate; the newest first. */
export function DraftList() {
  const { t, locale } = useI18n();
  const e = t.catalogAdmin.editor;
  const list = useApiQuery("card-drafts", (signal) => draftApi.list(signal));
  return (
    <Card className="mb-3" id="drafts">
      <CardHeader title={`${e.drafts}${list.data ? ` (${list.data.items.length})` : ""}`} />
      {list.status === "error" ? (
        <ErrorBox error={t.common.errorText} onRetry={list.retry} />
      ) : !list.data ? (
        <Spinner />
      ) : list.data.items.length === 0 ? (
        <p className="px-4 py-3 text-sm text-ink-500">{e.draftsEmpty}</p>
      ) : (
        <Table head={[e.draftName, e.draftCategory, e.draftPhotos, e.draftUpdated, ""]}>
          {list.data.items.map((d) => (
            <tr key={d.id}>
              <Td className="font-medium">{d.name || t.catalogRequests.unnamed}</Td>
              <Td className="text-xs">{d.category_kk || d.category_ru ? pick(locale, d.category_kk ?? "", d.category_ru ?? "") : "—"}</Td>
              <Td className="tabular-nums">{d.photo_count}</Td>
              <Td className="whitespace-nowrap text-xs text-ink-500">
                {fmtDate(d.updated_at)} · {d.updated_by}
              </Td>
              <Td>
                <Link className="text-brand-700 hover:underline" href={`/account/catalog-admin/products/new?draft=${d.id}`}>
                  {e.open}
                </Link>
              </Td>
            </tr>
          ))}
        </Table>
      )}
    </Card>
  );
}
