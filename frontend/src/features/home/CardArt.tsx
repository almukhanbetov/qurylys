/** Small drawings for the quick links: one flat style, only the project colours. */
export type ArtName = "materials" | "percent" | "warehouse" | "truck" | "robot";

const art = {
  materials: (
    <>
      <path className="fill-brand-200" d="M8 76h84v6H8z" />
      <path className="fill-brand-700" d="M14 48h34l3 5-2 10 2 13H11l2-13-2-10z" />
      <path className="fill-brand-500" d="M14 48h34l3 5H11z" />
      <path className="fill-white" d="M20 59h22v10H20z" />
      <path className="fill-brand-600" d="M22 20h34l3 5-2 10 2 13H19l2-13-2-10z" />
      <path className="fill-brand-400" d="M22 20h34l3 5H19z" />
      <path className="fill-white" d="M28 31h22v10H28z" />
      <path className="fill-accent-400" d="M57 62h17v13H57zM76 62h14v13H76zM62 48h17v12H62z" />
    </>
  ),
  percent: (
    <>
      <path className="fill-brand-200" d="M18 79h64v5H18z" />
      <path className="fill-brand-700" d="M81.0 48.0L75.1 54.7L76.8 63.5L68.4 66.4L65.5 74.8L56.7 73.1L50.0 79.0L43.3 73.1L34.5 74.8L31.6 66.4L23.2 63.5L24.9 54.7L19.0 48.0L24.9 41.3L23.2 32.5L31.6 29.6L34.5 21.2L43.3 22.9L50.0 17.0L56.7 22.9L65.5 21.2L68.4 29.6L76.8 32.5L75.1 41.3z" />
      <path className="stroke-white" d="M61 35L39 61" strokeWidth="6" strokeLinecap="round" />
      <circle className="stroke-accent-400" cx="39" cy="39" r="5" strokeWidth="4.5" fill="none" />
      <circle className="stroke-accent-400" cx="61" cy="57" r="5" strokeWidth="4.5" fill="none" />
    </>
  ),
  warehouse: (
    <>
      <path className="fill-brand-200" d="M4 77h92v6H4z" />
      <path className="fill-brand-600" d="M10 40l40-20 40 20v37H10z" />
      <path className="fill-brand-800" d="M6 40l44-23 44 23-3 5-41-21L9 45z" />
      <path className="fill-brand-100" d="M24 48h52v29H24z" />
      <path className="fill-brand-300" d="M24 48h52v4H24zM24 55h52v2H24z" />
      <path className="fill-accent-400" d="M30 64h13v13H30zM45 64h13v13H45zM37 60h13v4H37z" />
      <path className="fill-brand-400" d="M60 66h12v11H60z" />
    </>
  ),
  truck: (
    <>
      <path className="fill-brand-200" d="M2 78h96v5H2z" />
      <path className="fill-brand-600" d="M6 32h52v36H6z" />
      <path className="fill-brand-400" d="M6 32h52v6H6z" />
      <path className="fill-accent-400" d="M61 42h17l14 14v12H61z" />
      <path className="fill-brand-100" d="M66 47h10l9 9H66z" />
      <path className="fill-brand-800" d="M6 66h86v5H6z" />
      <circle className="fill-brand-950" cx="24" cy="72" r="8.5" />
      <circle className="fill-brand-950" cx="77" cy="72" r="8.5" />
      <circle className="fill-brand-200" cx="24" cy="72" r="3.5" />
      <circle className="fill-brand-200" cx="77" cy="72" r="3.5" />
    </>
  ),
  robot: (
    <>
      <path className="fill-brand-200" d="M18 78h64v5H18z" />
      <path className="stroke-brand-700" d="M50 25V15" strokeWidth="4" strokeLinecap="round" />
      <circle className="fill-accent-400" cx="50" cy="13" r="5" />
      <rect className="fill-brand-700" x="23" y="24" width="54" height="36" rx="12" />
      <rect className="fill-brand-100" x="30" y="31" width="40" height="22" rx="8" />
      <circle className="fill-brand-900" cx="42" cy="41" r="4" />
      <circle className="fill-brand-900" cx="58" cy="41" r="4" />
      <path className="stroke-brand-900" d="M45 48q5 3 10 0" strokeWidth="2" strokeLinecap="round" fill="none" />
      <path className="fill-brand-500" d="M15 36h6v13h-6zM79 36h6v13h-6z" />
      <path className="fill-brand-600" d="M33 63h34a6 6 0 0 1 6 6v9H27v-9a6 6 0 0 1 6-6z" />
      <path className="fill-accent-400" d="M44 68h12v4H44z" />
    </>
  ),
} as const;

export function CardArt({ name, className }: { name: ArtName; className?: string }) {
  return (
    <svg viewBox="0 8 100 78" aria-hidden="true" className={className}>
      {art[name]}
    </svg>
  );
}
