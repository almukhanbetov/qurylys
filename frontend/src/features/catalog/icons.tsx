import type { CategoryNode } from "@/types/api";

// One line style for all catalogue icons: 24×24, the same stroke as ui/Icon.
const paths = {
  box: "M21 8l-9-5-9 5 9 5 9-5zM3 8v8l9 5 9-5V8M12 13v8",
  sack: "M6 4h12l1.5 2L18 8c1 4 1 8 0 13H6C5 16 5 12 6 8L4.5 6zM6 8h12M9 13h6M9 16.5h6",
  brick: "M3 14h8.5v6H3zM12.5 14H21v6h-8.5zM7.75 7h8.5v6h-8.5z",
  faucet: "M9 4h7M12.5 4v4M4 8h11a5 5 0 0 1 5 5v2h-4v-2a1 1 0 0 0-1-1H4zM2.5 6.5v7M18 18.5v2",
  drill: "M3 6h11v6H3zM14 7.5h3v3h-3M17 9h5M5.5 12L4 20h5l1-8",
  plug: "M9 3v5M15 3v5M6 8h12v3a6 6 0 0 1-12 0zM12 17v4",
  beam: "M5 4h14v3h-5v10h5v3H5v-3h5V7H5z",
  boards: "M3 17l13-4 5 2-13 4zM3 17v2.5l5 2V19M8 21.5l13-4V15M3 9l13-4 5 2-13 4zM3 9v2.5l5 2V11M8 13.5l13-4V7",
  bolt: "M7 3h10l1.5 2.5L17 8H7L5.5 5.5zM9.5 8v11l2.5 2 2.5-2V8M9.5 12l5-1.5M9.5 15l5-1.5M9.5 18l5-1.5",
  roller: "M4 4h13v5H4zM17 6.5h3.5V12H12v3M10.5 15h3v6h-3z",
  insulation: "M3 5h18v14H3zM3 12c1.5-3.5 3-3.5 4.5 0s3 3.5 4.5 0 3-3.5 4.5 0 3 3.5 4.5 0",
  steam: "M4 14h16l-1.5 6h-13zM8 11c-1.5-1.5 1.5-3 0-5M12 11c-1.5-1.5 1.5-3 0-5M16 11c-1.5-1.5 1.5-3 0-5",
  mixer: "M7 4l9 3-2 9H6L4 8zM16 7l4-2M6 16l-2 5M14 16l3 5M4 8l11.3 3",
  helmet: "M3 17h18v2.5H3zM5 17v-3a7 7 0 0 1 14 0v3M10 12V6h4v6",
  door: "M6 21V3h12v18M3.5 21h17M14.5 12v1.5",
  window: "M4 3h16v18H4zM12 3v18M4 12h16",
  ladder: "M8 3v18M16 3v18M8 7h8M8 12h8M8 17h8",
  tiles: "M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z",
  scaffold: "M5 3v18M19 3v18M3 8h18M3 15h18M5 8l14 7M5 15l14-7",
  radiator: "M4 6h16v12H4zM8 6v12M12 6v12M16 6v12M6 18v3M18 18v3",
  tree: "M12 21v-9M12 16l3-2.5M7.5 15a4.5 4.5 0 0 1-1-8.8 5.5 5.5 0 0 1 11 0 4.5 4.5 0 0 1-1 8.8zM6 21h12",
  road: "M8 4L3 20M16 4l5 16M12 5v3M12 11v3M12 17v3",
  roof: "M2 12l10-8 10 8M5 10v10h14V10",
  camera: "M3.5 7.5l12.5-4 2 6-12.5 4zM17 6.5l4 .5-1 3.5-2-1M9.5 12.3V17H4M4 14v6",
  fan: "M12 10.2a1.8 1.8 0 1 0 0 3.6 1.8 1.8 0 0 0 0-3.6zM11.5 10.2C8.5 7 9.5 3 12.5 3s3.5 4 1 7.5M13.8 12.3c4.3-.8 7.2 1.7 6 4.2s-5 1.2-6.8-2.8M10.5 13.2c-1.5 4.1-5 5.1-6.8 2.7s.7-5.4 6.5-4.6",
  pipe: "M3 6h4v6H3zM7 7.5h6a4 4 0 0 1 4 4V16M7 10.5h5.5a1 1 0 0 1 1 1V16M12 16h6.5v4H12z",
  tube: "M8 8h8v13H8zM10.5 8l1-5h1l1 5M8 12h8",
  hammer: "M13.5 8.5L4 18l2.5 2.5L16 11M10.5 5.5L14 3l7 7-2.5 2.5-2-1.5z",
  ruler: "M3 16L16 3l5 5L8 21zM7 12l2 2M10 9l3 3M13 6l2 2",
  bath: "M3 12h18v2a5 5 0 0 1-5 5H8a5 5 0 0 1-5-5zM6 12V6a2.5 2.5 0 0 1 5 0M7 19l-1 2M17 19l1 2",
  bulb: "M9.5 18.5h5M10.5 21h3M12 3a6 6 0 0 0-3.5 10.9c.9.7 1 1.4 1 2.1h5c0-.7.1-1.4 1-2.1A6 6 0 0 0 12 3z",
  panel: "M4 4h16v16H4zM12 4v16",
  factory: "M3 21V10l6 4v-4l6 4V4h6v17zM7 17.5h2M12 17.5h2M17 17.5h1",
  // Page controls.
  truck: "M2 6h12v10H2zM14 9h4l4 4v3h-8M6.5 19a2 2 0 1 0 0-4 2 2 0 0 0 0 4zM17.5 19a2 2 0 1 0 0-4 2 2 0 0 0 0 4z",
  list: "M4 5h16v6H4zM4 14h16v6H4z",
  columns: "M4 4h7v16H4zM13 4h7v16h-7z",
  barcode: "M4 5v14M7 5v14M10.5 5v14M13 5v14M17 5v14M20 5v14",
  filter: "M4 6h16M7 12h10M10 18h4",
  sparkle: "M12 3l2.2 6.8L21 12l-6.8 2.2L12 21l-2.2-6.8L3 12l6.8-2.2z",
  trophy: "M8 4h8v6a4 4 0 0 1-8 0zM8 6H4.5c0 3 1.5 4.5 3.7 4.7M16 6h3.5c0 3-1.5 4.5-3.7 4.7M12 14v4M8 20.5h8M9.5 18h5",
  check: "M5 12.5l4.5 4.5L19 7.5",
} as const;

