import { defineConfig } from "@playwright/test";
import base from "./playwright.config";

/**
 * The SA functional flow (e2e-flow/). It changes the stand data, so it runs
 * apart from the visual suite and after it (docs/testing/visual.md).
 */
export default defineConfig({
  ...base,
  testDir: "e2e-flow",
  fullyParallel: false,
  workers: 1,
});
