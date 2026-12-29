"use client";

import { ExternalLink, FolderTree, ImageOff, Lock, Save, Send, Star, Trash2 } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useMemo, useState } from "react";
import { PhotoField } from "@/features/product-form/PhotoField";
import { Preview, type ProductFields } from "@/features/product-form/ProductSections";
import { useProductForm } from "@/features/product-form/useProductForm";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useSubmit } from "@/hooks/useSubmit";
import { api as qurylys, ApiError, cardApi, draftApi } from "@/lib/api";
import { validGtin } from "@/lib/catalog";
import { problems as findProblems, leftOverCodes, visibleFields, type Values } from "@/lib/characteristics";
import { detailsText, parseDetails, type DetailsText } from "@/lib/details";
import { format, pick } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
import type { AdminCard, CardDraft, CardDraftData, CardFields, GtinConfirmation, GtinSourceKind, ProductDetails, Unit } from "@/types/api";
import { api, type Page } from "@/features/catalog-admin/lib/api";
import { fmtDate, fmtMoney } from "@/features/catalog-admin/lib/format";
import { useLoad } from "@/features/catalog-admin/lib/hooks";
import type { Brand, CategoryDetail, Country, ProductCard } from "@/features/catalog-admin/lib/types";
import { AttributeValuesForm, formFromValues, toValues, useEffectiveAttributes } from "./attribute-values";
import { CategoryPicker } from "./category-picker";
import { useSettings } from "./settings";
import {
  Badge,
  Button,
  Card,
  ClassBadge,
  Code,
  DemoBadge,
  Empty,
  ErrorBox,
  Field,
  Input,
  KV,
  Notice,
  Select,
  StatusBadge,
  Table,
  Tabs,
  Td,
  Textarea,
} from "./ui";

/*
 * The product editor of KASPIGOODS (components/product-editor.tsx, B3.1): its
 * tabs, order of fields, toolbar, check list, category table and the tabs of a
 * saved product are kept. What it reads and writes is QURYLYS: a new product
 * is saved as a draft (00029) and becomes a card by publication; a card is
 * changed through internal/cards with a reason (templates.CheckProduct, GTIN,
 * N3, details, photos). The server decides; the hints repeat its rules.
 */

type Tab = "general" | "categories" | "attributes" | "media" | "variants" | "identifiers" | "offers" | "sources" | "preview" | "history";

/** new — not saved; draft — saved draft (00029); card — a card for a moderator; view — a card for reading. */
export type EditorMode =
  | { kind: "new" }
  | { kind: "draft"; draft: CardDraft }
  | { kind: "card"; card: AdminCard; view: ProductCard }
  | { kind: "view"; view: ProductCard };

interface Draft extends ProductFields {
  brand_id: number | null;
  gtin: GtinConfirmation;
  noGtin: boolean;
  no_gtin_reason: string;
}

const emptyGtin: GtinConfirmation = { gtin: "", source_kind: "manufacturer", source: "" };

/** The characteristics of a panel card as templates.Values (code → canonical text). */
function valuesOfCard(c: ProductCard): Values {
  const out: Values = {};
  for (const v of c.values) {
    const text =
      v.data_type === "enum" || v.data_type === "multi_enum"
        ? (v.option_code ?? "")
        : v.data_type === "boolean"
          ? v.value_boolean === null
            ? ""
            : String(v.value_boolean)
          : v.data_type === "integer"
            ? (v.value_integer?.toString() ?? "")
            : v.data_type === "decimal"
              ? (v.value_decimal ?? "")
              : (v.value_string ?? "");
    if (!text) continue;
    out[v.attribute_code] = v.data_type === "multi_enum" && out[v.attribute_code] ? `${out[v.attribute_code]},${text}` : text;
  }
  return out;
}

function draftFromMode(m: EditorMode): Draft {
  if (m.kind === "card") {
    const c = m.card;
    return {
      category_id: c.category_id, name_kk: c.name_kk, name_ru: c.name_ru, description_kk: c.description_kk, description_ru: c.description_ru,
      unit: c.unit, characteristics: c.characteristics, details: detailsText(c.details), image_ids: c.image_ids, brand_id: c.brand_id,
      gtin: emptyGtin, noGtin: false, no_gtin_reason: "",
    };
  }
  if (m.kind === "view") {
    const c = m.view;
    const tr = (l: string) => c.translations.find((x) => x.locale === l);
    const x = c.extra_attributes as Record<string, unknown>;
    const n = (k: string) => (typeof x[k] === "number" ? (x[k] as number) : null);
    const details: ProductDetails = {
      manufacturer: c.manufacturer ?? "", country_code: c.country_of_origin, mpn: c.manufacturer_part_number ?? "", model: c.model ?? "",
      net_weight_g: n("net_weight_g"), gross_weight_g: n("gross_weight_g"),
      package_length_mm: n("package_length_mm"), package_width_mm: n("package_width_mm"), package_height_mm: n("package_height_mm"),
    };
    return {
      category_id: c.primary_category.id, name_kk: tr("kk")?.name ?? "", name_ru: tr("ru")?.name ?? "",
      description_kk: tr("kk")?.description ?? "", description_ru: tr("ru")?.description ?? "",
      unit: (typeof x.unit === "string" ? x.unit : "") as Unit | "", characteristics: valuesOfCard(c), details: detailsText(details),
      image_ids: c.media.map((md) => md.id), brand_id: c.brand_id, gtin: emptyGtin, noGtin: false, no_gtin_reason: "",
    };
  }
  const d = m.kind === "draft" ? m.draft.data : null;
  return {
    category_id: d?.category_id || null, name_kk: d?.name_kk ?? "", name_ru: d?.name_ru ?? "", description_kk: d?.description_kk ?? "",
    description_ru: d?.description_ru ?? "", unit: d?.unit ?? "", characteristics: d?.characteristics ?? {}, details: detailsText(d?.details),
    image_ids: m.kind === "draft" ? m.draft.image_ids : [], brand_id: d?.brand_id ?? null,
    gtin: d?.gtin.gtin || d?.gtin.source ? d.gtin : emptyGtin, noGtin: !!d?.no_gtin_reason, no_gtin_reason: d?.no_gtin_reason ?? "",
  };
}

