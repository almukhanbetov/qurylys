import { getI18n } from "@/lib/i18n/server";
import { api } from "@/lib/api";
import { HeroSlider } from "@/features/home/HeroSlider";
import { PromoBanners, QuickLinks, StatsPanel, WhyPanel, type HomeStats } from "@/features/home/HomeSections";

export const dynamic = "force-dynamic";

export default async function HomePage() {
  const { t } = await getI18n();

  // Independent requests: a failed one only hides its own figures. The in-stock
  // filter counts real offers only, so demo goods are left out (R7).
  const [products, suppliers, brands] = await Promise.allSettled([
    api.products({ inStock: true, pageSize: 1 }),
    api.suppliers("", "", 1),
    api.catalogBrands(),
  ]);
  const stats: HomeStats = {
    products: products.status === "fulfilled" ? products.value.total : undefined,
    suppliers: suppliers.status === "fulfilled" ? suppliers.value.total : undefined,
    cities: suppliers.status === "fulfilled" ? suppliers.value.cities.length : undefined,
    brands: brands.status === "fulfilled" ? brands.value.length : undefined,
  };

  return (
    <>
      <HeroSlider />
      <div className="mx-auto max-w-[1600px] space-y-4 px-4 py-4 sm:px-6 lg:space-y-5 lg:py-5">
        <QuickLinks t={t} products={stats.products} />
        <StatsPanel t={t} stats={stats} />
        <PromoBanners t={t} />
        <WhyPanel t={t} />
      </div>
    </>
  );
}
