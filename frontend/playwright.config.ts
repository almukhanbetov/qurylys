import { defineConfig } from "@playwright/test";

/**
 * Visual regression of the approved pages (docs/testing/visual.md). Runs only
 * locally against the demo-data stand; CI does not run it.
 */
export default defineConfig({
  testDir: "e2e",
  // Clears the test accounts' sign-in limits on the local stand only (VISUAL_DATABASE_URL).
  globalSetup: "./e2e/global-setup.ts",
  snapshotPathTemplate: "{testDir}/__screenshots__/{platform}/{arg}{ext}",
  fullyParallel: true,
  workers: 4,
  reporter: [["list"]],
  expect: {
    // Antialiasing differs a little between runs; real layout changes are far larger.
    toHaveScreenshot: { maxDiffPixelRatio: 0.002, animations: "disabled", caret: "hide" },
  },
  use: {
    baseURL: process.env.VISUAL_BASE_URL ?? "http://localhost:3193",
    browserName: "chromium",
    launchOptions: process.env.PLAYWRIGHT_CHROMIUM_PATH ? { executablePath: process.env.PLAYWRIGHT_CHROMIUM_PATH } : {},
  },
});
