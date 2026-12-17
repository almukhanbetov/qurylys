import Image from "next/image";
import type { Dictionary } from "@/lib/i18n";
import { Icon, type IconName } from "@/components/ui/Icon";
// Photo: CC0, cropped; the source is listed in docs/images.md.
import warehousePhoto from "@/assets/suppliers-warehouse.webp";

const POINTS: IconName[] = ["shield", "truck", "layers"];

export function SupplierBanner({ t }: { t: Dictionary }) {
  const p = t.suppliersPage;
  return (
    <section aria-labelledby="suppliers-banner" className="relative overflow-hidden rounded-2xl bg-brand-900">
      <div aria-hidden="true" className="absolute inset-y-0 right-0 hidden w-[58%] [mask-image:linear-gradient(to_right,transparent,black_55%)] md:block">
        {/* Already optimised WebP, served as is with immutable caching. */}
        <Image src={warehousePhoto} alt="" fill unoptimized preload className="object-cover" />
      </div>
      <div className="relative flex flex-col justify-center gap-5 p-5 sm:p-7 md:min-h-56 md:max-w-[62%]">
        <h2 id="suppliers-banner" className="text-2xl font-extrabold leading-tight text-white xl:text-3xl">{p.bannerTitle}</h2>
        <ul className="flex flex-col gap-x-6 gap-y-2.5 text-sm font-medium text-white sm:flex-row sm:flex-wrap">
          {p.bannerPoints.map((text, i) => (
            <li key={text} className="flex items-center gap-2">
              <Icon name={POINTS[i] ?? "check"} className="h-5 w-5 shrink-0 text-accent-400" />
              {text}
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
}