/** Details for the API; a wrong number is the error of its field. */
function detailsOf(t: DetailsText): ProductDetails {
  const d = parseDetails(t);
  if (d.wrong) throw new ApiError(400, `invalid_${d.wrong}`, "");
  return d.value;
}

function toInput(d: Draft, characteristics: Values, unit: string): CardFields {
  return {
    category_id: d.category_id ?? 0, name_kk: d.name_kk, name_ru: d.name_ru, description_kk: d.description_kk, description_ru: d.description_ru,
    brand_id: d.brand_id, unit: unit as CardFields["unit"], characteristics, details: detailsOf(d.details), image_ids: d.image_ids,
  };
}

function toDraftData(d: Draft): CardDraftData {
  const { image_ids: _, ...f } = toInput(d, d.characteristics, d.unit);
  void _;
  return { ...f, gtin: d.noGtin ? emptyGtin : d.gtin, no_gtin_reason: d.noGtin ? d.no_gtin_reason : "" };
}

/** Редактор товара: создание (черновик), черновик, карточка модератора и карточка для просмотра — с вкладками KASPIGOODS. */
export function ProductEditor({ mode, onSaved }: { mode: EditorMode; onSaved?: (message: string) => void }) {
  const router = useRouter();
  const { can } = useSettings();
  const { t, locale } = useI18n();
  const e = t.catalogAdmin.editor;
  const g = e.general;
  const p = t.productForm;
  const a = t.admin.card;
  const card = mode.kind === "card" ? mode.card : null;
  const view = mode.kind === "card" || mode.kind === "view" ? mode.view : null;
  const isNew = mode.kind === "new";
  const [tab, setTab] = useState<Tab>("general");
  const initial = useMemo(() => draftFromMode(mode), [mode]);
  const [draft, setDraft] = useState<Draft>(initial);
  // What the server holds: the draft version and the state last saved there.
  const [draftVersion, setDraftVersion] = useState(mode.kind === "draft" ? mode.draft.version : 0);
  const [baseline, setBaseline] = useState<Draft>(initial);
  const [reason, setReason] = useState("");
  const [uploading, setUploading] = useState(false);
  const [ok, setOk] = useState<string>();
  const [picker, setPicker] = useState<"" | "primary">("");
  const { pending: busy, error: err, fields, run } = useSubmit();

  const brands = useLoad(() => api.get<Page<Brand>>("/brands", { params: { limit: 500 } }).then((r) => r.data.items), []);
  // CA11: the manufacturer is a text; the list suggests the names already used in cards.
  const makers = useLoad(() => api.get<Page<{ name: string }>>("/manufacturers").then((r) => r.data.items), []);
  const countries = useLoad(() => api.get<{ items: Country[] }>("/countries").then((r) => r.data.items), [locale]);
  const category = useLoad(
    () => (draft.category_id ? api.get<CategoryDetail>(`/categories/${draft.category_id}`).then((r) => r.data) : Promise.resolve(null)),
    [draft.category_id, locale],
  );
  const tree = useApiQuery("category-tree", (signal) => qurylys.categoryTree(signal));

  // One category, one template (QURYLYS): the set of characteristics is its active version.
  const catIds = useMemo(() => (draft.category_id ? [draft.category_id] : []), [draft.category_id]);
  const eff = useEffectiveAttributes(catIds);
  const form = useProductForm(draft.category_id, draft.unit, draft.characteristics);
  const variantsCount = 1;

  // Fields shown by their condition (show_if), as the server checks them.
  const shown = useMemo(() => (form.template ? new Set(visibleFields(form.template, draft.characteristics).map((f) => f.code)) : null), [form.template, draft.characteristics]);
  const groups = useMemo(() => (eff.groups && shown ? eff.groups.map((x) => ({ ...x, attrs: x.attrs.filter((at) => shown.has(at.code)) })) : eff.groups), [eff.groups, shown]);
  const idsOf = (codes: string[]) => eff.attrs.filter((at) => codes.includes(at.code)).map((at) => at.id);
  const conditional = idsOf(form.template?.attributes.filter((f) => f.show_if).map((f) => f.code) ?? []);
  const values = useMemo(() => formFromValues(draft.characteristics, eff.attrs), [draft.characteristics, eff.attrs]);
  const wrong = { ...findProblems(form.template, draft.characteristics), ...fields };
  const violations = Object.entries(wrong).flatMap(([code, why]) => {
    const at = eff.attrs.find((x) => x.code === code);
    return at ? [{ attribute_id: at.id, error_code: why, message: p.reasons[why] }] : [];
  });
  const orphanNames = form.leftOverNames?.map((n) => pick(locale, n.name_kk, n.name_ru)) ?? leftOverCodes(form.template, draft.characteristics);

  const write = can("product:write");
  const readOnly = !write || mode.kind === "view" || (card !== null && (card.is_demo || card.conflict));
  // N3: a card with supplier offers keeps its category, unit, brand and filled-in values.
  const linked = card !== null && card.offer_count > 0;
  const locked = linked && card ? idsOf(Object.keys(card.characteristics)) : [];
  const lockedDetail = (k: keyof ProductDetails) => linked && card !== null && !!card.details[k];
  const moved = card !== null && draft.category_id !== card.category_id;
  const changed = JSON.stringify(draft) !== JSON.stringify(baseline);
  const brandName = brands.data?.find((b) => b.id === draft.brand_id)?.name ?? card?.brand ?? null;
  const gtinDigits = draft.gtin.gtin.replace(/[\s-]/g, "");

  // The check list of the card (KASPIGOODS validate_product): what publication will refuse.
  const checks: { code: string; message: string }[] = [];
  const need = (bad: boolean, code: string, message: string) => bad && checks.push({ code, message });
  need(!draft.category_id, "category", g.checks.category);
  need(!!category.data && !category.data.is_leaf, "category_not_leaf", e.notLeaf);
  need(!!draft.category_id && form.ready && !form.template, "no_template", e.noTemplate);
  need(!draft.name_kk.trim(), "name_kk", format(g.checks.missing, { field: g.nameKk }));
  need(!draft.name_ru.trim(), "name_ru", format(g.checks.missing, { field: g.nameRu }));
  need(!draft.description_kk.trim(), "description_kk", format(g.checks.missing, { field: g.descriptionKk }));
  need(!draft.description_ru.trim(), "description_ru", format(g.checks.missing, { field: g.descriptionRu }));
  need(!!form.template && !form.unit, "unit", format(g.checks.missing, { field: g.unit }));
  need(draft.brand_id !== null && !draft.details.manufacturer.trim(), "manufacturer", p.manufacturerHint);
  need(violations.length > 0, "characteristics", format(g.checks.characteristics, { n: violations.length }));
  if (mode.kind === "draft") {
    const gtinOk = draft.noGtin && form.template?.gtin_optional ? !!draft.no_gtin_reason.trim() : validGtin(gtinDigits) && !!draft.gtin.source.trim();
    need(!gtinOk, "gtin", form.template?.gtin_optional ? g.checks.gtinOrReason : g.checks.gtin);
  }

  const toCard = (id: number) => router.push(`/account/catalog-admin/products/${id}?saved=published`);
  const saveDraft = async (): Promise<{ id: number; version: number }> => {
    if (mode.kind !== "draft") return draftApi.create(toDraftData(draft), draft.image_ids);
    const saved = await draftApi.update(mode.draft.id, draftVersion, toDraftData(draft), draft.image_ids);
    setDraftVersion(saved.version);
    setBaseline(draft);
    return saved;
  };
  const save = () =>
    void run(async () => {
      setOk(undefined);
      if (isNew) {
        // A new product is created as a draft (00029), as in KASPIGOODS; the card appears by publication.
        const d = await saveDraft();
        router.replace(`/account/catalog-admin/products/new?draft=${d.id}`);
        return;
      }
      if (mode.kind === "draft") {
        await saveDraft();
        setOk(e.draftSaved);
        return;
      }
      if (!card) return;
      // An older card need not be filled in to correct something else (as the MRX cabinet).
      const same = !moved && JSON.stringify(form.values) === JSON.stringify(card.characteristics);
      const unit = form.unit || (moved ? "" : card.unit);
      await cardApi.update(card.id, card.version, toInput(draft, same ? card.characteristics : form.values, unit), reason);
      setReason("");
      onSaved?.(a.saved);
    });
  const publish = () => {
    if (mode.kind !== "draft" || !window.confirm(e.confirmPublish)) return;
    void run(async () => {
      const version = changed ? (await saveDraft()).version : draftVersion;
      toCard((await draftApi.publish(mode.draft.id, version)).id);
    });
  };
  const remove = () => {
    if (mode.kind !== "draft" || !window.confirm(e.confirmDelete)) return;
    void run(async () => {
      await draftApi.remove(mode.draft.id, draftVersion);
      router.push("/account/catalog-admin/products");
    });
  };

  const canSave = !readOnly && !uploading && !!draft.category_id && !eff.loading && (isNew || changed) && (!card || (!!reason.trim() && form.ready));

  const saved = !isNew;
  const tabs: { id: Tab; label: React.ReactNode }[] = [
    { id: "general", label: e.tabs.general },
    { id: "categories", label: e.tabs.categories },
    { id: "attributes", label: groups ? `${e.tabs.attributes} (${groups.reduce((n, x) => n + x.attrs.length, 0)})` : e.tabs.attributes },
    ...(saved
      ? ([
          { id: "media", label: `${e.tabs.media} (${draft.image_ids.length})` },
          ...(view ? [{ id: "variants", label: `${e.tabs.variants} (${view.variants.length})` }] : []),
          { id: "identifiers", label: view ? `${e.tabs.identifiers} (${view.identifiers.length})` : e.tabs.identifiers },
          ...(view
            ? [
                { id: "offers", label: `${e.tabs.offers} (${view.offers.length})` },
                { id: "sources", label: e.tabs.sources },
              ]
            : []),
        ] as { id: Tab; label: string }[])
      : []),
    { id: "preview", label: e.tabs.preview },
    ...(card ? [{ id: "history" as Tab, label: `${e.tabs.history} (${card.events.length})` }] : []),
  ];
  const set = (patch: Partial<Draft>) => setDraft((d) => ({ ...d, ...patch }));
  const setDetail = (k: keyof DetailsText, v: string) => setDraft((d) => ({ ...d, details: { ...d.details, [k]: v } }));

  return (
    <div className="space-y-3">
      <div className="sticky top-12 z-20 -mx-1 flex flex-wrap items-center gap-2 rounded-md border border-ink-200 bg-white/95 px-3 py-2 shadow-sm backdrop-blur">
        {view ? (
          <>
            <StatusBadge value={view.status} />
            <DemoBadge demo={view.is_demo} />
            <span className="text-xs text-ink-500">{format(e.cardBar, { version: card?.version ?? view.version, date: fmtDate(view.updated_at) })}</span>
          </>
        ) : mode.kind === "draft" ? (
          <>
            <StatusBadge value="draft" />
            <span className="text-xs text-ink-500">{format(e.draftBar, { version: draftVersion, date: fmtDate(mode.draft.updated_at), by: mode.draft.updated_by })}</span>
          </>
        ) : (
          <span className="text-sm text-ink-600">{e.newBar}</span>
        )}
        <div className="ml-auto flex flex-wrap items-center gap-2">
          {!write && <span className="text-xs text-amber-700">{e.noWrite}</span>}
          {saved && changed && <Badge tone="amber">{e.unsaved}</Badge>}
          {card && changed && !readOnly && (
            <Input aria-label={a.reason} placeholder={a.reason} value={reason} onChange={(x) => setReason(x.target.value)} className="w-64" />
          )}
          {saved && changed && !readOnly && (
            <Button size="sm" variant="ghost" onClick={() => setDraft(baseline)}>
              {e.cancel}
            </Button>
          )}
          {mode.kind === "draft" && !readOnly && (
            <Button size="sm" variant="ghost" disabled={busy} onClick={remove}>
              <Trash2 className="h-3.5 w-3.5 text-red-600" /> {e.deleteDraft}
            </Button>
          )}
          {!readOnly && (
            <Button variant={mode.kind === "draft" ? "secondary" : "primary"} loading={busy} disabled={!canSave} onClick={save}>
              <Save className="h-4 w-4" /> {isNew ? e.createDraft : e.save}
            </Button>
          )}
          {mode.kind === "draft" && !readOnly && (
            <Button variant="primary" loading={busy} disabled={uploading || !draft.category_id || !form.ready} onClick={publish}>
              <Send className="h-4 w-4" /> {e.publish}
            </Button>
          )}
        </div>
      </div>
      {err && <ErrorBox error={err} />}
      {ok && !changed && <Notice tone="green">{ok}</Notice>}
      {view?.is_demo && <Notice tone="violet">{a.demo}</Notice>}
      {card?.conflict && <Notice tone="amber">{a.conflict}</Notice>}
      {linked && !readOnly && <Notice tone="amber">{a.linked}</Notice>}
      {!view && <Notice>{e.draftHidden}</Notice>}

      <Card>
        <Tabs tabs={tabs} value={tab} onChange={setTab} />
        <div className="p-4">
          {tab === "general" && (
            <fieldset disabled={readOnly} className="space-y-4">
              {saved && checks.length > 0 && (
                <Notice tone="amber">
                  <div className="mb-1 font-medium">{format(card ? g.checks.titleCard : g.checks.title, { n: checks.length })}</div>
                  <ul className="list-disc pl-5 text-xs">
                    {checks.slice(0, 12).map((v, i) => (
                      <li key={i}>
                        <Code>{v.code}</Code> {v.message}
                      </li>
                    ))}
                  </ul>
                </Notice>
              )}
              <div className="grid gap-3 md:grid-cols-3">
                <Field label={g.nameRu} required className="md:col-span-3">
                  <Input value={draft.name_ru} maxLength={200} onChange={(x) => set({ name_ru: x.target.value })} />
                </Field>
                <Field label={g.nameKk} required className="md:col-span-3">
                  <Input value={draft.name_kk} maxLength={200} onChange={(x) => set({ name_kk: x.target.value })} />
                </Field>
                <Field label={g.category} required className="md:col-span-3" group>
                  <div className="flex flex-wrap items-center gap-2">
                    {category.data ? (
                      <span className="flex flex-wrap items-center gap-2 text-sm">
                        <b>{category.data.name}</b>
                        <span className="text-xs text-ink-500">{category.data.path.map((n) => n.name).join(" / ")}</span>
                        <ClassBadge value={category.data.data_class} />
                        {!category.data.is_leaf && <Badge tone="amber">{g.notLeafBadge}</Badge>}
                        {form.template && <Badge tone="sky">{format(e.template, { code: form.template.code, version: form.template.version })}</Badge>}
                      </span>
                    ) : (
                      <span className="text-sm text-ink-400">{e.notChosen}</span>
                    )}
                    <Button size="sm" disabled={readOnly || linked} onClick={() => setPicker("primary")}>
                      <FolderTree className="h-3.5 w-3.5" /> {draft.category_id ? e.change : e.choose}
                    </Button>
                    {linked && <Lock className="h-3.5 w-3.5 text-ink-400" />}
                  </div>
                </Field>
                <Field label={g.brand}>
                  <Select value={draft.brand_id ?? ""} disabled={linked && card?.brand_id !== null} onChange={(x) => set({ brand_id: x.target.value ? Number(x.target.value) : null })}>
                    <option value="">{e.brandNone}</option>
                    {brands.data?.map((b) => (
                      <option key={b.id} value={b.id}>
                        {b.name}
                        {b.is_demo ? ` (${g.demo})` : ""}
                      </option>
                    ))}
                  </Select>
                </Field>
                <Field label={g.manufacturer} required={draft.brand_id !== null} hint={g.manufacturerHint}>
                  <Input list="ca-makers" value={draft.details.manufacturer} maxLength={200} disabled={lockedDetail("manufacturer")} onChange={(x) => setDetail("manufacturer", x.target.value)} />
                  <datalist id="ca-makers" aria-label={e.manufacturerList}>
                    {makers.data?.map((m) => <option key={m.name} value={m.name} />)}
                  </datalist>
                </Field>
                <Field label={g.country}>
                  <Select value={draft.details.country_code} disabled={lockedDetail("country_code")} onChange={(x) => setDetail("country_code", x.target.value)}>
                    <option value="">{e.countryNone}</option>
                    {countries.data?.map((c) => (
                      <option key={c.code} value={c.code}>
                        {c.name} ({c.code})
                      </option>
                    ))}
                  </Select>
                </Field>
                <Field label={g.model}>
                  <Input value={draft.details.model} maxLength={100} disabled={lockedDetail("model")} onChange={(x) => setDetail("model", x.target.value)} />
                </Field>
                <Field label={g.mpn}>
                  <Input value={draft.details.mpn} maxLength={64} disabled={lockedDetail("mpn")} onChange={(x) => setDetail("mpn", x.target.value)} />
                </Field>
                <Field label={g.sku} hint={g.skuHint}>
                  <Input value={view?.sku ?? ""} placeholder={g.auto} readOnly disabled />
                </Field>
                <Field label={g.slug} hint={g.slugHint}>
                  <Input value={view?.slug ?? ""} placeholder={g.auto} readOnly disabled />
                </Field>
                <Field label={g.status} hint={view ? g.statusHintCard : g.statusHintNew}>
                  <Select value={view?.status ?? "draft"} disabled>
                    <option value={view?.status ?? "draft"}>{(g.statuses as Record<string, string>)[view?.status ?? "draft"] ?? view?.status}</option>
                  </Select>
                </Field>
                <Field label={g.source} group>
                  <div className="flex items-center gap-2 py-1.5 text-sm">
                    <Code>{view?.source ?? "qurylys"}</Code> <DemoBadge demo={view?.is_demo ?? false} />
                  </div>
                </Field>
                <Field label={g.unit} required>
                  <Select value={form.ready ? form.unit : draft.unit} disabled={!form.template || linked} onChange={(x) => set({ unit: x.target.value as Draft["unit"] })}>
                    <option value="">{form.template ? e.unitNone : e.chooseCategoryFirst}</option>
                    {form.template?.units.map((u) => (
                      <option key={u} value={u}>
                        {t.units[u]}
                      </option>
                    ))}
                  </Select>
                </Field>
                <Field label={`${p.netWeight}, ${p.kg}`}>
                  <Input inputMode="decimal" value={draft.details.net_weight_g} disabled={lockedDetail("net_weight_g")} onChange={(x) => setDetail("net_weight_g", x.target.value)} />
                </Field>
                <Field label={`${p.grossWeight}, ${p.kg}`}>
                  <Input inputMode="decimal" value={draft.details.gross_weight_g} disabled={lockedDetail("gross_weight_g")} onChange={(x) => setDetail("gross_weight_g", x.target.value)} />
                </Field>
                <Field label={`${p.size}, ${p.mm}`} hint={p.sizeHint} className="md:col-span-3" group>
                  <div className="flex items-center gap-1">
                    {(["package_length_mm", "package_width_mm", "package_height_mm"] as const).map((k, i) => (
                      <span key={k} className="flex items-center gap-1">
                        {i > 0 && <span className="text-ink-400">×</span>}
                        <Input inputMode="numeric" aria-label={[p.length, p.width, p.height][i]} value={draft.details[k]} disabled={lockedDetail(k)} onChange={(x) => setDetail(k, x.target.value)} />
                      </span>
                    ))}
                  </div>
                </Field>
                <Field label={g.descriptionRu} required className="md:col-span-3">
                  <Textarea rows={4} maxLength={2000} value={draft.description_ru} onChange={(x) => set({ description_ru: x.target.value })} />
                </Field>
                <Field label={g.descriptionKk} required className="md:col-span-3">
                  <Textarea rows={4} maxLength={2000} value={draft.description_kk} onChange={(x) => set({ description_kk: x.target.value })} />
                </Field>
              </div>
              {view && (
                <div className="border-t border-ink-100 pt-3">
                  <KV
                    items={[
                      ["ID", view.id],
                      [g.created, fmtDate(view.created_at)],
                      [g.updated, fmtDate(view.updated_at)],
                      ...(card?.request_id
                        ? [[g.origin, card.request_company ? format(a.fromRequestCompany, { id: card.request_id, company: card.request_company }) : format(a.fromRequest, { id: card.request_id })] as [string, string]]
                        : []),
                      ...(card ? [[a.offers, format(a.offerStats, card.offer_stats)] as [string, string]] : []),
                    ]}
                  />
                </div>
              )}
              {card && <CardBlock card={card} onSaved={onSaved} readOnly={readOnly} />}
            </fieldset>
          )}

          {tab === "categories" && (
            <div className="space-y-4">
              <Notice>{e.categoryText}</Notice>
              <Table head={[g.catName, g.catPath, g.catRole, g.catClass, ""]}>
                {category.data && (
                  <tr>
                    <Td className="font-medium">{category.data.name}</Td>
                    <Td className="text-xs text-ink-500">{category.data.path.map((n) => n.name).join(" / ")}</Td>
                    <Td>
                      <Badge tone="sky">{g.primary}</Badge>
                    </Td>
                    <Td>
                      <ClassBadge value={category.data.data_class} />
                    </Td>
                    <Td>
                      <Button size="sm" disabled={readOnly || linked} onClick={() => setPicker("primary")}>
                        {e.change}
                      </Button>
                    </Td>
                  </tr>
                )}
              </Table>
              {form.template && (
                <KV
                  items={[
                    [e.tabs.attributes, format(e.template, { code: form.template.code, version: form.template.version })],
                    [e.units, form.template.units.map((u) => t.units[u]).join(", ")],
                    ["GTIN", form.template.gtin_optional ? e.gtinAllowed : e.gtinRequired],
                  ]}
                />
              )}
              <Button size="sm" disabled title={g.extraSoon}>
                <FolderTree className="h-3.5 w-3.5" /> {g.addExtra} · {g.soon}
              </Button>
            </div>
          )}

          {tab === "attributes" &&
            (!draft.category_id ? (
              <Empty>{g.chooseCategoryFirst}</Empty>
            ) : (
              <AttributeValuesForm
                groups={groups}
                loading={eff.loading || !form.ready}
                error={eff.error}
                state={values}
                onChange={(st) => set({ characteristics: toValues(st, eff.attrs, draft.characteristics) })}
                variantsCount={variantsCount}
                units={[]}
                violations={violations}
                orphanNames={orphanNames}
                readOnly={readOnly}
                locked={locked}
                conditional={conditional}
              />
            ))}

          {tab === "media" &&
            (readOnly ? (
              view ? <MediaTab card={view} /> : <PhotoList ids={draft.image_ids} />
            ) : (
              <div className="space-y-3">
                <p className="text-xs text-ink-500">{e.photosText}</p>
                <PhotoField value={draft.image_ids} onChange={(image_ids) => set({ image_ids })} onBusy={setUploading} />
              </div>
            ))}
          {tab === "variants" && view && <VariantsTab card={view} />}
          {tab === "identifiers" &&
            (view ? (
              <div className="space-y-4">
                <IdentifiersTab card={view} />
                {card && <CardGtin card={card} readOnly={readOnly} onSaved={onSaved} />}
              </div>
            ) : (
              <fieldset disabled={readOnly} className="space-y-3">
                <KV items={[[g.sku, e.catalogNoAuto], [g.mpn, draft.details.mpn || "—"]]} />
                {form.template?.gtin_optional && (
                  <div className="flex gap-3 text-sm">
                    {[false, true].map((none) => (
                      <label key={String(none)} className="flex items-center gap-1.5">
                        <input type="radio" checked={draft.noGtin === none} onChange={() => set({ noGtin: none })} /> {none ? p.withoutGtin : p.withGtin}
                      </label>
                    ))}
                  </div>
                )}
                {draft.noGtin && form.template?.gtin_optional ? (
                  <Field label={p.noGtinReason} hint={p.noGtinHint} required>
                    <Input value={draft.no_gtin_reason} maxLength={500} onChange={(x) => set({ no_gtin_reason: x.target.value })} />
                  </Field>
                ) : (
                  <GtinFields value={draft.gtin} onChange={(gtin) => set({ gtin })} />
                )}
              </fieldset>
            ))}
          {tab === "offers" && view && <OffersTab card={view} />}
          {tab === "sources" && view && <SourcesTab card={view} />}
          {tab === "preview" &&
            (tree.status === "success" ? (
              <Preview value={draft} nodes={tree.data} form={form} brandName={brandName} gtinText={card?.gtin ?? card?.no_gtin_reason ?? (draft.noGtin ? draft.no_gtin_reason : gtinDigits)} defaultOpen />
            ) : tree.status === "error" ? (
              <ErrorBox error={t.common.errorText} onRetry={tree.retry} />
            ) : (
              <Empty>{t.common.loading}</Empty>
            ))}
          {tab === "history" && card && <History card={card} />}
        </div>
      </Card>

      <CategoryPicker
        open={picker !== ""}
        title={g.category}
        onClose={() => setPicker("")}
        onPick={(n) => {
          set({ category_id: n.id });
          setPicker("");
        }}
      />
    </div>
  );
}

