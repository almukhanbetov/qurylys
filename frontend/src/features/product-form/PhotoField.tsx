"use client";

import { useRef, useState, type ChangeEvent } from "react";
import { ApiError, imageApi } from "@/lib/api";
import { useI18n } from "@/lib/i18n/client";
import { format } from "@/lib/i18n";
import { MAX_PHOTOS } from "@/types/api";
import { shrinkPhoto } from "@/lib/photos";
import { Alert } from "@/components/ui/Field";

const MAX_BYTES = 10 * 1024 * 1024;
const TYPES = ["image/jpeg", "image/png"];

/**
 * Photos of the product; the first one is the main one. Files are uploaded at once, the form saves their order.
 * On a phone or tablet (coarse pointer) «Add» offers the camera or the gallery; a computer opens the file choice.
 */
export function PhotoField({ value, onChange, onBusy }: { value: number[]; onChange: (ids: number[]) => void; onBusy: (busy: boolean) => void }) {
  const { t } = useI18n();
  const p = t.productForm;
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [choosing, setChoosing] = useState(false);
  const gallery = useRef<HTMLInputElement>(null);
  const camera = useRef<HTMLInputElement>(null);
  const work = (v: boolean) => { setBusy(v); onBusy(v); };
  const open = (input: HTMLInputElement | null) => { setChoosing(false); input?.click(); };
  const picked = (e: ChangeEvent<HTMLInputElement>) => {
    const files = [...(e.target.files ?? [])];
    e.target.value = ""; // the same file may be chosen again
    if (files.length) void add(files); // a cancelled choice gives no files: nothing changes
  };

  const add = async (files: File[]) => {
    setError(null);
    if (value.length + files.length > MAX_PHOTOS) return setError(format(p.photoLimit, { max: MAX_PHOTOS }));
    if (files.some((f) => !TYPES.includes(f.type))) return setError(t.errors.image_type);
    work(true);
    // One by one: what is uploaded stays when a later file fails. A big photo is
    // made smaller first (lib/photos.ts); the 10 MB limit applies to what is sent.
    let ids = value;
    try {
      for (const f of files) {
        const photo = await shrinkPhoto(f);
        if (photo.size > MAX_BYTES) {
          setError(t.errors.image_too_large);
          break;
        }
        ids = [...ids, (await imageApi.upload(photo)).id];
        onChange(ids);
      }
    } catch (err) {
      const messages: Record<string, string> = t.errors;
      setError((err instanceof ApiError && messages[err.code]) || t.common.errorText);
    } finally {
      work(false);
    }
  };
  const move = (i: number, to: number) => {
    const ids = value.filter((_, j) => j !== i);
    ids.splice(to, 0, value[i]!);
    onChange(ids);
  };
  const action = "min-h-11 cursor-pointer px-1 text-left text-xs font-semibold hover:underline disabled:opacity-60";

  return (
    <div className="space-y-3" data-photos>
      <p className="text-sm text-ink-500">{format(p.photoHint, { max: MAX_PHOTOS })}</p>
      {value.length > 0 ? (
        <ul className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-5">
          {value.map((id, i) => (
            <li key={id} className="min-w-0 rounded-xl border border-ink-200 p-2">
              {/* Private until the card is public: next/image would fetch it without the cookie. */}
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img src={imageApi.url(id, "thumb")} alt={format(p.photoAlt, { n: i + 1 })} className="aspect-square w-full rounded-lg bg-white object-contain" />
              {i === 0 ? <p className="mt-1 flex min-h-11 items-center px-1 text-xs font-semibold text-brand-800">{p.photoMain}</p> : (
                <button type="button" disabled={busy} className={`${action} mt-1 text-brand-700`} onClick={() => move(i, 0)}>{p.photoMakeMain}</button>
              )}
              <button type="button" disabled={busy} className={`${action} text-red-700`} aria-label={format(p.photoRemoveLabel, { n: i + 1 })} onClick={() => onChange(value.filter((x) => x !== id))}>
                {p.photoRemove}
              </button>
            </li>
          ))}
        </ul>
      ) : null}
      {value.length < MAX_PHOTOS ? (
        <div>
          <button
            type="button"
            disabled={busy}
            aria-expanded={choosing}
            className="inline-flex min-h-11 cursor-pointer items-center rounded-xl px-4 text-sm font-semibold text-brand-800 ring-1 ring-brand-200 hover:bg-brand-50 focus-visible:outline-2 focus-visible:outline-brand-700 disabled:pointer-events-none disabled:opacity-60"
            onClick={() => (window.matchMedia("(pointer: coarse)").matches ? setChoosing(!choosing) : open(gallery.current))}
          >
            {busy ? p.photoUploading : p.photoAdd}
          </button>
          {choosing ? (
            <div className="mt-2 flex flex-col gap-2 sm:flex-row" onKeyDown={(e) => e.key === "Escape" && setChoosing(false)}>
              {[{ label: p.photoCamera, input: camera }, { label: p.photoGallery, input: gallery }].map((o) => (
                <button key={o.label} type="button" className="min-h-11 cursor-pointer rounded-xl px-4 text-left text-sm font-semibold text-brand-800 ring-1 ring-brand-200 hover:bg-brand-50 focus-visible:outline-2 focus-visible:outline-brand-700" onClick={() => open(o.input.current)}>
                  {o.label}
                </button>
              ))}
            </div>
          ) : null}
          <input ref={gallery} type="file" name="photos" multiple accept={TYPES.join(",")} disabled={busy} className="sr-only" tabIndex={-1} aria-hidden onChange={picked} />
          {/* capture: the phone opens its camera at once; one shot, the same checks. */}
          <input ref={camera} type="file" name="photo-camera" accept={TYPES.join(",")} capture="environment" disabled={busy} className="sr-only" tabIndex={-1} aria-hidden onChange={picked} />
        </div>
      ) : null}
      <p role="status" className="sr-only">{busy ? p.photoUploading : ""}</p>
      {error ? <Alert>{error}</Alert> : null}
    </div>
  );
}
