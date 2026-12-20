import { readFileSync, existsSync, mkdirSync } from "node:fs";
import { expect, test, type Browser } from "@playwright/test";

/**
 * Screenshots for reports, not a test of the pages (scripts/shots.sh): every
 * page of SHOTS_PAGES in Russian and Kazakh, desktop 1440×900 and phone
 * 390×844, into SHOTS_OUT. SHOTS_AS=sa signs in as the stand's SA (one code
 * from VISUAL_OUTBOX, never printed); guest opens the pages without a session.
 * Not run by test:visual or test:flow.
 */
const pages = (process.env.SHOTS_PAGES ?? "")
  .split(",")
  .map((p) => p.trim())
  .filter(Boolean)
  .map((p): [string, string] => {
    const at = p.indexOf("=");
    if (at > 0) return [p.slice(0, at), p.slice(at + 1)];
    return [p.replace(/[^a-z0-9]+/gi, "-").replace(/^-|-$/g, "") || "home", p];
  });
const OUT = process.env.SHOTS_OUT ?? "shots";
const SA = "sa-test@visual.test";
const VARIANTS = [
  ["desktop", "ru", { width: 1440, height: 900 }],
  ["desktop", "kk", { width: 1440, height: 900 }],
  ["mobile", "ru", { width: 390, height: 844 }],
  ["mobile", "kk", { width: 390, height: 844 }],
] as const;

function codes(): string[] {
  const file = process.env.VISUAL_OUTBOX!;
  if (!existsSync(file)) return [];
  return readFileSync(file, "utf8").split("\n").filter(Boolean)
    .map((l) => JSON.parse(l) as { to?: string; code?: string }).filter((m) => m.to === SA && m.code).map((m) => m.code!);
}

async function signInSA(browser: Browser) {
  const context = await browser.newContext();
  const page = await context.newPage();
  const before = codes().length;
  await page.goto("/login", { waitUntil: "networkidle" });
  await page.locator("#login-contact").fill(SA);
  await page.locator("#login-password").fill(process.env.VISUAL_PASSWORD!);
  await page.locator("#login-role").fill("SA");
  await page.locator("main form button[type=submit]").click();
  await page.locator("input[autocomplete=one-time-code]").waitFor();
  await expect.poll(() => codes().length).toBeGreaterThan(before);
  await page.locator("input[autocomplete=one-time-code]").fill(codes().at(-1)!);
  await page.locator("main form button[type=submit]").click();
  await page.waitForURL(/\/account\/admin$/);
  const state = await context.storageState();
  await context.close();
  return state;
}

test("screenshots", async ({ browser }) => {
  test.setTimeout(60_000 + pages.length * 30_000);
  expect(pages.length, "SHOTS_PAGES is empty").toBeGreaterThan(0);
  mkdirSync(OUT, { recursive: true });
  const state = process.env.SHOTS_AS === "sa" ? await signInSA(browser) : undefined;
  for (const [kind, locale, viewport] of VARIANTS) {
    const context = await browser.newContext({ storageState: state, viewport });
    await context.addCookies([{ name: "qurylys_locale", value: locale, url: test.info().project.use.baseURL! }]);
    const page = await context.newPage();
    for (const [name, path] of pages) {
      await page.goto(path, { waitUntil: "networkidle" });
      await page.mouse.move(0, 0);
      await page.screenshot({ path: `${OUT}/${name}-${kind}-${locale}.png`, fullPage: true });
    }
    await context.close();
  }
});
