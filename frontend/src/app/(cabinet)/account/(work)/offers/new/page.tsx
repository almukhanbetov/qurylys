import { NewOfferView } from "@/features/seller-offers/NewOfferView";

export default async function Page({ searchParams }: { searchParams: Promise<{ q?: string | string[]; request?: string | string[] }> }) {
  const { q, request } = await searchParams;
  const id = Number(request);
  return <NewOfferView search={typeof q === "string" ? q.slice(0, 100) : ""} request={Number.isSafeInteger(id) && id > 0 ? id : null} />;
}
