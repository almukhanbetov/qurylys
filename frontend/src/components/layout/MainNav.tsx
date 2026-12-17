"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useState } from "react";
import { useI18n } from "@/lib/i18n/client";
import { Icon, type IconName } from "@/components/ui/Icon";
import { MobileAccountActions } from "./AccountActions";

type Item = { href: string | null; label: string; icon: IconName; children?: { href: string; label: string; icon: IconName }[] };

function useItems(): Item[] {
  const { t } = useI18n();
  return [
    { href: "/", label: t.nav.home, icon: "home" },
    {
      href: "/catalog",
      label: t.nav.catalog,
      icon: "grid",
      children: [
        { href: "/categories", label: t.nav.categories, icon: "layers" },
        { href: "/brands", label: t.nav.brands, icon: "tag" },
      ],
    },
    { href: "/promotions", label: t.nav.promotions, icon: "percent" },
    { href: "/suppliers", label: t.nav.suppliers, icon: "store" },
    { href: "/delivery", label: t.nav.delivery, icon: "truck" },
    // No page yet: shown disabled with "soon".
    { href: null, label: t.nav.assistant, icon: "sparkle" },
  ];
}

const within = (pathname: string, href: string) => pathname === href || (href !== "/" && pathname.startsWith(`${href}/`));

/** A parent section stays highlighted on its child pages and on product pages. */
const isActive = (pathname: string, it: Item) =>
  it.href !== null &&
  (within(pathname, it.href) ||
    !!it.children?.some((c) => within(pathname, c.href)) ||
    (it.href === "/catalog" && within(pathname, "/products")));

const focus = "focus-visible:outline-2 focus-visible:outline-accent-400";
const tone = (active: boolean) => (active ? "bg-brand-100 text-brand-900" : "text-white hover:bg-white/10");

function SoonItem({ item, className }: { item: Item; className: string }) {
  const { t } = useI18n();
  return (
    <span aria-disabled="true" title={t.common.stageNotice} className={`${className} cursor-not-allowed text-brand-300`}>
      <Icon name={item.icon} className="h-5 w-5 shrink-0 md:hidden md:h-4 md:w-4 lg:block" />
      {item.label}
      <span className="rounded-full bg-white/10 px-1.5 py-0.5 text-[10px] font-bold uppercase">{t.common.soon}</span>
    </span>
  );
}

/** Desktop navigation row. */
export function MainNav() {
  const { t } = useI18n();
  const pathname = usePathname();
  const items = useItems();
  const base = "flex items-center gap-1.5 whitespace-nowrap rounded-lg px-2.5 py-1.5 text-sm font-medium lg:gap-2 lg:px-3.5 lg:py-2";
  const icon = "hidden h-4 w-4 shrink-0 lg:block";

  return (
    <nav aria-label={t.header.menu} className="hidden border-t border-white/10 md:block">
      <div className="mx-auto flex max-w-[1600px] items-center gap-1 px-4 py-1.5 sm:px-6">
        {items.map((it) => {
          if (it.href === null) return <SoonItem key={it.label} item={it} className={base} />;
          const active = isActive(pathname, it);
          if (it.children) return <NavGroup key={it.label} item={{ ...it, href: it.href }} active={active} pathname={pathname} base={base} icon={icon} />;
          return (
            <Link key={it.label} href={it.href} aria-current={active ? "page" : undefined} className={`${base} transition-colors ${focus} ${tone(active)}`}>
              <Icon name={it.icon} className={icon} />
              {it.label}
            </Link>
          );
        })}
      </div>
    </nav>
  );
}

