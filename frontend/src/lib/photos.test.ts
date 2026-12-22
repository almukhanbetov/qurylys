import assert from "node:assert/strict";
import { test } from "node:test";
import { fitSize } from "./photos.ts";

test("a big photo fits into 2000 px with its proportions", () => {
  assert.deepEqual(fitSize(4000, 3000), { width: 2000, height: 1500 });
  assert.deepEqual(fitSize(3000, 4000), { width: 1500, height: 2000 });
  assert.deepEqual(fitSize(8160, 6120), { width: 2000, height: 1500 }); // 50 Mpx camera
  assert.deepEqual(fitSize(40001, 1), { width: 2000, height: 1 });
});

test("a photo within 2000 px keeps its size", () => {
  assert.deepEqual(fitSize(2000, 2000), { width: 2000, height: 2000 });
  assert.deepEqual(fitSize(1200, 800), { width: 1200, height: 800 });
  assert.deepEqual(fitSize(2001, 10), { width: 2000, height: 10 });
});
