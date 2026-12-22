import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { problems, visibleFields } from "./characteristics.ts";
import type { CategoryTemplate } from "../types/api";

/**
 * The hints of the form agree with the server for every template. The cases
 * come from the backend test TestEveryTemplateFlow (TEMPLATE_CASES, written by
 * `make templates-functional`, which runs this file afterwards): the template
 * as the API gives it, the values sent and the reasons the server answered.
 * Wrong list values are not among them, and "not_applicable" is left out:
 * the form cannot send a wrong option and drops the values of hidden fields
 * (applicable()).
 */
type Cases = { code: string; template: CategoryTemplate; cases: { values: Record<string, string>; errors: Record<string, string> }[] }[];

const file = process.env.TEMPLATE_CASES;

test("every template: the hints say what the server says", { skip: file ? false : "run by make templates-functional" }, () => {
  const all = JSON.parse(readFileSync(file!, "utf8")) as Cases;
  assert.ok(all.length > 0, "no templates in the cases");
  let checked = 0;
  for (const { code, template, cases } of all) {
    assert.ok(visibleFields(template, {}).length > 0 || template.attributes.length === 0, `${code}: nothing shown`);
    for (const c of cases) {
      const server = Object.fromEntries(Object.entries(c.errors).filter(([, reason]) => reason !== "not_applicable"));
      assert.deepEqual(problems(template, c.values), server, `${code}: ${JSON.stringify(c.values)}`);
      checked++;
    }
  }
  console.log(`characteristics hints: ${all.length} templates, ${checked} cases`);
});