function MediaTab({ card }: { card: ProductCard }) {
  const { t } = useI18n();
  const m = t.catalogAdmin.editor.media;
  if (card.media.length === 0)
    return (
      <Empty>
        <ImageOff className="mx-auto mb-2 h-8 w-8 text-ink-300" />
        {m.none}
      </Empty>
    );
  return (
    <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
      {card.media.map((md) => (
        <Card key={md.id} className="overflow-hidden">
          <div className="flex aspect-square items-center justify-center bg-ink-100">
            {md.source_url && md.media_type === "image" ? (
              // eslint-disable-next-line @next/next/no-img-element
              <img src={md.source_url} alt={md.alt?.ru ?? ""} className="h-full w-full object-contain" />
            ) : (
              <ImageOff className="h-8 w-8 text-ink-300" />
            )}
          </div>
          <div className="space-y-1 p-2 text-xs">
            <div className="flex items-center gap-1">
              {md.is_primary && <Star className="h-3.5 w-3.5 text-amber-500" />} {md.media_type} · {md.width && md.height ? `${md.width}×${md.height}` : m.noSize}
            </div>
            {/* QURYLYS keeps no licence of a photo: the line is shown only when the source has one. */}
            {md.license_type && (
              <div>
                {m.license} {md.license_type} {md.rights_confirmed ? <Badge tone="green">{m.rightsYes}</Badge> : <Badge tone="amber">{m.rightsNo}</Badge>}
              </div>
            )}
            {md.source_url && (
              <a href={md.source_url} target="_blank" rel="noreferrer" className="flex items-center gap-1 truncate text-brand-700 hover:underline">
                <ExternalLink className="h-3 w-3" /> {md.source_url}
              </a>
            )}
            <div>
              <Code>{md.source ?? "—"}</Code>
            </div>
          </div>
        </Card>
      ))}
    </div>
  );
}

