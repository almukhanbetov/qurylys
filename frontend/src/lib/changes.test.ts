import assert from "node:assert/strict";
import { test } from "node:test";
import { changedRows, pairRows, samePhotos } from "./changes.ts";

test("only changed fields are shown", () => {
  assert.deepEqual(changedRows([["Название", "Пена", "Пена "], ["Описание", "", "Новое"]]), [["Описание", "", "Новое"]]);
});

test("characteristics and details are compared by their names", () => {
  const before: [string, string][] = [["Длина", "50 м"], ["Цвет", "белый"], ["Модель", "A"]];
  const after: [string, string][] = [["Длина", "50 м"], ["Модель", "B"], ["Вес", "1 кг"]];
  assert.deepEqual(pairRows(before, after), [["Модель", "A", "B"], ["Вес", "", "1 кг"], ["Цвет", "белый", ""]]);
  assert.deepEqual(pairRows(before, before), []);
});

test("photos differ by their set and order", () => {
  assert.ok(samePhotos([1, 2], [1, 2]));
  assert.ok(!samePhotos([1, 2], [2, 1]));
  assert.ok(!samePhotos([1], [1, 2]));
});
