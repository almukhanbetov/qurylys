"use client";

import { useEffect, useMemo, useRef, useState } from "react";
import { api, brandApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format, pick } from "@/lib/i18n";
import { useApiQuery } from "@/hooks/useApiQuery";
import { useSubmit } from "@/hooks/useSubmit";
import { BRAND_LOGO_MAX_BYTES, BRAND_LOGO_TYPES, type Brand, type BrandInput, type LegacyBrandText } from "@/types/api";
import { Badge } from "@/components/ui/Badge";
import { Button } from "@/components/ui/Button";
import { Dialog } from "@/components/ui/Dialog";
import { Alert, Card, Field } from "@/components/ui/Field";
import { EmptyState } from "@/components/ui/StateMessage";
import { Pagination } from "@/features/catalog/Pagination";
import { QueryState } from "@/features/account/QueryState";
import { controlClass, flattenCategories } from "@/features/catalog-requests/parts";
import { BrandPicker } from "./BrandPicker";
import { SearchBar, Select } from "./parts";

export function BrandsView() {
  const { t } = useI18n();
  const a = t.admin;
  const [q, setQ] = useState("");
  const [page, setPage] = useState(1);
  const result = useApiQuery(`admin-brands:${q}:${page}`, (signal) => brandApi.list(q, page, signal));
  const legacy = useApiQuery("admin-brands-legacy", (signal) => brandApi.unlinked("", signal));
  // null: closed; "new": creating; a brand: editing it.
  const [dialog, setDialog] = useState<Brand | "new" | null>(null);
  const refresh = () => {
    result.retry();
    legacy.retry();
  };

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 className="text-2xl font-bold">{a.sections.brands}</h1>
        <Button onClick={() => setDialog("new")}>{a.brands.add}</Button>
      </div>
      <p className="text-sm text-ink-600">{a.brands.text}</p>
      <SearchBar
        label={a.brands.searchLabel}
        initial={q}
        onSearch={(v) => {
          setQ(v);
          setPage(1);
        }}
      />
      <QueryState result={result}>
        {(data) =>
          data.items.length === 0 ? (
            <EmptyState title={a.brands.empty} />
          ) : (
            <>
              <p className="text-sm text-ink-500">{format(a.total, { count: data.total })}</p>
              <ul className="divide-y divide-ink-100 rounded-2xl border border-ink-200 bg-white">
                {data.items.map((b) => (
                  <BrandRow key={`${b.id}:${b.version}`} brand={b} onEdit={() => setDialog(b)} />
                ))}
              </ul>
              <Pagination page={data.page} totalPages={data.total_pages} onChange={setPage} />
            </>
          )
        }
      </QueryState>
      <Card title={a.brands.legacy}>
        <p className="mb-4 text-sm text-ink-600">{a.brands.legacyText}</p>
        <QueryState result={legacy}>
          {(items) =>
            items.length === 0 ? (
              <p className="text-sm text-ink-500">{a.brands.legacyEmpty}</p>
            ) : (
              <ul className="divide-y divide-ink-100">
                {items.map((l) => (
                  <LegacyRow key={l.text} item={l} onChanged={refresh} />
                ))}
              </ul>
            )
          }
        </QueryState>
      </Card>
      {dialog ? (
        <BrandDialog
          brand={dialog === "new" ? null : dialog}
          onClose={() => setDialog(null)}
          onSaved={() => {
            setDialog(null);
            refresh();
          }}
          onChanged={refresh}
        />
      ) : null}
    </div>
  );
}

function Logo({ src, name, size }: { src: string | null; name: string; size: "sm" | "lg" }) {
  const box = size === "sm" ? "size-12" : "size-32";
  if (!src) {
    return (
      <span aria-hidden className={`${box} flex shrink-0 items-center justify-center rounded-xl bg-ink-100 text-lg font-bold text-ink-500`}>
        {name.trim().charAt(0).toUpperCase()}
      </span>
    );
  }
  return (
    // The logo is served only to administrators with the session cookie, or is a local blob:
    // next/image would fetch it through the optimizer without the cookie.
    // eslint-disable-next-line @next/next/no-img-element
    <img src={src} alt="" className={`${box} shrink-0 rounded-xl border border-ink-100 bg-white object-contain`} />
  );
}