function VariantsTab({ card }: { card: ProductCard }) {
  const { t } = useI18n();
  const v = t.catalogAdmin.editor.variants;
  return (
    <div className="space-y-3">
      <Notice>{v.note}</Notice>
      <Table head={[v.sku, v.axes, v.key, v.isDefault, v.status, v.barcodes]}>
        {card.variants.map((x) => (
          <tr key={x.id}>
            <Td className="font-mono text-xs">{x.sku ?? `#${x.id}`}</Td>
            <Td>
              {x.values.length === 0 ? (
                <span className="text-xs text-ink-400">{v.noAxes}</span>
              ) : (
                <div className="flex flex-wrap gap-1">
                  {x.values.map((y) => (
                    <Badge key={`${y.id}-${y.option_id ?? ""}`} tone={y.in_category ? "sky" : "red"}>
                      {y.attribute_name}: {y.display}
                    </Badge>
                  ))}
                </div>
              )}
            </Td>
            <Td className="font-mono text-[10px] text-ink-500">{x.variant_key || "—"}</Td>
            <Td>{x.is_default ? <Badge tone="green">{v.yes}</Badge> : "—"}</Td>
            <Td>
              <StatusBadge value={x.status} />
            </Td>
            <Td className="font-mono text-xs">{x.barcodes.join(", ") || "—"}</Td>
          </tr>
        ))}
      </Table>
    </div>
  );
}

