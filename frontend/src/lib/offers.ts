import type { ClosedPrices, Offer, PriceLevel, PublicLevel } from "../types/api";

/**
 * The price level of an offer: retail (РРЦ) is public; wholesale levels come
 * only from the buyer's closed prices (N1) and are null without them.
 */
export function levelOf(o: Offer, level: PriceLevel, closed: ClosedPrices | null): PublicLevel | null {
  if (level === "retail") return o.retail;
  const c = closed?.offers.find((x) => x.offer_id === o.id);
  return (level === "wholesale" ? c?.wholesale : c?.large_wholesale) ?? null;
}

/**
 * Real offers compared on one level (S5.3): all prices are per base unit of the
 * same card, so they are comparable; the pack price is never used for ordering.
 * Order: level in stock by price, then level out of stock, then offers without
 * the level. Demo offers must not be passed here (C5).
 */
export function compareOffers(offers: Offer[], level: PriceLevel, closed: ClosedPrices | null) {
  const rows = offers.map((o) => ({ o, l: levelOf(o, level, closed) }));
  const rank = (r: (typeof rows)[number]) => (r.l === null ? 2 : r.l.in_stock ? 0 : 1);
  return rows.sort(
    (a, b) => rank(a) - rank(b) || (a.l?.price.amount_tiyn ?? 0) - (b.l?.price.amount_tiyn ?? 0) || a.o.id - b.o.id,
  );
}