function BrandRow({ brand: b, onEdit }: { brand: Brand; onEdit: () => void }) {
  const { t, locale } = useI18n();
  const a = t.admin;
  const category = b.category_id ? pick(locale, b.category_kk, b.category_ru) : "";
  const meta = [category, b.country].filter(Boolean).join(" · ");
  return (
    <li className="flex flex-wrap items-center gap-3 p-3">
      <Logo src={b.logo ? brandApi.logoUrl(b.id, b.logo.sha256) : null} name={b.name} size="sm" />
      <div className="min-w-0 flex-1 basis-48">
        <p className="font-semibold wrap-anywhere">{b.name}</p>
        {meta ? <p className="text-sm text-ink-600 wrap-anywhere">{meta}</p> : null}
        <p className="text-xs text-ink-500">{format(a.brands.products, { count: b.product_count })}</p>
      </div>
      <Badge tone={b.is_published ? "brand" : "muted"}>{b.is_published ? a.brands.published : a.brands.hidden}</Badge>
      <Button variant="secondary" onClick={onEdit}>{a.brands.edit}</Button>
    </li>
  );
}

type Form = {
  name: string;
  category: string;
  country: string;
  distributor: string;
  aliases: string;
  certificates: string;
  published: boolean;
};

const lines = (s: string) => s.split("\n").map((x) => x.trim()).filter(Boolean);

function formOf(b: Brand | null): Form {
  return {
    name: b?.name ?? "",
    category: b?.category_id ? String(b.category_id) : "",
    country: b?.country ?? "",
    distributor: b?.official_distributor ?? "",
    aliases: (b?.aliases ?? []).join("\n"),
    certificates: (b?.certificates ?? []).join("\n"),
    published: b?.is_published ?? true,
  };
}

function inputOf(f: Form): BrandInput {
  return {
    name: f.name,
    category_id: f.category ? Number(f.category) : null,
    country: f.country,
    official_distributor: f.distributor,
    aliases: lines(f.aliases),
    certificates: lines(f.certificates),
    is_published: f.published,
  };
}

/**
 * Create or edit a brand. The logo goes in its own request (multipart); every
 * request carries the version it read, so a parallel edit gives brand_conflict.
 */
