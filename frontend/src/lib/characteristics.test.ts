import { test } from "node:test";
import assert from "node:assert/strict";
import { allowedUnit, applicable, attributeText, groupRows, joinRows, leftOver, problems, shownValue, visibleFields } from "./characteristics.ts";
import type { CategoryTemplate, TemplateField } from "../types/api";

const field = (code: string, type: TemplateField["type"], extra: Partial<TemplateField> = {}): TemplateField =>
  ({ code, type, name_kk: code, name_ru: code, required: false, ...extra });
const option = (code: string) => ({ code, name_kk: code, name_ru: code });

const drills: CategoryTemplate = {
  code: "drills", version: 1, units: ["piece", "set"], packages: [], gtin_optional: false,
  attributes: [
    field("form", "enum", { required: true, options: [option("single"), option("set")] }),
    field("diameter", "number", { required: true, min: "0.01", max: "100", show_if: { attribute: "form", in: ["single"] } }),
    field("pieces", "integer", { min: "2", show_if: { attribute: "form", in: ["set"] } }),
  ],
};
const cable: CategoryTemplate = {
  ...drills, units: ["m"], attributes: [field("cores", "groups", { required: true, min: "0.5" }), field("mark", "text")],
};

test("fields follow their condition", () => {
  const codes = (v: Record<string, string>) => visibleFields(drills, v).map((f) => f.code).join();
  assert.equal(codes({}), "form");
  assert.equal(codes({ form: "single" }), "form,diameter");
  assert.equal(codes({ form: "set" }), "form,pieces");
});

test("only visible values of the category are sent, the rest stays in the form", () => {
  const typed = { form: "set", diameter: "10", pieces: " 5 ", brick: "red" };
  assert.deepEqual(applicable(drills, typed), { form: "set", pieces: "5" });
  assert.equal(leftOver(drills, typed), 1);
  assert.deepEqual(applicable(null, typed), {});
  assert.equal(leftOver(null, typed), 4);
  assert.deepEqual(applicable(drills, { form: "gone" }), {});
});

test("problems", () => {
  assert.deepEqual(problems(drills, {}), { form: "required" });
  assert.deepEqual(problems(drills, { form: "single" }), { diameter: "required" });
  assert.deepEqual(problems(drills, { form: "single", diameter: "10,5" }), {});
  assert.deepEqual(problems(drills, { form: "single", diameter: "ten" }), { diameter: "not_a_number" });
  assert.deepEqual(problems(drills, { form: "single", diameter: "0" }), { diameter: "out_of_range" });
  assert.deepEqual(problems(drills, { form: "set", pieces: "2,5" }), { pieces: "not_an_integer" });
  assert.deepEqual(problems(null, { a: "b" }), {});
});

test("groups of cores", () => {
  assert.deepEqual(groupRows(""), [{ count: "", size: "" }]);
  assert.deepEqual(groupRows("3×25+1×16"), [{ count: "3", size: "25" }, { count: "1", size: "16" }]);
  assert.equal(joinRows([{ count: "3", size: "2,5" }, { count: "", size: "" }]), "3×2,5+×");
  assert.equal(joinRows([{ count: "3+x", size: "×25" }]), "3×25");
  assert.equal(joinRows([{ count: "", size: "" }]), "");
  assert.deepEqual(applicable(cable, { cores: "3×25+×" }), { cores: "3×25" });
  for (const bad of ["3×", "×25", "3×25+1×25", "0×25", "3×0"]) assert.deepEqual(problems(cable, { cores: bad }), { cores: "invalid_groups" }, bad);
  assert.deepEqual(problems(cable, { cores: "3×0,2" }), { cores: "out_of_range" });
  assert.deepEqual(problems(cable, { cores: "3×25+1×16" }), {});
});

test("units of the category", () => {
  assert.equal(allowedUnit(drills, "set"), "set");
  assert.equal(allowedUnit(drills, "kg"), "");
  assert.equal(allowedUnit(cable, "kg"), "m");
  assert.equal(allowedUnit(null, "kg"), "kg");
});

test("text by language, one text on older cards", () => {
  const base = { key: "a", name_kk: "", name_ru: "", value: "старое" };
  assert.equal(attributeText("kk", base), "старое");
  assert.equal(attributeText("kk", { ...base, value_kk: "жаңа", value_ru: "новое" }), "жаңа");
});

test("value as people read it", () => {
  const words = { yes: "да", no: "нет" };
  assert.equal(shownValue("ru", { ...field("w", "number"), unit_ru: "кг", unit_kk: "кг" }, "2.5", words), "2,5 кг");
  assert.equal(shownValue("ru", field("b", "boolean"), "false", words), "нет");
  assert.equal(shownValue("ru", field("t", "text"), "М150.1", words), "М150.1");
  const o = { code: "x", name_kk: "қызыл", name_ru: "красный" };
  assert.equal(shownValue("kk", { ...field("e", "enum"), options: [o] }, "x", words), "қызыл");
});
