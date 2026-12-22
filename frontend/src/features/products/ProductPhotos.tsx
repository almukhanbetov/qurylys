"use client";

import { useState } from "react";
import { imageApi } from "@/lib/api";

/** Photos of a public card; the first one is the main one. */
export function ProductPhotos({ ids, name }: { ids: number[]; name: string }) {
  const [shown, setShown] = useState(ids[0]!);
  return (
    <div>
      {/* The API serves a ready size with its own cache headers. */}
      {/* eslint-disable-next-line @next/next/no-img-element */}
      <img src={imageApi.url(shown)} alt={name} className="aspect-[4/3] w-full rounded-3xl bg-white object-contain ring-1 ring-ink-100" />
      {ids.length > 1 ? (
        <ul className="mt-3 grid grid-cols-5 gap-2">
          {ids.map((id, i) => (
            <li key={id}>
              <button type="button" aria-label={`${name}: ${i + 1}`} aria-pressed={id === shown} onClick={() => setShown(id)} className="block w-full cursor-pointer rounded-xl ring-1 ring-ink-200 focus-visible:outline-2 focus-visible:outline-brand-700 aria-pressed:ring-2 aria-pressed:ring-brand-700">
                {/* eslint-disable-next-line @next/next/no-img-element */}
                <img src={imageApi.url(id, "thumb")} alt="" loading="lazy" className="aspect-square w-full rounded-xl bg-white object-contain" />
              </button>
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
}