function IdentifiersTab({ card }: { card: ProductCard }) {
  const { t } = useI18n();
  const d = t.catalogAdmin.editor.identifiersTab;
  const scopes: Record<string, string> = d.scopes;
  if (card.identifiers.length === 0) return <Empty>{d.none}</Empty>;
  return (
    <Table head={[d.kind, d.type, d.value, d.scope, d.variant, d.check, d.source]}>
      {card.identifiers.map((i) => (
        <tr key={`${i.kind}-${i.id}`}>
          <Td>{i.kind === "barcode" ? d.barcode : d.identifier}</Td>
          <Td>
            <Code>{i.type}</Code> {i.is_primary && <Badge tone="green">{d.primary}</Badge>}
          </Td>
          <Td className="font-mono text-xs">
            {i.value}
            {i.gtin14 && <div className="text-[10px] text-ink-400">GTIN-14 {i.gtin14}</div>}
          </Td>
          <Td className="text-xs">{scopes[i.scope] ?? (i.scope || "—")}</Td>
          <Td className="font-mono text-xs">{i.variant_sku ?? "—"}</Td>
          <Td>{i.check_digit_valid === undefined || i.check_digit_valid === null ? "—" : i.check_digit_valid ? <Badge tone="green">{d.checkOk}</Badge> : <Badge tone="red">{d.checkBad}</Badge>}</Td>
          <Td>
            <Code>{i.source ?? "—"}</Code>
          </Td>
        </tr>
      ))}
    </Table>
  );
}

