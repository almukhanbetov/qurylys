import type { ReactNode } from "react";
import { redirect } from "next/navigation";
import { getMe } from "@/lib/session";
import { CabinetFrame } from "@/features/account/CabinetFrame";

/** Company cabinets: the frame follows the active company (see CabinetFrame). */
export default async function WorkLayout({ children }: { children: ReactNode }) {
  const me = await getMe();
  if (!me) redirect("/login?next=/account");
  return <CabinetFrame me={me}>{children}</CabinetFrame>;
}
