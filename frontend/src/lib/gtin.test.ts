import assert from "node:assert/strict";
import { test } from "node:test";
import { gtinFields, noGtinChosen } from "./gtin.ts";

const draft = { gtin: "2000000009018", gtin_source_kind: "packaging", gtin_source: "упаковка", no_gtin_reason: "" };

test("«GTIN нет» is saved only with the reason and reopens as «GTIN нет»", () => {
  assert.deepEqual(gtinFields({ ...draft, no_gtin_reason: "" }, true), { error: "invalid_no_gtin_reason" });
  assert.deepEqual(gtinFields({ ...draft, no_gtin_reason: "   " }, true), { error: "invalid_no_gtin_reason" });
  const saved = gtinFields({ ...draft, no_gtin_reason: "навалом, без упаковки" }, true);
  assert.deepEqual(saved, { gtin: null, gtin_source_kind: null, gtin_source: "", no_gtin_reason: "навалом, без упаковки" });
  assert.equal(noGtinChosen(saved as { no_gtin_reason: string }), true);
});

test("«GTIN есть» clears the reason; an unfilled draft opens with «GTIN есть»", () => {
  const saved = gtinFields({ ...draft, no_gtin_reason: "старая причина" }, false);
  assert.deepEqual(saved, { ...draft, no_gtin_reason: "" });
  assert.equal(noGtinChosen(saved as { no_gtin_reason: string }), false);
  // A draft may still be saved without a GTIN: completeness is checked on submission.
  assert.deepEqual(gtinFields({ ...draft, gtin: null, gtin_source_kind: null, gtin_source: "" }, false),
    { gtin: null, gtin_source_kind: null, gtin_source: "", no_gtin_reason: "" });
  assert.equal(noGtinChosen({ no_gtin_reason: "" }), false);
});
