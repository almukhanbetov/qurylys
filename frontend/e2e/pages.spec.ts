import { expect, test, type Page } from "@playwright/test";

/**
 * Approved pages (docs/design-system.md, «Утверждённые страницы»). A failed
 * snapshot means the page looks different: fix the change, or, if the new look
 * is approved, update the snapshots with `npm run test:visual -- --update-snapshots`.
 */
const MARKETPLACE = ["/", "/catalog", "/categories", "/brands", "/suppliers", "/promotions", "/delivery", "/assistant", "/register"];
const AUTH = ["/login", "/register/account", "/forgot"];
/**
 * Detail pages: the first card of the list, so the test does not depend on ids.
 * Suppliers and brands come from e2e/fixtures/visual-stand.sql.
 */
const DETAILS = [
  ["/catalog", "/products/"],
  ["/suppliers", "/suppliers/"],
  ["/brands", "/brands/"],
] as const;

const VIEWPORTS = {
  desktop: { width: 1440, height: 900 },
  mobile: { width: 390, height: 844 },
};

async function open(page: Page, path: string, locale: "kk" | "ru") {
  await page.context().addCookies([{ name: "qurylys_locale", value: locale, url: test.info().project.use.baseURL! }]);
  await page.goto(path, { waitUntil: "networkidle" });
  // All images, lazy ones too, must be in place before a full-page snapshot.
  await page.evaluate(async () => {
    await document.fonts.ready;
    const wait = (i: HTMLImageElement) =>
      i.complete
        ? null
        : Promise.race([
            new Promise((r) => {
              i.addEventListener("load", r);
              i.addEventListener("error", r);
            }),
            new Promise((r) => setTimeout(r, 5000)),
          ]);
    document.querySelectorAll<HTMLImageElement>("img[loading=lazy]").forEach((i) => (i.loading = "eager"));
    await Promise.all([...document.images].map(wait));
  });
}

function name(path: string) {
  return path === "/" ? "home" : path.slice(1).replaceAll("/", "-");
}

test.describe("layouts", () => {
  for (const path of MARKETPLACE) {
    test(`marketplace layout ${path}`, async ({ page }) => {
      await open(page, path, "ru");
      await expect(page.locator("body > div > header nav").first()).toBeAttached();
      await expect(page.locator("footer")).toHaveCount(1);
    });
  }
  for (const path of AUTH) {
    test(`auth layout ${path}`, async ({ page }) => {
      await open(page, path, "ru");
      // The auth layout has its own light header: no marketplace menu, search or footer.
      await expect(page.locator("nav, footer, input[type=search]")).toHaveCount(0);
      await expect(page.getByRole("link", { name: "QURYLYS B2B" })).toHaveAttribute("href", "/");
      await expect(page.locator("main aside")).toBeAttached();
    });
  }
});

for (const [device, viewport] of Object.entries(VIEWPORTS)) {
  const locale = device === "desktop" ? "ru" : "kk";
  test.describe(`${device} ${locale}`, () => {
    test.use({ viewport });
    for (const path of [...MARKETPLACE, ...AUTH]) {
      test(`snapshot ${path}`, async ({ page }) => {
        await open(page, path, locale);
        await expect(page).toHaveScreenshot(`${device}-${locale}-${name(path)}.png`, { fullPage: true });
      });
    }
    for (const [list, prefix] of DETAILS) {
      test(`snapshot ${prefix}…`, async ({ page }) => {
        await open(page, list, locale);
        const href = await page.locator(`main a[href^="${prefix}"]`).first().getAttribute("href");
        await open(page, href!, locale);
        await expect(page).toHaveScreenshot(`${device}-${locale}-${name(prefix)}detail.png`, { fullPage: true });
      });
    }
  });
}

// The approved reference of the sign-in page is Kazakh at 1536×960 (docs/design-system.md).
test.describe("sign-in reference", () => {
  test.use({ viewport: { width: 1536, height: 960 } });
  for (const locale of ["kk", "ru"] as const) {
    test(`login ${locale}`, async ({ page }) => {
      await open(page, "/login", locale);
      await expect(page).toHaveScreenshot(`reference-${locale}-login.png`);
    });
  }
});
