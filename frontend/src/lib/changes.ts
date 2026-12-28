// "Before / after" of a supplier's change request (K2A.3): the moderator sees
// only what the request changes in the card.

/** A field: its name, the card's value and the request's value, as people read them. */
export type ChangeRow = [label: string, before: string, after: string];

/** Only the changed fields. Spaces around the text do not count. */
export function changedRows(rows: ChangeRow[]): ChangeRow[] {
  return rows.filter(([, before, after]) => before.trim() !== after.trim());
}

/**
 * Two lists of label and value (characteristics, details) as rows: the labels
 * of the request in their order, then those only the card has.
 */
export function pairRows(before: [string, string][], after: [string, string][]): ChangeRow[] {
  const old = new Map(before);
  const rows: ChangeRow[] = after.map(([label, v]) => [label, old.get(label) ?? "", v]);
  const seen = new Set(after.map(([label]) => label));
  for (const [label, v] of before) if (!seen.has(label)) rows.push([label, v, ""]);
  return changedRows(rows);
}

/** Photos change when their set or order does. */
export function samePhotos(a: number[], b: number[]): boolean {
  return a.length === b.length && a.every((id, i) => id === b[i]);
}
