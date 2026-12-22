import assert from "node:assert/strict";
import { test } from "node:test";
import type { CategoryNode } from "../types/api";
import { categoryPath, categorySteps } from "./categories.ts";

const node = (id: number, children: CategoryNode[] = []) => ({ id, slug: `c${id}`, name_kk: "", name_ru: "", depth: 0, children }) as unknown as CategoryNode;
const tree = [node(1, [node(2, [node(3), node(4)])]), node(5)];
const ids = (chosen: number[]) => categorySteps(tree, chosen).map((s) => [s.items.map((n) => n.id).join(), s.value]);

test("path to a category", () => {
  assert.deepEqual(categoryPath(tree, 4).map((n) => n.id), [1, 2, 4]);
  assert.deepEqual(categoryPath(tree, 9), []);
  assert.deepEqual(categoryPath(tree, null), []);
});

test("a step for every level down to a leaf", () => {
  assert.deepEqual(ids([]), [["1,5", null]]);
  assert.deepEqual(ids([1]), [["1,5", 1], ["2", null]]);
  assert.deepEqual(ids([1, 2, 3]), [["1,5", 1], ["2", 2], ["3,4", 3]]);
  assert.deepEqual(ids([5]), [["1,5", 5]]);
  assert.deepEqual(ids([9]), [["1,5", null]]);
});
