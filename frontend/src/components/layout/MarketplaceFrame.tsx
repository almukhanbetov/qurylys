import type { ReactNode } from "react";
import { Header } from "./Header";
import { Footer } from "./Footer";

/**
 * Marketplace chrome: header with the main menu, the page, footer. Used by the
 * (public) layout and by cabinets that keep the marketplace look (buyer, MRX,
 * administration); the supplier cabinet has its own layout.
 */
export function MarketplaceFrame({ children }: { children: ReactNode }) {
  return (
    <div className="flex min-h-screen flex-col">
      <Header />
      <main className="flex-1">{children}</main>
      <Footer />
    </div>
  );
}