/** A section link with a drop-down of its child pages: opens on hover, click and keyboard. */
function NavGroup({ item, active, pathname, base, icon }: { item: Item & { href: string }; active: boolean; pathname: string; base: string; icon: string }) {
  const { t } = useI18n();
  const [open, setOpen] = useState(false);
  const close = () => setOpen(false);

  return (
    <div
      className="relative"
      onPointerEnter={(e) => e.pointerType === "mouse" && setOpen(true)}
      onPointerLeave={(e) => e.pointerType === "mouse" && close()}
      onBlur={(e) => !e.currentTarget.contains(e.relatedTarget) && close()}
      onKeyDown={(e) => e.key === "Escape" && close()}
    >
      <div className={`flex items-center rounded-lg transition-colors ${tone(active)}`}>
        <Link href={item.href} onClick={close} aria-current={pathname === item.href ? "page" : undefined} className={`${base} pr-1 lg:pr-1.5 ${focus}`}>
          <Icon name={item.icon} className={icon} />
          {item.label}
        </Link>
        <button
          type="button"
          aria-expanded={open}
          aria-controls="catalog-menu"
          aria-label={t.nav.catalogMenu}
          // A mouse has already opened the menu by hovering.
          onClick={(e) => (e.nativeEvent as PointerEvent).pointerType === "mouse" ? setOpen(true) : setOpen((v) => !v)}
          className={`grid h-8 w-7 cursor-pointer place-items-center rounded-lg ${focus}`}
        >
          <Icon name="chevronDown" className={`h-4 w-4 transition-transform ${open ? "rotate-180" : ""}`} />
        </button>
      </div>
      <div id="catalog-menu" hidden={!open} className="absolute left-0 top-full z-40 w-56 pt-1">
        <ul className="rounded-xl border border-ink-100 bg-white p-1.5 shadow-lg">
          {item.children?.map((c) => (
            <li key={c.href}>
              <Link
                href={c.href}
                onClick={close}
                aria-current={within(pathname, c.href) ? "page" : undefined}
                className={`flex items-center gap-2.5 rounded-lg px-3 py-2.5 text-sm font-medium transition-colors focus-visible:outline-2 focus-visible:outline-brand-600 ${
                  within(pathname, c.href) ? "bg-brand-100 text-brand-900" : "text-ink-900 hover:bg-ink-50"
                }`}
              >
                <Icon name={c.icon} className="h-4 w-4 text-brand-700" />
                {c.label}
              </Link>
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}

/** Phone navigation: child pages are listed under their section. */
function MobileNavItems({ onNavigate }: { onNavigate: () => void }) {
  const pathname = usePathname();
  const items = useItems();
  const base = "flex min-h-12 items-center gap-3 rounded-lg px-3 text-base font-medium";

  return items.flatMap((it) => {
    if (it.href === null) return [<SoonItem key={it.label} item={it} className={base} />];
    // Here the children have their own rows, so only one row is highlighted.
    const active = isActive(pathname, it) && !it.children?.some((c) => within(pathname, c.href));
    return [
      <Link key={it.href} href={it.href} onClick={onNavigate} aria-current={active ? "page" : undefined} className={`${base} ${focus} ${tone(active)}`}>
        <Icon name={it.icon} className="h-5 w-5 shrink-0" />
        {it.label}
      </Link>,
      ...(it.children ?? []).map((c) => (
        <Link
          key={c.href}
          href={c.href}
          onClick={onNavigate}
          aria-current={within(pathname, c.href) ? "page" : undefined}
          className={`${base} ml-8 ${focus} ${tone(within(pathname, c.href))}`}
        >
          <Icon name={c.icon} className="h-5 w-5 shrink-0" />
          {c.label}
        </Link>
      )),
    ];
  });
}

/** Phone menu: a button in the header row; the panel drops below the sticky header. */
export function MobileMenu({ signedIn }: { signedIn: boolean }) {
  const { t } = useI18n();
  const [open, setOpen] = useState(false);
  const close = () => setOpen(false);

  return (
    <div className="md:hidden" onKeyDown={(e) => e.key === "Escape" && close()}>
      <button
        type="button"
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        aria-controls="mobile-menu"
        aria-label={t.header.menu}
        className="grid h-11 w-11 cursor-pointer place-items-center rounded-xl bg-white/10 focus-visible:outline-2 focus-visible:outline-accent-400"
      >
        <Icon name={open ? "close" : "menu"} className="h-6 w-6" />
      </button>
      <nav
        id="mobile-menu"
        aria-label={t.header.menu}
        hidden={!open}
        className="absolute inset-x-0 top-full max-h-[70vh] overflow-y-auto border-t border-white/10 bg-brand-900 px-4 py-2 shadow-lg"
      >
        <MobileNavItems onNavigate={close} />
        <MobileAccountActions signedIn={signedIn} onNavigate={close} />
      </nav>
    </div>
  );
}
