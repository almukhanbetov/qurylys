import { test } from "node:test";
import assert from "node:assert/strict";
import { allowedUnit, applicable, attributeText, chosen, fieldCounts, groupRows, joinRows, leftOver, leftOverCodes, problems, shownValue, toggle, visibleFields } from "./characteristics.ts";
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

test("the counter: hidden fields are neither counted nor missing", () => {
  assert.deepEqual(fieldCounts(null, {}), { total: 0, required: 0, filled: 0 });
  assert.deepEqual(fieldCounts(drills, {}), { total: 1, required: 1, filled: 0 });
  assert.deepEqual(fieldCounts(drills, { form: "single" }), { total: 2, required: 2, filled: 1 });
  assert.deepEqual(fieldCounts(drills, { form: "single", diameter: "8" }), { total: 2, required: 2, filled: 2 });
  // The diameter of a single drill stays in the form but is not counted for a set.
  assert.deepEqual(fieldCounts(drills, { form: "set", diameter: "8" }), { total: 2, required: 1, filled: 1 });
  // A value that would not be sent is not filled in.
  assert.deepEqual(fieldCounts(drills, { form: "other" }), { total: 1, required: 1, filled: 0 });
  assert.deepEqual(fieldCounts(cable, { cores: "×", mark: "ВВГ" }), { total: 2, required: 1, filled: 0 });
});

test("only visible values of the category are sent, the rest stays in the form", () => {
  const typed = { form: "set", diameter: "10", pieces: " 5 ", brick: "red" };
  assert.deepEqual(applicable(drills, typed), { form: "set", pieces: "5" });
  assert.equal(leftOver(drills, typed), 1);
  assert.deepEqual(leftOverCodes(drills, typed), ["brick"]);
  assert.deepEqual(leftOverCodes(drills, { ...typed, brick: " " }), []);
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

test("a list of several values: codes in the order of the options, unknown ones dropped (templates.Check)", () => {
  const uses = field("uses", "multi_enum", { required: true, options: [option("wall"), option("floor"), option("steps")] });
  const tiles: CategoryTemplate = { ...drills, attributes: [uses] };
  assert.deepEqual(applicable(tiles, { uses: "steps, wall,wall,gone" }), { uses: "wall,steps" });
  assert.deepEqual(problems(tiles, { uses: "gone" }), { uses: "required" });
  assert.deepEqual(problems(tiles, { uses: "floor" }), {});
  assert.deepEqual(chosen(uses, "steps,floor"), ["floor", "steps"]);
  assert.equal(toggle(uses, "", "steps", true), "steps");
  assert.equal(toggle(uses, "steps", "wall", true), "wall,steps");
  assert.equal(toggle(uses, "wall,steps", "wall", false), "steps");
  const words = { yes: "да", no: "нет" };
  const named = { ...uses, options: [{ code: "wall", name_kk: "қабырға", name_ru: "стена" }, { code: "floor", name_kk: "еден", name_ru: "пол" }] };
  assert.equal(shownValue("ru", named, "floor,wall", words), "стена, пол");
  assert.equal(shownValue("kk", named, "wall", words), "қабырға");
});

test("a text limit of the attribute, counted in characters", () => {
  const mark: CategoryTemplate = { ...drills, attributes: [field("mark", "text", { max_length: 4 })] };
  assert.deepEqual(problems(mark, { mark: "М150" }), {});
  assert.deepEqual(problems(mark, { mark: "М1500" }), { mark: "invalid_text" });
  assert.deepEqual(problems(cable, { cores: "3×25", mark: "я".repeat(200) }), {});
  assert.deepEqual(problems(cable, { cores: "3×25", mark: "я".repeat(201) }), { mark: "invalid_text" });
});
