// Supplier cabinet logic without React: counters, list filters, today's tasks,
// the active menu item and the demo-mode guard. Everything here is computed
// from data the API already returns; nothing is invented.

/** Fields of a seller offer the cabinet needs (see SellerOffer in types/api). */
export type OfferLike = {
  owner_state: "draft" | "published" | "hidden";
  public: boolean;
  stock_quantity: string;
  reasons: readonly string[];
  seller_sku: string;
  updated_at: string;
  card: { name_kk: string; name_ru: string; catalog_no: string; gtin: string };
};

export const OFFER_FILTERS = ["published", "draft", "hidden", "public", "out_of_stock"] as const;
export type OfferFilter = (typeof OFFER_FILTERS)[number];

export function isOfferFilter(v: string | null | undefined): v is OfferFilter {
  return !!v && (OFFER_FILTERS as readonly string[]).includes(v);
}

/** Zero stock: "0", "0.000" and the like. Stock is an exact decimal string. */
export function outOfStock(stock: string): boolean {
  return /^0*(\.0*)?$/.test(stock.trim()) || stock.trim() === "";
}

export function matchesFilter(o: OfferLike, f: OfferFilter): boolean {
  switch (f) {
    case "published":
    case "draft":
    case "hidden":
      return o.owner_state === f;
    case "public":
      return o.public;
    case "out_of_stock":
      return outOfStock(o.stock_quantity);
  }
}

/** Case-insensitive search by both names, the catalogue number, GTIN and the seller's article. */
export function matchesQuery(o: OfferLike, q: string): boolean {
  const needle = q.trim().toLocaleLowerCase();
  if (!needle) return true;
  return [o.card.name_kk, o.card.name_ru, o.card.catalog_no, o.card.gtin, o.seller_sku].some((v) =>
    v.toLocaleLowerCase().includes(needle),
  );
}

export type OfferCounts = { total: number; published: number; public: number; draft: number; hidden: number; out_of_stock: number };

export function countOffers(items: readonly OfferLike[]): OfferCounts {
  const c: OfferCounts = { total: items.length, published: 0, public: 0, draft: 0, hidden: 0, out_of_stock: 0 };
  for (const o of items) {
    c[o.owner_state]++;
    if (o.public) c.public++;
    if (outOfStock(o.stock_quantity)) c.out_of_stock++;
  }
  return c;
}

/** The latest changed offers first. */
export function recentOffers<T extends OfferLike>(items: readonly T[], n: number): T[] {
  return [...items].sort((a, b) => b.updated_at.localeCompare(a.updated_at)).slice(0, n);
}

export type Verification = "none" | "draft" | "in_review" | "needs_changes" | "approved" | "rejected" | "reverification";

export type TaskKey =
  | "verifyNone" | "verifyDraft" | "verifyChanges" | "verifyReview" | "verifyRejected" | "reverification"
  | "drafts" | "blocked" | "stock" | "requests" | "firstOffer" | "invitations";

export type Task = { key: TaskKey; n: number; href: string };

/**
 * Today's tasks from real state. `requests` is null for an employee: the
 * catalogue requests are the owner's (the API answers 403 to others).
 */
export function supplierTasks(input: {
  owner: boolean;
  verification: Verification;
  offers: readonly OfferLike[];
  requests: readonly { status: string }[] | null;
  invitations: number;
}): Task[] {
  const tasks: Task[] = [];
  const v = input.verification;
  const verify: Partial<Record<Verification, TaskKey>> = {
    none: "verifyNone", draft: "verifyDraft", needs_changes: "verifyChanges", in_review: "verifyReview",
    rejected: "verifyRejected", reverification: "reverification",
  };
  const vk = verify[v];
  // Only the owner submits and edits the verification request (verification.editable is owner-only).
  if (vk && input.owner) tasks.push({ key: vk, n: 0, href: "/account/verification" });
  if (input.owner) {
    if (input.offers.length === 0) tasks.push({ key: "firstOffer", n: 0, href: "/account/offers/new" });
    const drafts = input.offers.filter((o) => o.owner_state === "draft").length;
    if (drafts > 0) tasks.push({ key: "drafts", n: drafts, href: "/account/offers?filter=draft" });
    // Published by the owner but not shown: something the owner can see and fix.
    const blocked = input.offers.filter((o) => o.owner_state === "published" && !o.public && o.reasons.length > 0).length;
    if (blocked > 0) tasks.push({ key: "blocked", n: blocked, href: "/account/offers?filter=published" });
    const empty = input.offers.filter((o) => o.owner_state === "published" && outOfStock(o.stock_quantity)).length;
    if (empty > 0) tasks.push({ key: "stock", n: empty, href: "/account/offers?filter=out_of_stock" });
    const fix = (input.requests ?? []).filter((r) => r.status === "needs_changes").length;
    if (fix > 0) tasks.push({ key: "requests", n: fix, href: "/account/catalog-requests?status=needs_changes" });
  }
  if (input.invitations > 0) tasks.push({ key: "invitations", n: input.invitations, href: "/account/invitations" });
  return tasks;
}

/**
 * The menu item that matches the current address best: the longest matching
 * path, and a link with a query only when every parameter matches. A plain
 * link is not active while the address carries a filter another item has.
 */
export function activeHref(hrefs: readonly string[], pathname: string, search: URLSearchParams): string | null {
  let best: string | null = null;
  let bestScore = -1;
  for (const href of hrefs) {
    const [path = "", query = ""] = href.split("?");
    const params = new URLSearchParams(query);
    let score = -1;
    if (query) {
      if (pathname !== path) continue;
      let ok = true;
      params.forEach((value, key) => {
        if (search.get(key) !== value) ok = false;
      });
      if (!ok) continue;
      score = 10_000 + path.length;
    } else if (pathname === path) {
      score = 1_000 + path.length;
    } else if (path !== "/account" && pathname.startsWith(path + "/")) {
      score = path.length;
    }
    if (score > bestScore) {
      best = href;
      bestScore = score;
    }
  }
  return best;
}

const LOOPBACK = new Set(["localhost", "127.0.0.1", "[::1]", "::1"]);

/**
 * Demo blocks of the supplier cabinet (orders, sales, top products) are shown
 * only on a local stand: the build flag NEXT_PUBLIC_CABINET_DEMO=1 and a
 * loopback address together. The production image never receives the flag
 * (Dockerfile has no such ARG, .dockerignore drops .env files), and the address
 * check keeps the demo off any real domain even if a build had it.
 */
export function cabinetDemoAllowed(flag: string | undefined, hostname: string): boolean {
  return flag === "1" && LOOPBACK.has(hostname);
}

/** Cookie with the sidebar state ("collapsed" or "open"), read by the layout for the first render. */
export const SIDEBAR_COOKIE = "qurylys_sidebar";
