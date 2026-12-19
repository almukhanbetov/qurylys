import { expect, test, type Browser, type BrowserContext, type Page } from "@playwright/test";

/**
 * Supplier cabinet (docs/testing/visual.md, «Кабинет поставщика»). Signs in as
 * the test owner and employee from e2e/fixtures/visual-cabinet.sql. Their
 * password is never stored: it comes from VISUAL_PASSWORD, the one given to
 * `admin create` when the stand was built.
 */
const OWNER = "cabinet-owner@visual.test";
const EMPLOYEE = "cabinet-employee@visual.test";

type State = Awaited<ReturnType<BrowserContext["storageState"]>>;
const sessions = new Map<string, State>();

/** One sign-in per account and run: the API limits repeated logins (429). */
async function signIn(browser: Browser, contact: string) {
  const password = process.env.VISUAL_PASSWORD;
  if (!password) throw new Error("VISUAL_PASSWORD is not set: the cabinet tests sign in as the stand users (docs/testing/visual.md)");
  const context = await browser.newContext();
  const page = await context.newPage();
  await page.goto("/login", { waitUntil: "networkidle" });
  await page.locator("#login-contact").fill(contact);
  await page.locator("#login-password").fill(password);
  await page.locator("main form button[type=submit]").click();
  await page.waitForURL(/\/account/);
  sessions.set(contact, await context.storageState());
  await context.close();
}

async function open(browser: Browser, contact: string, locale: "kk" | "ru", viewport: { width: number; height: number }, path = "/account", collapsed = false) {
  const context = await browser.newContext({ storageState: sessions.get(contact), viewport });
  const url = test.info().project.use.baseURL!;
  await context.addCookies([
    { name: "qurylys_locale", value: locale, url },
    ...(collapsed ? [{ name: "qurylys_sidebar", value: "collapsed", url }] : []),
  ]);
  const page = await context.newPage();
  await page.goto(path, { waitUntil: "networkidle" });
  await page.evaluate(() => document.fonts.ready);
  return page;
}

const DESKTOP = { width: 1440, height: 900 };
const MOBILE = { width: 390, height: 844 };

const menu = (page: Page) => page.getByRole("complementary", { name: /Меню кабинета поставщика|Жеткізуші кабинетінің мәзірі/ });

test.describe("supplier cabinet", () => {
  // One worker, so each account signs in once.
  test.describe.configure({ mode: "serial" });
  test.beforeAll(async ({ browser }) => {
    await signIn(browser, OWNER);
    await signIn(browser, EMPLOYEE);
  });

  test("owner home 1440 ru", async ({ browser }) => {
    const page = await open(browser, OWNER, "ru", DESKTOP);
    await expect(menu(page).locator("a[href='/account']")).toHaveAttribute("aria-current", "page");
    await expect(menu(page).locator("a[href='/account/offers/new']")).toBeVisible();
    // The marketplace header and footer are not part of the supplier layout.
    await expect(page.locator("footer")).toHaveCount(0);
    await expect(page).toHaveScreenshot("cabinet-owner-home-desktop-ru.png", { fullPage: true });
  });

  test("owner home 390 kk", async ({ browser }) => {
    const page = await open(browser, OWNER, "kk", MOBILE);
    await expect(page).toHaveScreenshot("cabinet-owner-home-mobile-kk.png", { fullPage: true });
  });

  test("owner drafts 1440 ru", async ({ browser }) => {
    const page = await open(browser, OWNER, "ru", DESKTOP, "/account/offers?filter=draft");
    await expect(menu(page).locator("a[href='/account/offers?filter=draft']")).toHaveAttribute("aria-current", "page");
    await expect(page).toHaveScreenshot("cabinet-owner-drafts-desktop-ru.png", { fullPage: true });
  });

  test("owner collapsed menu 1440 ru", async ({ browser }) => {
    const page = await open(browser, OWNER, "ru", DESKTOP, "/account", true);
    await expect(page).toHaveScreenshot("cabinet-owner-collapsed-desktop-ru.png");
  });

  test("employee home 1440 ru", async ({ browser }) => {
    const page = await open(browser, EMPLOYEE, "ru", DESKTOP);
    // Decision N2: offers and catalogue requests are managed by the owner only.
    await expect(menu(page).locator("a[href='/account/offers/new']")).toHaveCount(0);
    await expect(menu(page).locator("a[href='/account/catalog-requests']")).toHaveCount(0);
    await expect(page).toHaveScreenshot("cabinet-employee-home-desktop-ru.png", { fullPage: true });
  });
});
