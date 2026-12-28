import { NewRequestView } from "@/features/catalog-requests/RequestView";

export default async function Page({ searchParams }: { searchParams: Promise<{ gtin?: string | string[] }> }) {
  const { gtin } = await searchParams;
  // Only digits of a barcode are taken over; the form checks the rest.
  return <NewRequestView gtin={typeof gtin === "string" && /^\d{8,14}$/.test(gtin) ? gtin : null} />;
}