/** Public offers only (offers.ListByProduct): public prices; no wholesale, seller codes or drafts. */
function OffersTab({ card }: { card: ProductCard }) {
  const { t } = useI18n();
  const o = t.catalogAdmin.editor.offersTab;
  if (card.offers.length === 0) return <Empty>{o.none}</Empty>;
  return (
    <div className="space-y-2">
      <p className="text-xs text-ink-500">{t.catalogAdmin.editor.offersNote}</p>
      <Table head={[o.seller, o.sellerSku, o.match, o.offer, o.stock, o.prices]}>
        {card.offers.map((x, i) => (
          <tr key={i}>
            <Td>
              {x.seller} <DemoBadge demo={x.source_is_demo} />
              <div className="font-mono text-[10px] text-ink-400">{x.seller_code}</div>
            </Td>
            <Td className="font-mono text-xs">
              {x.seller_sku || "—"}
              {x.seller_title && <div className="font-sans text-[10px] text-ink-500">{x.seller_title}</div>}
            </Td>
            <Td>
              <StatusBadge value={x.match_status} />
              {x.variant_sku && <div className="font-mono text-[10px] text-ink-400">{x.variant_sku}</div>}
            </Td>
            <Td className="text-xs">
              {x.offer_id ? (
                <>
                  <StatusBadge value={x.status} /> {x.condition}
                  {x.warranty_months !== null && <div>{format(o.warranty, { n: x.warranty_months })}</div>}
                </>
              ) : (
                "—"
              )}
            </Td>
            <Td className="tabular-nums">{x.stock_available}</Td>
            <Td>
              {x.prices.length === 0
                ? "—"
                : x.prices.map((pr, j) => (
                    <div key={j} className={pr.is_current ? "" : "text-ink-400 line-through"}>
                      {fmtMoney(Number(pr.amount), pr.currency)} <span className="text-xs text-ink-500">{pr.price_type === "sale" ? o.sale : ""} {pr.city ?? o.allCities}</span>
                    </div>
                  ))}
            </Td>
          </tr>
        ))}
      </Table>
    </div>
  );
}

