import assert from "node:assert/strict";
import test from "node:test";
import { isNew, parseCode, parseTenge } from "./catalog.ts";

const host = "qurylys-b2b.kz";

test("barcodes: length and check digit", () => {
  assert.deepEqual(parseCode(" 4006381333931 ", host), { gtin: "4006381333931" });
  assert.deepEqual(parseCode("4006-3813 33931", host), { gtin: "4006381333931" });
  assert.deepEqual(parseCode("96385074", host), { gtin: "96385074" });
  assert.equal(parseCode("4006381333932", host), null);
  assert.equal(parseCode("12345", host), null);
  assert.equal(parseCode("", host), null);
});

test("QR codes: own product link and GS1 link only", () => {
  assert.deepEqual(parseCode("https://qurylys-b2b.kz/products/17", host), { productId: 17 });
  assert.equal(parseCode("https://evil.example/products/17", host), null);
  assert.equal(parseCode("javascript:alert(1)", host), null);
  assert.deepEqual(parseCode("https://id.gs1.org/01/04006381333931/10/A", host), { gtin: "04006381333931" });
  assert.equal(parseCode("https://id.gs1.org/01/04006381333932", host), null);
});

test("price limits are whole tenge", () => {
  assert.equal(parseTenge("1 500"), 150000);
  assert.equal(parseTenge(""), undefined);
  assert.equal(parseTenge("0"), undefined);
  assert.equal(parseTenge("1.5"), null);
  assert.equal(parseTenge("-5"), null);
});

test("new badge lasts 30 days", () => {
  const now = Date.parse("2026-12-17T00:00:00Z");
  assert.equal(isNew("2026-12-01T00:00:00Z", now), true);
  assert.equal(isNew("2026-11-01T00:00:00Z", now), false);
});
