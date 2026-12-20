import { ModerationListView } from "@/features/catalog-requests/ModerationListView";

/** Catalogue moderation inside the administration frame; the old route stays. */
export default function Page() {
  return <ModerationListView base="/account/admin/catalog-moderation" />;
}
