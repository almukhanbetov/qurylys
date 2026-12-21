import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync } from "node:fs";
import { expect, test, type Browser, type BrowserContext, type Page } from "@playwright/test";

/**
 * The product form by the template of the category (docs/testing/visual.md,
 * «Форма товара»): a card of every pilot category is created, edited and opened
 * again by the SA; category switching, wrong values, both languages; a
 * supplier's request without a GTIN up to the card. Test products only on the
 * stand. FLOW_SHOTS: a folder for the screenshots.
 */
const DESKTOP = { width: 1440, height: 900 };
const MOBILE = { width: 390, height: 844 };
const RUN = Date.now();
type Fields = Record<string, string>;

/** Invented values; `cores` are rows of the "count × section" field. */
const PRODUCTS: { slug: string; unit: string; units: string[]; fill: Fields; cores?: [string, string][]; edit: Fields; hidden?: string }[] = [
  { slug: "drill-bits", unit: "piece", units: ["piece", "set"], hidden: "set_pieces",
    fill: { drill_supply_form: "single", drill_purpose: "concrete", drill_diameter_mm: "10", working_length_mm: "100", shank_type: "sds_plus" }, edit: { total_length_mm: "160", drill_material: "carbide" } },
  { slug: "screwdrivers", unit: "piece", units: ["piece"], hidden: "power_w",
    fill: { power_source: "battery", battery_voltage_v: "18", torque_nm: "60", chuck_type: "keyless" }, edit: { battery_capacity_ah: "2,5" } },
  { slug: "mounting-foams", unit: "piece", units: ["piece"], fill: { foam_type: "professional", volume_ml: "750", foam_yield_l: "65", season: "winter" }, edit: { application_temp_min_c: "-10" } },
  { slug: "construction-sand", unit: "m3", units: ["tonne", "m3", "bag"], hidden: "fineness_modulus",
    fill: { sand_type: "river", grain_size_basis: "fraction", fraction_min_mm: "0", fraction_max_mm: "5", sand_purpose: "concrete" }, edit: { moisture_percent: "4" } },
  { slug: "cement", unit: "bag", units: ["bag", "kg", "tonne"], fill: { cement_type: "cem_i", cement_strength: "m500", bulk_supply_form: "bagged", bag_weight_kg: "50" }, edit: { bag_weight_kg: "25" } },
  { slug: "bricks", unit: "piece", units: ["piece", "pallet"], fill: { brick_material: "ceramic", brick_purpose: "facing", length_mm: "250", width_mm: "120", height_mm: "65", strength_passport: "М150" }, edit: { pieces_per_pallet: "480" } },
  { slug: "ceramic-tiles", unit: "m2", units: ["m2", "pack", "piece"], fill: { tile_type: "porcelain", length_mm: "600", width_mm: "600", thickness_mm: "9", tile_purpose: "floor" }, edit: { rectified: "true" } },
  { slug: "cables-wires", unit: "m", units: ["m"], fill: { cable_mark: "ВВГнг(А)-LS", cable_marking: "ВВГнг(А)-LS 3×25+1×16", conductor_material: "copper" }, cores: [["3", "25"], ["1", "16"]], edit: { coil_length_m: "100" } },
];

test.describe.configure({ mode: "serial" });

