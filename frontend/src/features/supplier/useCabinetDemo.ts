"use client";

import { useSyncExternalStore } from "react";
import { cabinetDemoAllowed } from "@/lib/cabinet";

const subscribe = () => () => {};

/** Demo blocks are allowed (lib/cabinet.ts, cabinetDemoAllowed); false on the server and on every real domain. */
export function useCabinetDemo(): boolean {
  return useSyncExternalStore(
    subscribe,
    () => cabinetDemoAllowed(process.env.NEXT_PUBLIC_CABINET_DEMO, window.location.hostname),
    () => false,
  );
}
