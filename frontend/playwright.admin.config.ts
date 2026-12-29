import { defineConfig } from "@playwright/test";
import accept from "./playwright.accept.config";

/**
 * The catalog admin walk (e2e-admin/) on the admin stand only
 * (STAND=admin scripts/acceptance.sh walk, make admin-walk): it changes the
 * stand data, so the script saves the database first.
 */
export default defineConfig({ ...accept, testDir: "e2e-admin" });
