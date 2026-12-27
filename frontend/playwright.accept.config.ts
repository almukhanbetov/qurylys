import { defineConfig } from "@playwright/test";
import base from "./playwright.config";

/**
 * The walk through the manual acceptance scenarios (docs/testing/catalog-2.0-acceptance.md)
 * on the acceptance stand only (scripts/acceptance.sh walk): it changes the
 * stand data, so the script saves the database first. No limits cleaner: that
 * one works only on the visual stand.
 */
export default defineConfig({
  ...base,
  testDir: "e2e-accept",
  globalSetup: undefined,
  fullyParallel: false,
  workers: 1,
  retries: 0,
  timeout: 120_000,
  reporter: [["list"], ["json", { outputFile: process.env.ACCEPT_RESULTS ?? "accept-results.json" }]],
});
