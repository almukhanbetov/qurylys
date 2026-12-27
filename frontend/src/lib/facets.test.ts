import { test } from "node:test";
import assert from "node:assert/strict";
import { activeCount, appendAttrs, attrChips, clearAttr, decimal, readAttrs, setBool, setRange, toggleValue } from "./facets.ts";
import type { Facet } from "../types/api";

const purpose: Facet = {
  code: "drill_purpose", name_kk: "Мақсаты", name_ru: "Назначение", type: "multi_enum", kind: "options", filter: "primary", count: 8, selected: false,
  options: [
    { code: "concrete", name_kk: "бетон", name_ru: "бетон", count: 5, selected: false },
    { code: "metal", name_kk: "металл", name_ru: "металл", count: 3, selected: false },
    { code: "wood", name_kk: "ағаш", name_ru: "дерево", count: 2, selected: false },
  ],
};
const diameter: Facet = {
  code: "drill_diameter_mm", name_kk: "Диаметрі", name_ru: "Диаметр", type: "number", kind: "number", filter: "primary", count: 8, selected: false,
  unit_kk: "мм", unit_ru: "мм", min: "5", max: "16",
};
const rectified: Facet = { code: "rectified", name_kk: "Ректификация", name_ru: "Ректификация", type: "boolean", kind: "boolean", filter: "secondary", count: 2, selected: false };
const words = { ru: { from: "от {value}", to: "до {value}", yes: "Да", no: "Нет" }, kk: { from: "{value} бастап", to: "{value} дейін", yes: "Иә", no: "Жоқ" } };

test("only characteristic filters of a valid form are read", () => {
  const sp = new URLSearchParams("category=drill-bits&f.drill_purpose=metal&min.drill_diameter_mm=6,5&max.drill_diameter_mm=x&b.rectified=yes&f.Bad=1&page=2&f.empty=");
  assert.deepEqual(readAttrs(sp), { "f.drill_purpose": "metal", "min.drill_diameter_mm": "6.5" });
});

test("values keep the order of the list; ranges and yes/no are set and cleared", () => {
  let a = toggleValue({}, purpose, "wood", true);
  a = toggleValue(a, purpose, "concrete", true);
  assert.equal(a["f.drill_purpose"], "concrete,wood");
  assert.deepEqual(toggleValue(toggleValue(a, purpose, "concrete", false), purpose, "wood", false), {});
  a = setRange(a, "drill_diameter_mm", "6", "");
  a = setBool(a, "rectified", "true");
  assert.equal(activeCount(a), 3);
  assert.deepEqual(clearAttr(a, "drill_diameter_mm"), { "f.drill_purpose": "concrete,wood", "b.rectified": "true" });
  assert.equal(decimal(" 6,5 "), "6.5");
  assert.equal(decimal(""), "");
  assert.equal(decimal("1e3"), null);
});

test("chips name the characteristic and the values in the language", () => {
  const a = { "f.drill_purpose": "metal,wood", "min.drill_diameter_mm": "6", "b.rectified": "false" };
  assert.deepEqual(attrChips([purpose, diameter, rectified], a, "ru", words.ru).map((c) => c.label), ["Назначение: металл, дерево", "Диаметр: от 6 мм", "Ректификация: Нет"]);
  assert.deepEqual(attrChips([diameter], { "min.drill_diameter_mm": "6", "max.drill_diameter_mm": "10.5" }, "kk", words.kk).map((c) => c.label), ["Диаметрі: 6–10,5 мм"]);
  assert.deepEqual(attrChips([diameter], { "max.drill_diameter_mm": "10" }, "kk", words.kk).map((c) => c.label), ["Диаметрі: 10 дейін мм"]);
});

test("the filters go to the API in a stable order", () => {
  const p = new URLSearchParams("category=drill-bits");
  appendAttrs(p, { "min.drill_diameter_mm": "6", "f.drill_purpose": "metal" });
  assert.equal(p.toString(), "category=drill-bits&f.drill_purpose=metal&min.drill_diameter_mm=6");
});
