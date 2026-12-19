import type { ReactNode } from "react";
import { MarketplaceFrame } from "@/components/layout/MarketplaceFrame";

export default function PublicLayout({ children }: { children: ReactNode }) {
  return <MarketplaceFrame>{children}</MarketplaceFrame>;
}
