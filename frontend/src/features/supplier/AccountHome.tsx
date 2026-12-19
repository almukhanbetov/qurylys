"use client";

import { Overview } from "@/features/account/Overview";
import { useActiveCompany } from "@/features/account/MeContext";
import { SupplierHome } from "./SupplierHome";

/** /account: the supplier home page for a supplier company, the overview for everyone else. */
export function AccountHome() {
  const company = useActiveCompany();
  return company?.is_supplier ? <SupplierHome /> : <Overview />;
}
