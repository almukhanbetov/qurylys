import { getI18n } from "@/lib/i18n/server";
import { Skeleton } from "@/components/ui/Skeleton";
import { CatalogGridSkeleton } from "@/features/catalog/CatalogCard";

export default async function Loading() {
  const { t } = await getI18n();
  return (
    <div className="mx-auto max-w-[1600px] px-4 py-6 sm:px-6">
      <div className="grid gap-6 lg:grid-cols-[270px_minmax(0,1fr)]">
        <Skeleton className="h-48 lg:h-[40rem]" />
        <div className="min-w-0 space-y-5">
          <Skeleton className="h-40" />
          <CatalogGridSkeleton label={t.common.loading} />
        </div>
      </div>
    </div>
  );
}
