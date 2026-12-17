import type { IconName } from "@/components/ui/Icon";

/** Promotion types in tab order. The value is the ?type= parameter; "all" has none. */
export const PROMOTION_TABS = [
  { type: "all", icon: "grid" },
  { type: "raffle", icon: "gift" },
  { type: "discount", icon: "percent" },
  { type: "special", icon: "tag" },
  { type: "new", icon: "sparkle" },
  { type: "brand", icon: "shield" },
] as const satisfies { type: string; icon: IconName }[];

export type PromotionTab = (typeof PROMOTION_TABS)[number]["type"];

export function readTab(value: string | null): PromotionTab {
  return PROMOTION_TABS.find((t) => t.type === value)?.type ?? "all";
}