function SourcesTab({ card }: { card: ProductCard }) {
  const { t } = useI18n();
  const s = t.catalogAdmin.editor.sourcesTab;
  const entities: Record<string, string> = s.entities;
  return (
    <div className="space-y-3">
      {card.is_demo && <Notice tone="violet">{s.demo}</Notice>}
      <Table head={[s.source, s.name, s.kind, s.entity, s.count]} empty={card.sources.length === 0}>
        {card.sources.map((x, i) => (
          <tr key={i}>
            <Td>
              <Code>{x.source}</Code> <DemoBadge demo={x.is_demo} />
            </Td>
            <Td>{x.name}</Td>
            <Td className="text-xs">{x.kind}</Td>
            <Td>{entities[x.entity] ?? x.entity}</Td>
            <Td className="tabular-nums">{x.count}</Td>
          </tr>
        ))}
      </Table>
      {/* The records of a supplier's file (SourceRecords) come with the import of products, stage B5. */}
      <p className="text-xs text-ink-500">{s.records}</p>
    </div>
  );
}

function GtinFields({ value, onChange }: { value: GtinConfirmation; onChange: (g: GtinConfirmation) => void }) {
  const { t, locale } = useI18n();
  const e = t.catalogAdmin.editor;
  const r = t.catalogRequests;
  const digits = value.gtin.replace(/[\s-]/g, "");
  const valid = validGtin(digits);
  const check = useLoad(
    () => (valid ? api.get<{ card: { id: number; name: string; sku: string | null } | null }>("/gtin-check", { params: { gtin: digits } }).then((x) => x.data.card) : Promise.resolve(null)),
    [valid ? digits : "", locale],
  );
  return (
    <div className="grid gap-3 md:grid-cols-3">
      <Field label={r.gtin} hint={r.gtinHint} required>
        <Input inputMode="numeric" maxLength={32} value={value.gtin} onChange={(x) => onChange({ ...value, gtin: x.target.value })} />
      </Field>
      <Field label={r.sourceKind} required>
        <Select value={value.source_kind} onChange={(x) => onChange({ ...value, source_kind: x.target.value as GtinSourceKind })}>
          {(Object.keys(r.sources) as GtinSourceKind[]).map((k) => (
            <option key={k} value={k}>
              {r.sources[k]}
            </option>
          ))}
        </Select>
      </Field>
      <Field label={r.source} required>
        <Input maxLength={500} value={value.source} onChange={(x) => onChange({ ...value, source: x.target.value })} />
      </Field>
      <div className="text-xs md:col-span-3" role="status">
        {digits && !valid ? (
          <span className="text-red-600">{e.gtinInvalid}</span>
        ) : check.data ? (
          <span className="text-amber-700">
            {format(e.gtinCheckCard, { no: check.data.sku ?? `#${check.data.id}`, name: check.data.name })}{" "}
            <Link className="text-brand-700 hover:underline" href={`/account/catalog-admin/products/${check.data.id}`}>
              {e.open}
            </Link>
          </span>
        ) : valid && !check.loading ? (
          <span className="text-ink-500">{e.gtinCheckFree}</span>
        ) : null}
      </div>
    </div>
  );
}

