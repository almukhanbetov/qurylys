import type { Metadata } from "next";
import type { ReactNode } from "react";
import { redirect } from "next/navigation";
import { getI18n } from "@/lib/i18n/server";
import { getMe } from "@/lib/session";

export const dynamic = "force-dynamic";

export async function generateMetadata(): Promise<Metadata> {
  const { t } = await getI18n();
  return { title: t.account.title, robots: { index: false } };
}

/**
 * Hides the cabinet from anonymous visitors; every permission is enforced by the API.
 * The frame comes from the nested layouts: (work) for the company cabinets,
 * admin for administration (the SA cabinet in an SA session).
 */
export default async function AccountLayout({ children }: { children: ReactNode }) {
  const me = await getMe();
  if (!me) redirect("/login?next=/account");
  return children;
}
