import assert from "node:assert/strict";
import { test } from "node:test";
import { detailRows, detailsText, grams, kilograms, parseDetails } from "./details.ts";

test("kilograms and grams are exact", () => {
  for (const [g, kg] of [[1, "0,001"], [750, "0,75"], [1000, "1"], [50000, "50"], [1050, "1,05"], [100_000_000, "100000"]] as const) {
    assert.equal(kilograms(g), kg);
    assert.equal(grams(kg), g);
  }
  assert.equal(grams("1 250.5"), 1_250_500);
  for (const bad of ["", "0", "-1", "1,2345", "кг", "100000,001", "1,"]) assert.equal(grams(bad), null, bad);
});

test("details round trip and point at the wrong field", () => {
  const d = {
    manufacturer: "Завод", country_code: "KZ", mpn: "A-1", net_weight_g: 750, gross_weight_g: 900,
    package_length_mm: 300, package_width_mm: 65, package_height_mm: null, model: "ПК 300",
  };
  assert.deepEqual(parseDetails(detailsText(d)), { value: d, wrong: null });
  assert.equal(parseDetails({ ...detailsText(d), package_width_mm: "6,5", package_height_mm: "x" }).wrong, "package_width_mm");
  assert.equal(parseDetails(detailsText()).wrong, null);
});

test("only filled-in details are shown", () => {
  const l = { manufacturer: "M", country: "C", mpn: "A", model: "Md", netWeight: "N", grossWeight: "G", size: "S", kg: "кг", mm: "мм" };
  assert.deepEqual(detailRows(parseDetails(detailsText()).value, "", l), []);
  const d = { ...parseDetails(detailsText()).value, net_weight_g: 750, package_length_mm: 300, model: "ПК 300" };
  assert.deepEqual(detailRows(d, "Казахстан", l), [["C", "Казахстан"], ["Md", "ПК 300"], ["N", "0,75 кг"], ["S", "300 × — × — мм"]]);
});
