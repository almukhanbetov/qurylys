import { SettingsView } from "@/features/super-admin/SettingsView";

/** The frontend version is read on the server at request time (APP_VERSION from the release). */
export default function Page() {
  return <SettingsView frontendVersion={process.env.APP_VERSION ?? ""} />;
}