function env(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is not set (docs/testing/visual.md)`);
  return v;
}

function codes(to: string): string[] {
  const file = env("VISUAL_OUTBOX");
  if (!existsSync(file)) return [];
  return readFileSync(file, "utf8").split("\n").filter(Boolean).map((l) => JSON.parse(l) as { to?: string; code?: string })
    .filter((m) => m.to === to && m.code).map((m) => m.code!);
}

/** An invented GTIN-13 of the range for internal use (prefix 2), valid check digit. */
let seq = 0;
function gtin(): string {
  const base = `2${String(RUN).slice(-9)}${String(seq++).padStart(2, "0")}`;
  const sum = [...base].reduce((s, d, i) => s + Number(d) * (i % 2 ? 3 : 1), 0);
  return base + ((10 - (sum % 10)) % 10);
}

async function signIn(browser: Browser, contact: string, role = "") {
  const context = await browser.newContext({ viewport: DESKTOP });
  await language(context, "ru");
  const page = await context.newPage();
  await page.goto("/login", { waitUntil: "networkidle" });
  await page.locator("#login-contact").fill(contact);
  await page.locator("#login-password").fill(env("VISUAL_PASSWORD"));
  if (role) await page.locator("#login-role").fill(role);
  const before = codes(contact).length;
  await page.locator("main form button[type=submit]").click();
  if (role) {
    const code = page.locator("input[autocomplete=one-time-code]");
    await code.waitFor();
    await expect.poll(() => codes(contact).length).toBeGreaterThan(before);
    await code.fill(codes(contact).at(-1)!);
    await page.locator("main form button[type=submit]").click();
  }
  await page.waitForURL(/\/account/);
  await page.close();
  return context;
}

const language = (context: BrowserContext, value: "ru" | "kk") =>
  context.addCookies([{ name: "qurylys_locale", value, url: test.info().project.use.baseURL! }]);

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
  await page.screenshot({ path: `${dir}/${name}.png`, fullPage: true });
}

const ids: Record<string, number> = {};
const control = (page: Page, code: string) => page.locator(`[data-attribute="${code}"] [name="${code}"]`);

async function choose(page: Page, slug: string) {
  await page.locator("select[name=category_id]").selectOption(String(ids[slug]));
  await expect(page.locator("[data-attribute]").first()).toBeVisible();
}

async function fill(page: Page, values: Fields) {
  for (const [code, v] of Object.entries(values)) {
    const c = control(page, code);
    if ((await c.evaluate((e) => e.tagName)) === "SELECT") await c.selectOption(v);
    else await c.fill(v);
  }
}

async function fillCores(page: Page, rows: [string, string][]) {
  const box = page.locator('[data-attribute="core_groups"]');
  for (const [i, [count, size]] of rows.entries()) {
    if (i > 0) await box.locator("button").last().click();
    await box.locator("input").nth(i * 2).fill(count);
    await box.locator("input").nth(i * 2 + 1).fill(size);
  }
}

async function units(page: Page): Promise<string[]> {
  return page.locator("select[name=unit] option").evaluateAll((o) => o.map((x) => (x as HTMLOptionElement).value).filter(Boolean));
}

async function names(page: Page, name: string) {
  const text = page.locator("form input[maxlength='200']:not([name])");
  await text.nth(0).fill(`ТЕСТ ${name} (kk)`);
  await text.nth(1).fill(`ТЕСТ ${name} (ru)`);
}

async function gtinFields(page: Page) {
  await page.locator("input[inputmode=numeric][maxlength='20']:not([name])").fill(gtin());
  await page.locator("form input[maxlength='500']").fill("ТЕСТ, стенд");
}

let sa: BrowserContext;

test.beforeAll(async ({ browser }) => {
  const db = env("DATABASE_URL");
  if (new URL(db).pathname !== "/qurylys_visual") throw new Error("the flow runs only on the stand database qurylys_visual");
  // Draft templates may be loaded only outside production.
  execFileSync("go", ["run", "./cmd/admin", "import-templates", "-allow-draft", "-apply"], { cwd: "../backend", stdio: "pipe" });
  sa = await signIn(browser, "sa-test@visual.test", "SA");
  const page = await open(sa, "/account/admin/products/new");
  const res = await page.request.get(`${process.env.VISUAL_API_URL ?? "http://localhost:8193/api/v1"}/categories/tree`);
  type Node = { id: number; slug: string; children: Node[] };
  const walk = (nodes: Node[]) => nodes.forEach((n) => { ids[n.slug] = n.id; walk(n.children); });
  walk(((await res.json()) as { data: Node[] }).data);
  await page.close();
});

test.afterAll(async () => sa?.close());

for (const [n, p] of PRODUCTS.entries()) {
  test(`карточка: ${p.slug}`, async () => {
    await language(sa, "ru");
    const page = await open(sa, "/account/admin/products/new");
    await choose(page, p.slug);
    expect(await units(page)).toEqual(p.units);
    if (p.units.length > 1) await page.locator("select[name=unit]").selectOption(p.unit);
    await expect(page.locator("select[name=unit]")).toHaveValue(p.unit);
    if (p.cores) await fillCores(page, p.cores);
    await fill(page, p.fill);
    if (p.hidden) await expect(control(page, p.hidden)).toHaveCount(0);
    await names(page, p.slug);
    await gtinFields(page);
    const no = String(n + 1).padStart(2, "0");
    await shot(page, `${no}-${p.slug}-new-ru`);
    await page.locator("form button[type=submit]").click();
    await page.waitForURL(/\/products\/\d+$/);
    const url = page.url();

    // Edit, save, open again.
    await expect(control(page, Object.keys(p.fill)[0]!)).toHaveValue(Object.values(p.fill)[0]!);
    await fill(page, p.edit);
    await page.locator("form textarea[required]").first().fill("ТЕСТ: уточнение характеристик");
    await page.locator("form button[type=submit]").first().click();
    // The journal entry appears after the saved card is read again.
    await expect(page.locator("ol li", { hasText: "ТЕСТ: уточнение характеристик" })).toBeVisible();
    await page.close();

    await language(sa, "kk");
    const again = await open(sa, url);
    for (const [code, v] of Object.entries({ ...p.fill, ...p.edit })) await expect(control(again, code)).toHaveValue(v.replace(",", "."));
    if (p.cores) await expect(again.locator('[data-attribute="core_groups"] input')).toHaveCount(p.cores.length * 2);
    await expect(again.locator("select[name=unit]")).toHaveValue(p.unit);
    await shot(again, `${no}-${p.slug}-saved-kk`);
    await again.close();
  });
}

test("смена категории, набор, ошибки, телефон", async () => {
  await language(sa, "ru");
  const page = await open(sa, "/account/admin/products/new");
  // A heading of the tree cannot be chosen.
  await expect(page.locator(`select[name=category_id] option[value="${ids["flow-tools"]}"]`)).toBeDisabled();
  await choose(page, "drill-bits");
  await page.locator("select[name=unit]").selectOption("set");
  await fill(page, { drill_supply_form: "single", drill_purpose: "metal", drill_diameter_mm: "8" });
  await fill(page, { drill_supply_form: "set", set_pieces: "10" });
  await expect(control(page, "drill_diameter_mm")).toHaveCount(0);
  await shot(page, "09-drill-set-ru");
  // Another category: its own fields and units, a note about the values left behind.
  await choose(page, "cables-wires");
  await expect(control(page, "cable_mark")).toBeVisible();
  await expect(control(page, "drill_purpose")).toHaveCount(0);
  await expect(page.locator("select[name=unit]")).toHaveValue("m");
  await expect(page.getByText(/Характеристики другой категории не сохранятся: \d/)).toBeVisible();
  await shot(page, "10-category-switched-ru");
  // Back: the values are there again.
  await choose(page, "drill-bits");
  await expect(control(page, "set_pieces")).toHaveValue("10");
  await expect(control(page, "drill_purpose")).toHaveValue("metal");
  // Missing and wrong values are named under their fields, nothing is sent.
  await fill(page, { set_pieces: "1" });
  await names(page, "ошибки");
  await gtinFields(page);
  await page.locator("form button[type=submit]").click();
  await expect(page.locator('[data-attribute="set_pieces"]')).toContainText("Не меньше 2");
  await expect(page.locator('[data-attribute="shank_type"]')).toContainText("Заполните поле");
  expect(page.url()).toMatch(/\/products\/new$/);
  await shot(page, "11-errors-ru");
  await page.close();

  await language(sa, "kk");
  const phone = await open(sa, "/account/admin/products/new", MOBILE);
  await choose(phone, "cables-wires");
  await fillCores(phone, [["3", "25"], ["1", "16"]]);
  expect(await phone.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
  await shot(phone, "12-cables-phone-kk");
  await phone.close();
});

test("ошибка загрузки характеристик и повтор", async () => {
  await language(sa, "ru");
  const page = await open(sa, "/account/admin/products/new");
  await page.route("**/categories/*/template", (r) => r.abort());
  await page.locator("select[name=category_id]").selectOption(String(ids.cement));
  await expect(page.locator("form button[type=submit]")).toBeDisabled();
  await page.unroute("**/categories/*/template");
  await page.locator("form fieldset button").last().click();
  await expect(control(page, "cement_type")).toBeVisible();
  await page.close();
});

test("заявка поставщика без GTIN до карточки", async ({ browser }) => {
  const owner = await signIn(browser, "cabinet-owner@visual.test");
  const page = await open(owner, "/account/catalog-requests/new");
  await choose(page, "construction-sand");
  await page.locator("select[name=unit]").selectOption("tonne");
  const sand = PRODUCTS.find((p) => p.slug === "construction-sand")!;
  await fill(page, sand.fill);
  await page.locator("input[name=name_kk]").fill("ТЕСТ құм");
  await page.locator("input[name=name_ru]").fill("ТЕСТ песок");
  await page.locator("input[name=has_gtin]").last().check();
  await page.locator("textarea[name=no_gtin_reason]").fill("ТЕСТ: отгружается навалом, упаковки нет");
  await shot(page, "13-supplier-request-sand-ru");
  // The draft is saved and opens with the same values.
  await page.locator("form button[type=submit]").click();
  await page.waitForURL(/\/catalog-requests\/\d+$/);
  const id = page.url().split("/").at(-1)!;
  await page.reload({ waitUntil: "networkidle" });
  for (const [code, v] of Object.entries(sand.fill)) await expect(control(page, code)).toHaveValue(v);
  await expect(page.locator("textarea[name=no_gtin_reason]")).toHaveValue(/навалом/);
  await page.locator("form button[type=button]").last().click();
  await expect(page.locator("select[name=category_id]")).toHaveCount(0);
  await expect(page.getByText("Без GTIN, не проверено")).toBeVisible();
  await page.close();
  await owner.close();

  await language(sa, "ru");
  const review = await open(sa, `/account/admin/catalog-moderation/${id}`);
  await shot(review, "14-moderation-no-gtin-ru");
  await expect(review.getByRole("button", { name: "Одобрить" })).toBeDisabled();
  await review.getByRole("button", { name: "Подтвердить отсутствие GTIN" }).click();
  await expect(review.getByRole("button", { name: "Одобрить" })).toBeEnabled();
  await review.getByRole("button", { name: "Одобрить" }).click();
  await expect(review.getByText(/QB\d+/).first()).toBeVisible();
  await review.close();
});