function BrandDialog({
  brand,
  onClose,
  onSaved,
  onChanged,
}: {
  brand: Brand | null;
  onClose: () => void;
  onSaved: () => void;
  onChanged: () => void;
}) {
  const { t, locale } = useI18n();
  const a = t.admin;
  const tree = useApiQuery("category-tree", (signal) => api.categoryTree(signal));
  const categories = useMemo(() => (tree.data ? flattenCategories(tree.data, locale) : []), [tree.data, locale]);
  const [f, setF] = useState<Form>(() => formOf(brand));
  const set = (patch: Partial<Form>) => setF((x) => ({ ...x, ...patch }));
  // The brand as saved so far: a created brand stays, if its logo then fails, and is edited on retry.
  const saved = useRef<{ id: number; version: number; logo: boolean } | null>(
    brand ? { id: brand.id, version: brand.version, logo: brand.logo !== null } : null,
  );
  // A chosen file and its local preview URL, released when replaced or closed.
  const [picked, setPicked] = useState<{ file: File; url: string } | null>(null);
  const file = picked?.file ?? null;
  const setFile = (f: File | null) => setPicked(f ? { file: f, url: URL.createObjectURL(f) } : null);
  const [dropLogo, setDropLogo] = useState(false);
  const [fileError, setFileError] = useState<string | null>(null);
  const fileInput = useRef<HTMLInputElement>(null);
  const { pending, error, run } = useSubmit();

  useEffect(() => {
    if (!picked) return;
    return () => URL.revokeObjectURL(picked.url);
  }, [picked]);

  const current = brand?.logo ? brandApi.logoUrl(brand.id, brand.logo.sha256) : null;
  const shown = picked ? picked.url : dropLogo ? null : current;

  function choose(picked: File | undefined) {
    setFileError(null);
    if (!picked) return;
    if (!(BRAND_LOGO_TYPES as readonly string[]).includes(picked.type)) {
      setFileError(a.brands.logoType);
    } else if (picked.size > BRAND_LOGO_MAX_BYTES) {
      setFileError(a.brands.logoSize);
    } else {
      setFile(picked);
      setDropLogo(false);
    }
    if (fileInput.current) fileInput.current.value = "";
  }

  function save() {
    void run(async () => {
      const input = inputOf(f);
      let s = saved.current;
      if (!s) {
        const created = await brandApi.create(input);
        s = saved.current = { id: created.id, version: 1, logo: false };
        onChanged();
      } else {
        // Fields first: a refused field leaves the logo untouched.
        s.version = (await brandApi.update(s.id, s.version, input)).version;
      }
      if (file) {
        s.version = (await brandApi.uploadLogo(s.id, s.version, file)).version;
        s.logo = true;
        setFile(null);
      } else if (dropLogo && s.logo) {
        s.version = (await brandApi.removeLogo(s.id, s.version)).version;
        s.logo = false;
        setDropLogo(false);
      }
    }).then((ok) => ok && onSaved());
  }

  function remove() {
    if (!brand || !window.confirm(format(a.brands.confirmDelete, { name: brand.name }))) return;
    void run(() => brandApi.remove(brand.id, saved.current?.version ?? brand.version)).then((ok) => ok && onSaved());
  }

  const textarea = `${controlClass} min-h-24 py-2`;
  const hasLogo = file !== null || (!dropLogo && current !== null);

  return (
    <Dialog
      title={brand ? format(a.brands.editTitle, { name: brand.name }) : a.brands.add}
      closeLabel={a.brands.close}
      onClose={onClose}
      footer={
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            {brand && brand.product_count === 0 ? (
              <Button variant="ghost" disabled={pending} className="text-red-700 hover:bg-red-50" onClick={remove}>
                {a.brands.deleteBrand}
              </Button>
            ) : null}
          </div>
          <div className="flex flex-wrap gap-2">
            <Button variant="secondary" disabled={pending} onClick={onClose}>{a.cancel}</Button>
            <Button type="submit" form="brand-form" disabled={pending}>{a.save}</Button>
          </div>
        </div>
      }
    >
      <form
        id="brand-form"
        className="grid gap-4 md:grid-cols-2"
        onSubmit={(e) => {
          e.preventDefault();
          save();
        }}
      >
        <div className="space-y-4">
          <Field label={a.brands.name} value={f.name} maxLength={100} required autoFocus onChange={(e) => set({ name: e.target.value })} />
          <Select label={a.brands.category} value={f.category} onChange={(v) => set({ category: v })} disabled={!tree.data}>
            <option value="">{a.brands.categoryNone}</option>
            {/* Keep a category that the tree no longer lists, so saving does not drop it silently. */}
            {f.category && brand?.category_id && !categories.some((c) => String(c.id) === f.category) ? (
              <option value={f.category}>{pick(locale, brand.category_kk, brand.category_ru)}</option>
            ) : null}
            {categories.map((c) => (
              <option key={c.id} value={c.id}>{c.label}</option>
            ))}
          </Select>
          <Field label={a.brands.country} value={f.country} maxLength={100} onChange={(e) => set({ country: e.target.value })} />
          <Field label={a.brands.distributor} value={f.distributor} maxLength={200} onChange={(e) => set({ distributor: e.target.value })} />
          <Select label={a.brands.status} value={f.published ? "published" : "hidden"} onChange={(v) => set({ published: v === "published" })}>
            <option value="published">{a.brands.published}</option>
            <option value="hidden">{a.brands.hidden}</option>
          </Select>
          <p className="-mt-2 text-xs text-ink-500">{a.brands.statusHint}</p>
        </div>
        <div className="space-y-4">
          <div>
            <p className="text-sm font-medium text-ink-900">{a.brands.logo}</p>
            <div className="mt-1 flex flex-wrap items-start gap-3">
              <Logo src={shown} name={f.name || "?"} size="lg" />
              <div className="min-w-0 flex-1 basis-40 space-y-2">
                <p className="text-sm text-ink-600">
                  {file ? a.brands.logoNew : dropLogo ? a.brands.logoWillRemove : current ? null : a.brands.logoNone}
                </p>
                <input
                  ref={fileInput}
                  type="file"
                  accept={BRAND_LOGO_TYPES.join(",")}
                  className="sr-only"
                  tabIndex={-1}
                  onChange={(e) => choose(e.target.files?.[0])}
                />
                <div className="flex flex-wrap gap-2">
                  <Button type="button" variant="secondary" disabled={pending} onClick={() => fileInput.current?.click()}>
                    {hasLogo ? a.brands.logoReplace : a.brands.logoChoose}
                  </Button>
                  {hasLogo ? (
                    <Button
                      type="button"
                      variant="ghost"
                      disabled={pending}
                      onClick={() => {
                        setFile(null);
                        setDropLogo(current !== null);
                      }}
                    >
                      {a.brands.logoRemove}
                    </Button>
                  ) : dropLogo ? (
                    <Button type="button" variant="ghost" disabled={pending} onClick={() => setDropLogo(false)}>{a.brands.logoKeep}</Button>
                  ) : null}
                </div>
                <p className="text-xs text-ink-500">{a.brands.logoHint}</p>
                {fileError ? <Alert>{fileError}</Alert> : null}
              </div>
            </div>
          </div>
          <label className="block text-sm font-medium text-ink-900">
            {a.brands.aliases}
            <textarea value={f.aliases} rows={3} className={textarea} onChange={(e) => set({ aliases: e.target.value })} />
            <span className="mt-1 block text-xs font-normal text-ink-500">{a.brands.listHint}</span>
          </label>
          <label className="block text-sm font-medium text-ink-900">
            {a.brands.certificates}
            <textarea value={f.certificates} rows={3} className={textarea} onChange={(e) => set({ certificates: e.target.value })} />
            <span className="mt-1 block text-xs font-normal text-ink-500">{a.brands.certificatesHint}</span>
          </label>
        </div>
        {brand && brand.product_count > 0 ? <p className="text-xs text-ink-500 md:col-span-2">{a.brands.inUse}</p> : null}
        {error ? <div className="md:col-span-2"><Alert>{error}</Alert></div> : null}
      </form>
    </Dialog>
  );
}

