import assert from "node:assert/strict";
import { test } from "node:test";
import { readSupplierQuery, supplierName, supplierQueryString } from "./suppliers.ts";

const round = (s: string) => supplierQueryString(readSupplierQuery(new URLSearchParams(s)));

test("supplier filters survive the address", () => {
  const s = "?q=abc&category=metal&category=rebar&region=750000000&city=%D0%90&brand=7&new=true&sort=products&page=2";
  assert.equal(round(s), s);
});

test("bad and repeated supplier filters are dropped", () => {
  assert.equal(round("category=A%20b&category=metal&category=metal&region=75&city=&brand=-1&new=1&sort=price&page=0"), "?category=metal");
  assert.equal(readSupplierQuery(new URLSearchParams(Array(60).fill(0).map((_, i) => ["city", `c${i}`]))).cities?.length, 50);
});

test("commercial name first", () => {
  assert.equal(supplierName({ name: "ТОО А", commercial_name: "А" }), "А");
  assert.equal(supplierName({ name: "ТОО А", commercial_name: null }), "ТОО А");
});