/** GTIN of a saved card: confirmed through cards.ConfirmGTIN with a reason; locked once suppliers offer it. */
function CardGtin({ card: c, readOnly, onSaved }: { card: AdminCard; readOnly: boolean; onSaved?: (message: string) => void }) {
  const { t } = useI18n();
  const a = t.admin.card;
  const r = t.catalogRequests;
  const [gt, setGt] = useState<GtinConfirmation>(emptyGtin);
  const [reason, setReason] = useState("");
  const { pending, error, run } = useSubmit();
  const locked = c.offer_count > 0 && c.gtin !== null;
  return (
    <div className="space-y-3 border-t border-ink-100 pt-3">
      <KV
        items={[
          [a.gtinCurrent, c.gtin ? <Code key="g">{c.gtin}</Code> : c.no_gtin_reason ? format(t.productForm.noGtinCard, { reason: c.no_gtin_reason }) : a.gtinNone],
          [a.gtinSource, c.gtin_source_kind ? `${r.sources[c.gtin_source_kind]}: ${c.gtin_source ?? ""}` : "—"],
        ]}
      />
      {readOnly ? null : locked ? (
        <Notice tone="amber">{a.gtinLocked}</Notice>
      ) : (
        <div className="space-y-3 rounded-md border border-ink-200 p-3">
          <div className="text-sm font-medium">{c.gtin ? a.gtinNew : a.gtinConfirm}</div>
          <GtinFields value={gt} onChange={setGt} />
          <Field label={a.reason} hint={a.reasonHint}>
            <Input value={reason} maxLength={2000} onChange={(x) => setReason(x.target.value)} />
          </Field>
          {error && <ErrorBox error={error} />}
          <Button
            variant="primary"
            loading={pending}
            disabled={!gt.gtin.trim() || !gt.source.trim()}
            onClick={() => void run(() => cardApi.confirmGtin(c.id, c.version, { ...gt, gtin: gt.gtin.replace(/[\s-]/g, "") }, reason)).then((ok) => ok && onSaved?.(a.saved))}
          >
            {a.gtinConfirm}
          </Button>
        </div>
      )}
    </div>
  );
}

/** The block of a card (cards.SetBlocked, with a reason) — the QURYLYS change of status. */
function CardBlock({ card: c, readOnly, onSaved }: { card: AdminCard; readOnly: boolean; onSaved?: (message: string) => void }) {
  const { t } = useI18n();
  const a = t.admin.card;
  const [reason, setReason] = useState("");
  const { pending, error, run } = useSubmit();
  return (
    <div className="space-y-3 border-t border-ink-100 pt-3">
      {c.blocked && c.blocked_at && <Notice tone="amber">{format(a.blockedSince, { date: fmtDate(c.blocked_at), reason: c.block_reason ?? "" })}</Notice>}
      {!readOnly && (
        <div className="flex flex-wrap items-end gap-2">
          <Field label={`${a.blockTitle}: ${t.catalogAdmin.editor.blockReason}`} hint={a.blockText} className="min-w-72 flex-1">
            <Input value={reason} maxLength={2000} onChange={(x) => setReason(x.target.value)} />
          </Field>
          <Button
            variant={c.blocked ? "secondary" : "danger"}
            loading={pending}
            disabled={!c.blocked && !reason.trim()}
            onClick={() => void run(() => (c.blocked ? cardApi.unblock(c.id, c.version, reason) : cardApi.block(c.id, c.version, reason))).then((ok) => ok && onSaved?.(a.saved))}
          >
            {c.blocked ? a.unblock : a.block}
          </Button>
        </div>
      )}
      {error && <ErrorBox error={error} />}
    </div>
  );
}

function PhotoList({ ids }: { ids: number[] }) {
  const { t } = useI18n();
  if (ids.length === 0) return <Empty>{t.productForm.notSet}</Empty>;
  return (
    <div className="flex flex-wrap gap-2">
      {ids.map((id) => (
        // eslint-disable-next-line @next/next/no-img-element
        <img key={id} src={`${process.env.NEXT_PUBLIC_API_BASE_URL || "/api/v1"}/product-images/${id}?size=thumb`} alt="" className="h-28 w-28 rounded border border-ink-200 bg-white object-contain" />
      ))}
    </div>
  );
}

function History({ card }: { card: AdminCard }) {
  const { t } = useI18n();
  const e = t.catalogAdmin.editor;
  const actions: Record<string, string> = t.admin.card.actions;
  if (card.events.length === 0) return <Empty>{e.historyNone}</Empty>;
  return (
    <Table head={[e.when, e.what, e.who]}>
      {card.events.map((ev) => (
        <tr key={ev.id}>
          <Td className="whitespace-nowrap text-xs text-ink-500">{fmtDate(ev.created_at)}</Td>
          <Td>{actions[ev.action] ?? ev.action}</Td>
          <Td className="text-xs">
            {ev.actor}
            {ev.comment && <div className="text-ink-500">{ev.comment}</div>}
          </Td>
        </tr>
      ))}
    </Table>
  );
}
