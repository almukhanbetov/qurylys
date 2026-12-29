import assert from "node:assert/strict";
import { test } from "node:test";
import { formFromValues, toValues } from "../features/catalog-admin/lib/values.ts";
import type { CategoryAttribute } from "../features/catalog-admin/lib/types.ts";

// The KASPIGOODS form keeps attribute ids; a QURYLYS card keeps code → canonical text (B3.1).
const attr = (id: number, code: string, data_type: string, options: string[] = []) =>
  ({ id, code, data_type, options: options.map((c, i) => ({ id: 100 * id + i, code: c, name: c, is_active: true })) }) as unknown as CategoryAttribute;

const attrs = [
  attr(1, "form", "enum", ["single", "set"]),
  attr(2, "purpose", "multi_enum", ["concrete", "metal", "wood"]),
  attr(3, "diameter", "decimal"),
  attr(4, "pieces", "integer"),
  attr(5, "cordless", "boolean"),
  attr(6, "series", "string"),
  attr(7, "cores", "groups"),
];

test("the values of a card go through the form unchanged", () => {
  const values = { form: "set", purpose: "concrete,wood", diameter: "12,5", pieces: "3", cordless: "false", series: "ТЕСТ", cores: "3×25+1×16" };
  const state = formFromValues(values, attrs);
  assert.deepEqual(state[1], { options: [101] });
  assert.deepEqual(state[2], { options: [200, 202] });
  assert.deepEqual(state[5], { bool: "false" });
  assert.deepEqual(toValues(state, attrs, values), values);
});

test("the form keeps other categories' values and drops what was cleared", () => {
  const prev = { form: "single", other_category_code: "x" };
  const state = formFromValues(prev, attrs);
  state[1] = { options: [] };
  state[2] = { options: [202, 200] };
  assert.deepEqual(toValues(state, attrs, prev), { purpose: "concrete,wood", other_category_code: "x" });
});

test("unknown options are not invented", () => {
  assert.deepEqual(formFromValues({ form: "gone" }, attrs)[1], { options: [] });
  assert.deepEqual(toValues(formFromValues({ form: "gone" }, attrs), attrs, {}), {});
});