export type CatalogIconName = keyof typeof paths;

/** By slug; a category without its own entry takes the icon of its nearest parent. */
const bySlug: Record<string, CatalogIconName> = {
  "bath-sauna": "steam",
  "building-materials": "brick",
  "cement-dry-mixes": "sack",
  "construction-equipment": "mixer",
  "construction-fasteners": "bolt",
  "construction-inventory": "helmet",
  "doors-windows-stairs": "door",
  "electrical-equipment": "plug",
  "finishing-materials": "tiles",
  "formwork-scaffolding": "scaffold",
  "heating-systems": "radiator",
  insulation: "insulation",
  "landscaping-improvement": "tree",
  "paints-coatings": "roller",
  plumbing: "faucet",
  "road-construction-infrastructure": "road",
  roofing: "roof",
  "security-systems": "camera",
  tools: "drill",
  "ventilation-systems": "fan",
  "water-supply": "pipe",
  // Subcategories whose purpose differs from the parent's icon.
  "foams-sealants-adhesives": "tube",
  "tile-leveling-system": "tiles",
  "cement-sand-aggregates": "sack",
  "construction-mixes": "sack",
  metal: "beam",
  "wood-products": "boards",
  "drywall-accessories": "panel",
  "insulation-materials": "insulation",
  "construction-tapes-meshes": "scaffold",
  "wall-materials": "brick",
  drywall: "panel",
  "windows-accessories": "window",
  "stairs-ladders-accessories": "ladder",
  "construction-lights-lighting": "bulb",
  "outdoor-lighting": "bulb",
  "floor-coverings": "boards",
  "wall-finishing": "roller",
  "bathtubs-accessories": "bath",
  "measuring-tools": "ruler",
  "hand-tools": "hammer",
  "sauna-bath-doors": "door",
};

/** Icon of every category of the tree, by slug. */
export function categoryIcons(nodes: CategoryNode[], parent: CatalogIconName = "box", out = new Map<string, CatalogIconName>()) {
  for (const n of nodes) {
    const icon = bySlug[n.slug] ?? parent;
    out.set(n.slug, icon);
    categoryIcons(n.children, icon, out);
  }
  return out;
}

export function CatalogIcon({ name, className = "h-5 w-5" }: { name: CatalogIconName; className?: string }) {
  return (
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={1.6}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      className={`shrink-0 ${className}`}
    >
      <path d={paths[name]} />
    </svg>
  );
}
