import { redirect } from "next/navigation";

/** A new company is registered on the business registration page. */
export default function Page() {
  redirect("/register");
}
