"use client";

import { Ban, CheckCircle2, Pencil } from "lucide-react";
import Link from "next/link";
import { useParams } from "next/navigation";
import { useState } from "react";
import { AttributeFormModal } from "@/features/catalog-admin/components/attribute-form";
import { OptionsEditor } from "@/features/catalog-admin/components/options-editor";
import { useSettings } from "@/features/catalog-admin/components/settings";
import { useCrumbs } from "@/features/catalog-admin/components/shell";
import { Badge, Button, Card, CardHeader, ClassBadge, Code, DemoBadge, Empty, ErrorBox, KV, Notice, PageHeader, Spinner, StatusBadge, Table, Td } from "@/features/catalog-admin/components/ui";
import { api, errorDetail, errorMessage } from "@/features/catalog-admin/lib/api";
import { dataTypeLabels, label, methodLabels, optionsPolicyLabels } from "@/features/catalog-admin/lib/format";
import { useLoad } from "@/features/catalog-admin/lib/hooks";
import type { AttributeDetail, Binding } from "@/features/catalog-admin/lib/types";

export default function AttributePage() {
  const { id } = useParams<{ id: string }>();
  const { lang, can } = useSettings();
  const a = useLoad(() => api.get<AttributeDetail>(`/attributes/${id}`).then((r) => r.data), [id, lang]);
  const b = useLoad(() => api.get<{ items: Binding[] }>(`/attributes/${id}/categories`).then((r) => r.data.items), [id, lang]);
  const [edit, setEdit] = useState(false);
  const [busy, setBusy] = useState("");
  const [err, setErr] = useState<{ msg: string; detail?: string }>();
  useCrumbs(a.data ? [{ label: a.data.name }] : []);
  const d = a.data;
  const write = can("catalog:write");

  const setStatus = async (status: string) => {
    setBusy(status);
    setErr(undefined);
    try {
      await api.post(`/admin/attributes/${id}/status`, { status });
      a.reload();
    } catch (e) {
      setErr({ msg: errorMessage(e), detail: errorDetail(e) });
    } finally {
      setBusy("");
    }
  };

  if (a.error) return <ErrorBox error={a.error} onRetry={a.reload} />;
  if (!d) return <Spinner />;
  const enumType = d.data_type === "enum" || d.data_type === "multi_enum";

  return (
    <div className="space-y-4">
      <PageHeader
        title={d.name}
        sub={<Code>{d.code}</Code>}
        actions={
          <>
            <Button disabled={!write} onClick={() => setEdit(true)}>
              <Pencil className="h-4 w-4" /> Изменить
            </Button>
            {d.status !== "confirmed" && (
              <Button variant="success" disabled={!write || d.data_class === "demo"} loading={busy === "confirmed"} onClick={() => setStatus("confirmed")}>
                <CheckCircle2 className="h-4 w-4" /> Подтвердить
              </Button>
            )}
            {d.status !== "deprecated" && (
              <Button variant="danger" disabled={!write} loading={busy === "deprecated"} onClick={() => setStatus("deprecated")}>
                <Ban className="h-4 w-4" /> Устарела
              </Button>
            )}
          </>
        }
      />
      {err && <ErrorBox error={err.msg} detail={err.detail} />}
      {d.data_class === "demo" && <Notice tone="violet">Демонстрационная характеристика.</Notice>}
      {d.name_is_code && <Notice tone="amber">У характеристики нет названия, показан код. Источник не передал названия — задайте их вручную.</Notice>}

      <div className="grid gap-4 xl:grid-cols-2">
        <Card>
          <CardHeader title="Основное" />
          <div className="p-4">
            <KV
              items={[
                ["ID", d.id],
                ["Тип данных", `${label(dataTypeLabels, d.data_type)} (${d.data_type})`],
                ["Единица", d.unit ?? "—"],
                ["Допустимые значения", enumType ? `${label(optionsPolicyLabels, d.options_policy)}, ${d.options_count}` : "—"],
                ["Множественность", d.data_type === "multi_enum" ? "несколько значений" : "задаётся привязкой к категории"],
                ["Статус", <StatusBadge key="v" value={d.status} />],
                ["Класс данных", <ClassBadge key="v" value={d.data_class} />],
                ["Источник", <Code key="v">{d.source}</Code>],
                ["Привязана к категориям", d.bound_categories],
              ]}
            />
          </div>
        </Card>
        <Card>
          <CardHeader title="Названия" />
          <Table head={["Язык", "Название", "Метод", "Проверка"]}>
            {["kk", "ru"].map((l) => {
              const t = d.translations.find((x) => x.locale === l);
              return (
                <tr key={l}>
                  <Td className="uppercase text-ink-500">{l}</Td>
                  <Td>{t?.name ?? <span className="text-red-600">нет перевода</span>}</Td>
                  <Td className="text-xs">
                    {t ? label(methodLabels, t.translation_method) : "—"}
                    {t?.translation_provider && <div className="text-[10px] text-ink-400">{t.translation_provider}</div>}
                  </Td>
                  <Td>{t && <StatusBadge value={t.review_status} />}</Td>
                </tr>
              );
            })}
          </Table>
          {d.synonyms.length > 0 && (
            <div className="border-t border-ink-100 p-3 text-sm">
              <span className="text-xs font-medium text-ink-500">Синонимы: </span>
              {d.synonyms.map((s) => (
                <span key={s.id} className="mr-1 inline-block">
                  <Badge>
                    {s.locale}: {s.term} ({s.source})
                  </Badge>
                </span>
              ))}
            </div>
          )}
        </Card>
      </div>

      {enumType && (
        <Card>
          <CardHeader title="Допустимые значения" />
          <OptionsEditor attributeId={d.id} options={d.options} policy={d.options_policy} onChanged={a.reload} />
        </Card>
      )}

      <Card>
        <CardHeader title={`Привязанные категории (${b.data?.length ?? "…"})`} sub="Привязка действует и на дочерние категории, если не отключено наследование" />
        <ErrorBox error={b.error} />
        {b.data && b.data.length === 0 && <Empty>Характеристика не привязана ни к одной категории</Empty>}
        {b.data && b.data.length > 0 && (
          <Table head={["Категория", "Группа", "Флаги", "Действует в", "Товаров со значениями", "Статус", "Источник"]}>
            {b.data.map((x) => (
              <tr key={x.id}>
                <Td>
                  <Link href={`/account/catalog-admin/categories?id=${x.category_id}`} className="text-brand-700 hover:underline">
                    {x.category_name}
                  </Link>
                  <div className="text-[10px] text-ink-400">{x.category_path}</div>
                </Td>
                <Td className="text-xs">{x.group ?? "—"}</Td>
                <Td>
                  <div className="flex flex-wrap gap-1">
                    {x.is_required ? <Badge tone="red">обязательная</Badge> : <Badge>необязательная</Badge>}
                    {x.is_filterable && <Badge tone="sky">фильтр</Badge>}
                    {x.is_multiple && <Badge tone="sky">множественная</Badge>}
                    {x.is_variant && <Badge tone="violet">ось варианта</Badge>}
                    {x.is_excluded && <Badge tone="red">исключена</Badge>}
                    {!x.applies_to_descendants && <Badge>только эта категория</Badge>}
                  </div>
                </Td>
                <Td className="tabular-nums">{x.effective_in_categories}</Td>
                <Td className="tabular-nums">{x.products_with_values}</Td>
                <Td>
                  <StatusBadge value={x.status} />
                </Td>
                <Td>
                  <Code>{x.source}</Code> <DemoBadge demo={x.is_demo} />
                </Td>
              </tr>
            ))}
          </Table>
        )}
      </Card>

      {d.mappings.length > 0 && (
        <Card>
          <CardHeader title="Сопоставления с характеристиками источников" />
          <Table head={["Источник", "Внешний код", "Внешний тип", "Статус", "Метод", "Уверенность"]}>
            {d.mappings.map((m) => (
              <tr key={m.id}>
                <Td>
                  <Code>{m.source}</Code>
                </Td>
                <Td className="font-mono text-xs">{m.external_code}</Td>
                <Td className="text-xs">{m.external_type}</Td>
                <Td>
                  <StatusBadge value={m.status} />
                </Td>
                <Td className="text-xs">{m.match_method}</Td>
                <Td className="tabular-nums">{m.confidence ?? "—"}</Td>
              </tr>
            ))}
          </Table>
        </Card>
      )}

      {edit && (
        <AttributeFormModal
          attr={d}
          onClose={() => setEdit(false)}
          onSaved={() => {
            setEdit(false);
            a.reload();
          }}
        />
      )}
    </div>
  );
}
