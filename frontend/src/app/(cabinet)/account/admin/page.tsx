import { getMe } from "@/lib/session";
import { AdminHome } from "@/features/admin/AdminHome";
import { SADashboard } from "@/features/super-admin/SADashboard";

/** SA session: the SA dashboard; catalogue staff: their sections. */
export default async function Page() {
  const me = await getMe();
  return me?.platform_roles.includes("sa") ? <SADashboard /> : <AdminHome />;
}
