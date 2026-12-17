"use client";

import Image, { type StaticImageData } from "next/image";
import { useRef, useState } from "react";
import { format } from "@/lib/i18n";
import { useI18n } from "@/lib/i18n/client";
// Photos: CC0, cropped; sources are listed in docs/images.md.
import cityPhoto from "@/assets/home-city.webp";
import bricksPhoto from "@/assets/hero-bricks.webp";
import framePhoto from "@/assets/home-steel-frame.webp";
import { Icon, type IconName } from "@/components/ui/Icon";
import { ButtonLink } from "@/components/ui/Button";

type SlideKey = "platform" | "buyer" | "supplier";
type Cta = "buyer" | "supplier" | "catalog";

const SLIDES: { key: SlideKey; photo: StaticImageData; ctas: Cta[] }[] = [
  { key: "platform", photo: cityPhoto, ctas: ["buyer", "supplier"] },
  { key: "buyer", photo: bricksPhoto, ctas: ["buyer", "catalog"] },
  { key: "supplier", photo: framePhoto, ctas: ["supplier"] },
];
const ADVANTAGES: IconName[] = ["shield", "layers", "truck"];
const SWIPE = 50;

/** Full-width banner. It changes only by hand: no timer moves the text while it is being read. */
export function HeroSlider() {
  const { t } = useI18n();
  const h = t.home;
  const [current, setCurrent] = useState(0);
  const touch = useRef<number | null>(null);
  const go = (n: number) => setCurrent((n + SLIDES.length) % SLIDES.length);

  const cta = {
    buyer: { href: "/register?role=buyer", label: h.becomeBuyer, icon: "cart" },
    supplier: { href: "/register?role=supplier", label: h.becomeSupplier, icon: "store" },
    catalog: { href: "/catalog", label: h.toCatalog, icon: "grid" },
  } as const;
  const arrow =
    "grid h-11 w-11 cursor-pointer place-items-center rounded-full bg-white text-brand-900 shadow-sm transition-colors hover:bg-brand-100 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-400";

  return (
    <section
      aria-roledescription="carousel"
      aria-label={h.slider}
      className="relative overflow-hidden bg-brand-900"
      onTouchStart={(e) => {
        touch.current = e.touches[0]?.clientX ?? null;
      }}
      onTouchEnd={(e) => {
        const end = e.changedTouches[0]?.clientX;
        if (touch.current === null || end === undefined) return;
        const moved = end - touch.current;
        if (Math.abs(moved) > SWIPE) go(current + (moved < 0 ? 1 : -1));
      }}
    >
      {/* All slides share one grid cell, so the height never jumps. */}
      <div className="grid" aria-live="polite">
        {SLIDES.map((s, i) => {
          const active = i === current;
          const text = h.slides[s.key];
          const Title = i === 0 ? "h1" : "h2";
          return (
            <div
              key={s.key}
              role="group"
              aria-roledescription="slide"
              aria-label={`${i + 1} / ${SLIDES.length}`}
              inert={!active}
              className={`relative col-start-1 row-start-1 flex flex-col transition-opacity duration-500 motion-reduce:transition-none md:min-h-[26rem] md:justify-center ${active ? "opacity-100" : "opacity-0"}`}
            >
              <div
                aria-hidden="true"
                className="relative h-44 [mask-image:linear-gradient(to_top,transparent,black_60%)] sm:h-56 md:absolute md:inset-y-0 md:right-0 md:h-auto md:w-[64%] md:[mask-image:linear-gradient(to_right,transparent,black_50%)]"
              >
                {/* Already optimised WebP, served as is with immutable caching. */}
                <Image src={s.photo} alt="" fill unoptimized preload={i === 0} loading={i === 0 ? undefined : "lazy"} className="object-cover" />
              </div>
              <div className="relative mx-auto w-full max-w-[1600px] px-4 pt-2 pb-6 sm:px-6 md:pt-8 lg:pb-20">
                <div className="md:max-w-[56%] xl:max-w-3xl">
                  <p className="text-sm font-extrabold tracking-wide text-accent-400">QURYLYS B2B</p>
                  <Title className="mt-2 text-3xl font-extrabold leading-[1.1] tracking-tight text-white lg:text-5xl 2xl:text-[3.5rem]">
                    <span className="block">{text.line1}</span>
                    <span className="block">{text.line2}</span>
                  </Title>
                  <p className="mt-4 max-w-xl text-base xl:max-w-3xl text-brand-100 lg:text-lg">{text.text}</p>
                  <div className="mt-6 flex flex-wrap gap-3">
                    {s.ctas.map((k, n) => (
                      <ButtonLink key={k} href={cta[k].href} variant={n === 0 ? "primary" : "secondary"} className={`px-5 py-3.5 lg:px-6 lg:text-base ${n === 0 ? "ring-1 ring-white/30" : ""}`}>
                        <Icon name={cta[k].icon} className="h-5 w-5" />
                        {cta[k].label}
                      </ButtonLink>
                    ))}
                  </div>
                </div>
              </div>
            </div>
          );
        })}
      </div>

      {/* The shade keeps this text readable over any photo. */}
      <div className="relative lg:pointer-events-none lg:absolute lg:inset-x-0 lg:bottom-0 lg:bg-gradient-to-t lg:from-brand-900 lg:to-transparent lg:pt-3">
        <div className="mx-auto flex max-w-[1600px] flex-col gap-4 px-4 pb-4 sm:px-6 lg:flex-row lg:items-center lg:justify-between">
          <ul className="flex flex-col gap-x-6 gap-y-2 text-sm font-medium text-white sm:flex-row sm:flex-wrap">
            {h.advantages.map((a, i) => (
              <li key={a} className="flex items-center gap-2">
                <Icon name={ADVANTAGES[i] ?? "check"} className="h-5 w-5 shrink-0 text-accent-400" />
                {a}
              </li>
            ))}
          </ul>
          <div className="pointer-events-auto flex items-center gap-3 rounded-full lg:bg-brand-900/80 lg:p-1.5 max-lg:mx-auto">
            <button type="button" aria-label={h.prevSlide} onClick={() => go(current - 1)} className={arrow}>
              <Icon name="chevronLeft" />
            </button>
            <div className="flex items-center">
              {SLIDES.map((s, i) => (
                <button
                  key={s.key}
                  type="button"
                  aria-label={format(h.slide, { n: i + 1 })}
                  aria-current={i === current ? "true" : undefined}
                  onClick={() => go(i)}
                  className="grid h-8 cursor-pointer place-items-center px-1.5 focus-visible:outline-2 focus-visible:outline-accent-400"
                >
                  <span className={`block h-2.5 rounded-full transition-all ${i === current ? "w-7 bg-accent-400" : "w-2.5 bg-white/60"}`} />
                </button>
              ))}
            </div>
            <button type="button" aria-label={h.nextSlide} onClick={() => go(current + 1)} className={arrow}>
              <Icon name="chevronRight" />
            </button>
          </div>
        </div>
      </div>
    </section>
  );
}
