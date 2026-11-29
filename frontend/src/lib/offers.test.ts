import { test } from "node:test";
import assert from "node:assert/strict";
import { compareOffers, levelOf } from "./offers.ts";
import type { ClosedPrices, Offer, PublicLevel } from "../types/api";

const money = (amount_tiyn: number) => ({ amount_tiyn, currency: "KZT" as const });
function lvl(price: number, inStock = true, pack: number | null = null): PublicLevel {
  return {
    price: money(price), sale_mode: pack ? "pack" : "piece", min_quantity: "1", step_quantity: "1",
    pack_price: pack ? money(price * pack) : null, min_total: money(price), in_stock: inStock,
  };
}
function offer(id: number, retail: PublicLevel): Offer {
  return {
    id, supplier: { id, slug: `s${id}`, name: `S${id}`, city: null, verified: true, is_demo: false }, is_demo: false,
    retail, pack_size: "", stock_quantity: "100", vat_status: "with_vat", price: retail.price, min_order_quantity: "1",
    is_available: retail.in_stock, delivery_available: false, delivery_days_min: null, delivery_days_max: null,
    delivery_terms_kk: "", delivery_terms_ru: "", city: null, updated_at: "",
  };
}

test("retail: in stock by unit price, out of stock last; the pack price does not decide", () => {
  // Offer 1 has the higher unit price but the lower pack price (smaller pack).
  const list = [offer(1, lvl(150000, true, 2)), offer(2, lvl(120000, true, 12)), offer(3, lvl(90000, false))];
  assert.deepEqual(compareOffers(list, "retail", null).map((r) => r.o.id), [2, 1, 3]);
});

test("wholesale is compared on its own level; offers without it go last", () => {
  const list = [offer(1, lvl(100000)), offer(2, lvl(200000)), offer(3, lvl(300000))];
  const closed: ClosedPrices = {
    company_id: 9, product_id: 5,
    offers: [
      { offer_id: 2, wholesale: lvl(80000), large_wholesale: null },
      { offer_id: 3, wholesale: lvl(70000), large_wholesale: lvl(60000) },
    ],
  };
  assert.deepEqual(compareOffers(list, "wholesale", closed).map((r) => r.o.id), [3, 2, 1]);
  assert.equal(compareOffers(list, "wholesale", closed)[2]?.l, null);
  assert.deepEqual(compareOffers(list, "large_wholesale", closed).map((r) => r.o.id), [3, 1, 2]);
});

test("without closed prices no wholesale level exists", () => {
  const o = offer(1, lvl(100000));
  assert.equal(levelOf(o, "wholesale", null), null);
  assert.equal(levelOf(o, "retail", null), o.retail);
});
