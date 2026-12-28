"use client";

import { api } from "@/lib/api";
import { useState } from "react";
import { allowedUnit, applicable, leftOverCodes, type Values } from "@/lib/characteristics";
import { useApiQuery } from "@/hooks/useApiQuery";
import type { CategoryTemplate, Unit } from "@/types/api";

type Named = { name_kk: string; name_ru: string };

/** The template of the chosen category and what the form sends by it. */
export function useProductForm(categoryId: number | null, unit: Unit | "", values: Values) {
  const query = useApiQuery(`category-template:${categoryId ?? 0}`, (signal) =>
    categoryId ? api.categoryTemplate(categoryId, signal) : Promise.resolve(null),
  );
  // Data of the previous category is not shown while the next one loads.
  const ready = query.status === "success";
  const template = ready ? query.data : null;
  // Names of the characteristics of every category chosen so far: the warning
  // about values another category does not use names them (K2A.6).
  const [names, setNames] = useState<Record<string, Named>>({});
  const [seen, setSeen] = useState<CategoryTemplate | null>(null);
  if (template && template !== seen) {
    setSeen(template);
    setNames((prev) => ({ ...prev, ...Object.fromEntries(template.attributes.map((f) => [f.code, { name_kk: f.name_kk, name_ru: f.name_ru }])) }));
  }
  const left = ready ? leftOverCodes(template, values) : [];
  return {
    query,
    ready,
    template,
    unit: ready ? allowedUnit(template, unit) : unit,
    values: applicable(template, values),
    leftOver: left.length,
    /** The same values by name; null when a name is not known. */
    leftOverNames: left.every((code) => names[code]) ? left.map((code) => names[code]!) : null,
  };
}

export type ProductFormState = ReturnType<typeof useProductForm>;
