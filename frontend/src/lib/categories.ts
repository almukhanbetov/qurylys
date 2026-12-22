import type { CategoryNode } from "../types/api";

/** From the main category to the given one; empty when it is not in the tree. */
export function categoryPath(nodes: CategoryNode[], id: number | null): CategoryNode[] {
  if (id === null) return [];
  for (const n of nodes) {
    if (n.id === id) return [n];
    const rest = categoryPath(n.children, id);
    if (rest.length > 0) return [n, ...rest];
  }
  return [];
}

/** One list per step: the main categories, then the children of every chosen one. */
export function categorySteps(nodes: CategoryNode[], chosen: number[]): { items: CategoryNode[]; value: number | null }[] {
  const steps: { items: CategoryNode[]; value: number | null }[] = [];
  let items = nodes;
  for (let i = 0; items.length > 0; i++) {
    const picked = items.find((n) => n.id === chosen[i]);
    steps.push({ items, value: picked?.id ?? null });
    if (!picked) break;
    items = picked.children;
  }
  return steps;
}
