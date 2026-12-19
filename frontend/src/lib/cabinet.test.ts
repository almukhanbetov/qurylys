import { test } from "node:test";
import assert from "node:assert/strict";
import {
  activeHref, cabinetDemoAllowed, countOffers, matchesFilter, matchesQuery, outOfStock, recentOffers, supplierTasks,
  type OfferLike,
} from "./cabinet.ts";

const offer = (o: Partial<OfferLike>): OfferLike => ({
  owner_state: "draft", public: false, stock_quantity: "0", reasons: [], seller_sku: "", updated_at: "2026-01-01T00:00:00Z",
  card: { name_kk: "Гипсокартон", name_ru: "Гипсокартон", catalog_no: "QB-1", gtin: "" },
  ...o,
});

test("outOfStock", () => {
  for (const v of ["0", "0.000", "000", "0.", ""]) assert.equal(outOfStock(v), true, v);
  for (const v of ["1", "0.001", "12.5", "10"]) assert.equal(outOfStock(v), false, v);
});

test("countOffers and filters", () => {
  const items = [
    offer({ owner_state: "published", public: true, stock_quantity: "5" }),
    offer({ owner_state: "published", public: false, stock_quantity: "0" }),
    offer({ owner_state: "hidden", stock_quantity: "3" }),
    offer({}),
  ];
  assert.deepEqual(countOffers(items), { total: 4, published: 2, public: 1, draft: 1, hidden: 1, out_of_stock: 2 });
  assert.equal(items.filter((o) => matchesFilter(o, "public")).length, 1);
  assert.equal(items.filter((o) => matchesFilter(o, "out_of_stock")).length, 2);
});

test("matchesQuery", () => {
  const o = offer({ seller_sku: "TEST-001", card: { name_kk: "Цемент", name_ru: "Цемент М500", catalog_no: "QB-42", gtin: "4870001234567" } });
  for (const q of ["", "  ", "цемент", "м500", "qb-42", "48700", "test-0"]) assert.equal(matchesQuery(o, q), true, q);
  assert.equal(matchesQuery(o, "кирпич"), false);
});

test("recentOffers", () => {
  const a = offer({ updated_at: "2026-01-02T00:00:00Z" }), b = offer({ updated_at: "2026-01-03T00:00:00Z" }), c = offer({ updated_at: "2026-01-01T00:00:00Z" });
  assert.deepEqual(recentOffers([a, b, c], 2), [b, a]);
});

test("supplierTasks", () => {
  const owner = supplierTasks({
    owner: true, verification: "none", invitations: 1,
    offers: [offer({}), offer({ owner_state: "published", reasons: ["company_not_verified"], stock_quantity: "0" })],
    requests: [{ status: "needs_changes" }, { status: "in_review" }],
  });
  assert.deepEqual(owner.map((t) => [t.key, t.n]), [["verifyNone", 0], ["drafts", 1], ["blocked", 1], ["stock", 1], ["requests", 1], ["invitations", 1]]);
  assert.deepEqual(supplierTasks({ owner: true, verification: "approved", invitations: 0, offers: [], requests: [] }).map((t) => t.key), ["firstOffer"]);
  // An employee gets no owner work: verification and offers are managed by the owner.
  const employee = supplierTasks({ owner: false, verification: "in_review", invitations: 0, offers: [offer({})], requests: null });
  assert.deepEqual(employee.map((t) => t.key), []); // verification and offers are the owner's
});

test("activeHref", () => {
  const hrefs = ["/account", "/account/offers", "/account/offers/new", "/account/offers?filter=draft", "/account/catalog-requests", "/account/catalog-requests?status=rejected"];
  const at = (path: string, q = "") => activeHref(hrefs, path, new URLSearchParams(q));
  assert.equal(at("/account"), "/account");
  assert.equal(at("/account/offers"), "/account/offers");
  assert.equal(at("/account/offers", "filter=draft"), "/account/offers?filter=draft");
  assert.equal(at("/account/offers", "filter=hidden"), "/account/offers");
  assert.equal(at("/account/offers/new"), "/account/offers/new");
  assert.equal(at("/account/offers/15"), "/account/offers");
  assert.equal(at("/account/catalog-requests", "status=rejected"), "/account/catalog-requests?status=rejected");
  assert.equal(at("/account/catalog-requests/7"), "/account/catalog-requests");
  assert.equal(at("/account/profile"), null);
});

test("cabinetDemoAllowed: only the flag and a loopback address together", () => {
  assert.equal(cabinetDemoAllowed("1", "localhost"), true);
  assert.equal(cabinetDemoAllowed("1", "127.0.0.1"), true);
  for (const [flag, host] of [[undefined, "localhost"], ["0", "localhost"], ["true", "localhost"], ["1", "qurylys-b2b.kz"], ["1", "www.qurylys-b2b.kz"], ["1", "10.0.0.5"], ["1", "localhost.example.com"]] as const) {
    assert.equal(cabinetDemoAllowed(flag, host), false, `${flag} ${host}`);
  }
});
