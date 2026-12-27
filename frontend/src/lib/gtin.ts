// The GTIN choice of a catalog request form (site; the app repeats it in
// flutter features/catalog_requests). A request has no mark of «GTIN нет» other
// than its reason (catalog_requests.no_gtin_reason), so the reason is asked for
// already when a draft is saved: the reopened draft then shows the same choice.
// The rule of the server is not changed: without a GTIN a request is sent only
// with a reason and only in a category whose template allows it (T1).

export type GtinFields<K extends string = string> = {
  gtin: string | null;
  gtin_source_kind: K | null;
  gtin_source: string;
  no_gtin_reason: string;
};

/** «GTIN нет» was chosen in the saved request. */
export const noGtinChosen = (saved: { no_gtin_reason: string }) => saved.no_gtin_reason.trim() !== "";

/**
 * What the form sends: without a GTIN the GTIN fields are cleared and the
 * reason is required; with a GTIN the reason is cleared. The error code is
 * the server's.
 */
export function gtinFields<K extends string>(f: GtinFields<K>, withoutGtin: boolean): GtinFields<K> | { error: "invalid_no_gtin_reason" } {
  if (!withoutGtin) return { gtin: f.gtin, gtin_source_kind: f.gtin_source_kind, gtin_source: f.gtin_source, no_gtin_reason: "" };
  if (!f.no_gtin_reason.trim()) return { error: "invalid_no_gtin_reason" };
  return { gtin: null, gtin_source_kind: null, gtin_source: "", no_gtin_reason: f.no_gtin_reason };
}
