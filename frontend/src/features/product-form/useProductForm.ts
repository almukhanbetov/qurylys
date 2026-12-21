"use client";

import { api } from "@/lib/api";
import { allowedUnit, applicable, leftOver, type Values } from "@/lib/characteristics";
import { useApiQuery } from "@/hooks/useApiQuery";
import type { Unit } from "@/types/api";

/** The template of the chosen category and what the form sends by it. */
export function useProductForm(categoryId: number | null, unit: Unit | "", values: Values) {
  const query = useApiQuery(`category-template:${categoryId ?? 0}`, (signal) =>
    categoryId ? api.categoryTemplate(categoryId, signal) : Promise.resolve(null),
  );
  // Data of the previous category is not shown while the next one loads.
  const ready = query.status === "success";
  const template = ready ? query.data : null;
  return {
    query,
    ready,
    template,
    unit: ready ? allowedUnit(template, unit) : unit,
    values: applicable(template, values),
    leftOver: ready ? leftOver(template, values) : 0,
  };
}

export type ProductFormState = ReturnType<typeof useProductForm>;
