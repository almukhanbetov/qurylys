import { execFileSync } from "node:child_process";
import { mkdirSync } from "node:fs";
import { expect, test, type Browser, type BrowserContext, type Page } from "@playwright/test";

/**
 * K2A on the stand (docs/catalog.md, «Заявка на изменение карточки»): «Добавить
 * товар» with the GTIN check, a new card through a request, a change request of
 * a card with offers through moderation with «Было / Стало», the blocks of the
 * MRX card and the warning on a change of category. Test data of the stand only.
 * FLOW_SHOTS: a folder for the screenshots.
 */
const DESKTOP = { width: 1440, height: 900 };
const MOBILE = { width: 390, height: 844 };
const API = process.env.VISUAL_API_URL ?? "http://localhost:8293/api/v1";
// The card of visual-stand.sql: real offers of two suppliers, one of them the cabinet's draft.
const CARD_GTIN = "02000000000015";
const CARD_NAME = "ТЕСТ гипсокартон 12,5 мм";

test.describe.configure({ mode: "serial" });

function env(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is not set (docs/testing/visual.md)`);
  return v;
}

/** An invented GTIN-13 of the range for internal use (prefix 2), valid check digit. */
function gtin(): string {
  const base = `2${String(Date.now()).slice(-11)}`;
  const sum = [...base].reduce((s, d, i) => s + Number(d) * (i % 2 ? 3 : 1), 0);
  return base + ((10 - (sum % 10)) % 10);
}

const language = (context: BrowserContext, value: "ru" | "kk") =>
  context.addCookies([{ name: "qurylys_locale", value, url: test.info().project.use.baseURL! }]);

async function signIn(browser: Browser, contact: string) {
  const context = await browser.newContext({ viewport: DESKTOP });
  await language(context, "ru");
  const page = await context.newPage();
  await page.goto("/login", { waitUntil: "networkidle" });
  await page.locator("#login-contact").fill(contact);
  await page.locator("#login-password").fill(env("VISUAL_PASSWORD"));
  await page.locator("main form button[type=submit]").click();
  await page.waitForURL(/\/account/);
  await page.close();
  return context;
}

async function open(context: BrowserContext, path: string, viewport = DESKTOP) {
  const page = await context.newPage();
  await page.setViewportSize(viewport);
  page.on("dialog", (d) => void d.accept());
  await page.goto(path, { waitUntil: "networkidle" });
  return page;
}

async function shot(page: Page, name: string) {
  const dir = process.env.FLOW_SHOTS;
  if (!dir) return;
  mkdirSync(dir, { recursive: true });
  await page.mouse.move(0, 0);
  await page.evaluate(() => window.scrollTo(0, 0)); // the header is sticky
  await page.screenshot({ path: `${dir}/k2a-${name}.png`, fullPage: true });
}

async function search(page: Page, q: string) {
  await page.locator("input[name=card_q]").fill(q);
  await page.locator("input[name=card_q]").press("Enter");
  await page.waitForLoadState("networkidle");
}

/** Slug → the ids from the main category down. */
const paths: Record<string, number[]> = {};
const control = (page: Page, code: string) => page.locator(`[data-attribute="${code}"] [name="${code}"]`);

async function choose(page: Page, slug: string) {
  for (const [level, id] of paths[slug]!.entries()) await page.locator(`select[name=category_${level}]`).selectOption(String(id));
  await expect(page.locator("[data-attribute]").first()).toBeVisible();
}

let mrx: BrowserContext;
let owner: BrowserContext;

test.beforeAll(async ({ browser }) => {
  const db = env("DATABASE_URL");
  if (new URL(db).pathname !== "/qurylys_visual") throw new Error("the flow runs only on the stand database qurylys_visual");
  // Draft templates may be loaded only outside production (the same as product-form.spec.ts).
  execFileSync("go", ["run", "./cmd/admin", "import-templates", "-allow-draft", "-apply", "-only", "cement,bricks"], { cwd: "../backend", stdio: "pipe" });
  mrx = await signIn(browser, "mrx-test@visual.test");
  owner = await signIn(browser, "cabinet-owner@visual.test");
  const page = await open(owner, "/account");
  const res = await page.request.get(`${API}/categories/tree`);
  type Node = { id: number; slug: string; children: Node[] };
  const walk = (nodes: Node[], above: number[]) => nodes.forEach((n) => { paths[n.slug] = [...above, n.id]; walk(n.children, paths[n.slug]!); });
  walk(((await res.json()) as { data: Node[] }).data, []);
  await page.close();
});

test.afterAll(async () => {
  for (const c of [mrx, owner]) await c?.close();
});

test("«Добавить товар»: GTIN карточки, новый GTIN, заявка на новую карточку", async () => {
  await language(owner, "ru");
  const page = await open(owner, "/account/offers/new");
  // Both ways at once, before any search.
  await expect(page.getByRole("link", { name: "Создать новый товар" })).toBeVisible();
  await search(page, CARD_GTIN);
  await expect(page.getByRole("status").filter({ hasText: "Карточка с этим GTIN уже есть" })).toBeVisible();
  const row = page.locator("li", { hasText: CARD_NAME });
  await expect(row.getByText("Предложение есть")).toBeVisible();
  await expect(row.getByRole("button", { name: "Предложить изменение" })).toBeVisible();
  await shot(page, "01-add-product-card-ru");

  const fresh = gtin();
  await search(page, fresh);
  await expect(page.getByText("Карточки с этим GTIN нет.")).toBeVisible();
  await shot(page, "02-add-product-new-gtin-ru");
  await page.getByRole("link", { name: "Создать новый товар" }).first().click();
  await page.waitForURL(/\/catalog-requests\/new\?gtin=/);
  await expect(page.locator("input[name=gtin]")).toHaveValue(fresh);
  await shot(page, "03-new-request-with-gtin-ru");
  await page.close();

  await language(owner, "kk");
  const phone = await open(owner, "/account/offers/new", MOBILE);
  await search(phone, CARD_GTIN);
  await expect(phone.getByRole("button", { name: "Өзгертуді ұсыну" })).toBeVisible();
  expect(await phone.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  await shot(phone, "04-add-product-phone-kk");
  await phone.close();
});

test("смена категории: названия несохраняемых характеристик", async () => {
  await language(owner, "ru");
  const page = await open(owner, "/account/catalog-requests/new");
  await choose(page, "cement");
  // The counter: «Масса мешка» is hidden until «в мешках», so it is neither counted nor missing.
  const counter = page.locator("[data-counter]");
  await expect(counter).toContainText("Характеристик: 6, обязательных: 3, заполнено обязательных: 0 из 3");
  await expect(counter).toContainText("Не заполнено обязательных: 3");
  await control(page, "cement_type").selectOption("cem_i");
  await control(page, "bulk_supply_form").selectOption("bagged");
  await control(page, "bag_weight_kg").fill("50");
  await expect(counter).toContainText("Характеристик: 7, обязательных: 4, заполнено обязательных: 3 из 4");
  await expect(counter).toContainText("Не заполнено обязательных: 1");
  await choose(page, "bricks");
  await expect(page.getByText(/В новой категории нет характеристик: .+\. Их значения не сохранятся/)).toBeVisible();
  await shot(page, "05-category-change-ru");
  await choose(page, "cement");
  await expect(control(page, "bag_weight_kg")).toHaveValue("50");
  await page.close();
});

test("заявка на изменение карточки с предложениями через модерацию", async () => {
  await language(owner, "ru");
  const page = await open(owner, "/account/offers/new");
  await search(page, CARD_GTIN);
  await page.locator("li", { hasText: CARD_NAME }).getByRole("button", { name: "Предложить изменение" }).click();
  await page.waitForURL(/\/catalog-requests\/\d+$/);
  const id = page.url().split("/").at(-1)!;
  // The card has offers: only cosmetics and empty fields.
  await expect(page.locator("select[name=unit]")).toBeDisabled();
  await expect(page.locator("input[name=gtin]")).toHaveCount(0);
  await expect(page.locator("input[name=seller_sku]")).toHaveCount(0);
  await shot(page, "06-change-form-ru");
  await page.locator("textarea[name=description_ru]").fill("Запись для визуального теста. Уточнено поставщиком.");
  await page.locator("input[name=model]").fill("ТЕСТ-М1");
  await page.locator("main form button[type=submit]").click();
  await page.waitForLoadState("networkidle");
  await page.reload({ waitUntil: "networkidle" });
  await expect(page.locator("input[name=model]")).toHaveValue("ТЕСТ-М1");
  await page.getByRole("button", { name: "Отправить на модерацию" }).click();
  await expect(page.locator("main form")).toHaveCount(0);
  await shot(page, "07-change-sent-ru");
  await page.close();

  await language(mrx, "ru");
  const review = await open(mrx, `/account/catalog-moderation/${id}`);
  await expect(review.getByText("Было")).toBeVisible();
  await expect(review.getByText(/^Изменение карточки QB\d+$/)).toBeVisible();
  await expect(review.getByText("Уточнено поставщиком.")).toBeVisible();
  const body = await review.locator("main").innerText();
  expect(body).not.toContain("TEST-CAB-1");
  await shot(review, "08-moderation-before-after-ru");
  const r = await review.request.get(`${API}/catalog/moderation/requests/${id}`);
  const card = ((await r.json()) as { data: { target: { id: number } } }).data.target.id;

  const view = await open(mrx, `/account/admin/products/${card}`);
  for (const block of ["Идентификаторы", "Поставщики", "Заявки на изменение"]) {
    await expect(view.locator("main").getByText(block, { exact: true })).toBeVisible();
  }
  await expect(view.locator("main").getByText(/· ТЕСТ Кабинет · На модерации/)).toBeVisible();
  const text = await view.locator("main").innerText();
  for (const hidden of ["TEST-CAB-1", "TEST-001", "2 590", "3 500"]) expect(text).not.toContain(hidden);
  await shot(view, "09-mrx-card-ru");
  await view.close();

  await review.getByRole("button", { name: "Одобрить" }).click();
  await review.waitForLoadState("networkidle");
  await shot(review, "10-change-approved-ru");
  await review.close();

  await language(mrx, "kk");
  const after = await open(mrx, `/account/admin/products/${card}`);
  await expect(after.getByText("ТЕСТ-М1").first()).toBeVisible();
  await shot(after, "11-mrx-card-after-kk");
  await after.close();
});