function LegacyRow({ item: l, onChanged }: { item: LegacyBrandText; onChanged: () => void }) {
  const { t } = useI18n();
  const a = t.admin;
  const [target, setTarget] = useState<{ id: number; name: string } | null>(l.match ? { id: l.match.id, name: l.match.name } : null);
  const [done, setDone] = useState<number | null>(null);
  const { pending, error, run } = useSubmit();

  function link(id: number, name: string) {
    if (!window.confirm(format(a.brands.confirmLink, { count: l.product_count, text: l.text, name }))) return;
    void run(async () => {
      const r = await brandApi.link(id, l.text);
      setDone(r.linked);
    }).then((ok) => ok && onChanged());
  }

  return (
    <li className="space-y-2 py-3">
      <p className="text-sm">
        <span className="font-semibold wrap-anywhere">«{l.text}»</span>{" "}
        <span className="text-ink-500">{format(a.brands.products, { count: l.product_count })}</span>
        {l.match ? <span className="ml-2 text-brand-800">{format(a.brands.match, { name: l.match.name })}</span> : null}
      </p>
      <div className="grid gap-2 sm:grid-cols-[minmax(0,1fr)_auto] sm:items-end">
        <BrandPicker
          label={a.brands.linkTo}
          value={target?.id ?? null}
          current={target?.name}
          onChange={(id, name) => setTarget(id ? { id, name: name ?? "" } : null)}
          disabled={pending}
        />
        <div className="flex flex-wrap gap-2">
          <Button disabled={pending || !target} onClick={() => target && link(target.id, target.name)}>
            {a.brands.link}
          </Button>
          {l.match ? null : (
            <Button
              variant="secondary"
              disabled={pending}
              onClick={() =>
                void run(async () => {
                  const created = await brandApi.create({ name: l.text });
                  setTarget({ id: created.id, name: l.text.trim().replace(/\s+/g, " ") });
                }).then((ok) => ok && onChanged())
              }
            >
              {a.brands.createFromText}
            </Button>
          )}
        </div>
      </div>
      {done !== null ? <Alert tone="success">{format(a.brands.linked, { count: done })}</Alert> : null}
      {error ? <Alert>{error}</Alert> : null}
    </li>
  );
}
