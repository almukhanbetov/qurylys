import { execFileSync } from "node:child_process";
import { crc32, deflateSync } from "node:zlib";
import { existsSync, mkdirSync, readFileSync } from "node:fs";
import { expect, test, type Browser, type BrowserContext, type Page } from "@playwright/test";

/**
 * The product form by the template of the category (docs/testing/visual.md,
 * «Форма товара»): a product of every pilot category is created, edited and
 * opened again by the SA, by a moderator with the MRX role and, as a request, by
 * a supplier; category switching, preview, wrong values, both languages; a
 * request without a GTIN up to the card and the offer. Test products only on the
 * stand. FLOW_SHOTS: a folder for the screenshots.
 */
const DESKTOP = { width: 1440, height: 900 };
const MOBILE = { width: 390, height: 844 };
const RUN = Date.now();
type Fields = Record<string, string>;

/** Invented values; `cores` are rows of the "count × section" field. */
const PRODUCTS: { slug: string; unit: string; units: string[]; fill: Fields; cores?: [string, string][]; edit: Fields; hidden?: string }[] = [
  { slug: "drill-bits", unit: "piece", units: ["piece", "set"], hidden: "set_pieces",
    fill: { drill_supply_form: "single", drill_purpose: "concrete,metal", drill_diameter_mm: "10", working_length_mm: "100", shank_type: "sds_plus" }, edit: { total_length_mm: "160", drill_material: "carbide" } },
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

/** Slug → the ids from the main category down. */
const paths: Record<string, number[]> = {};
const control = (page: Page, code: string) => page.locator(`[data-attribute="${code}"] [name="${code}"]`);

async function choose(page: Page, slug: string) {
  for (const [level, id] of paths[slug]!.entries()) await page.locator(`select[name=category_${level}]`).selectOption(String(id));
  await expect(page.locator("[data-attribute]").first()).toBeVisible();
}

/** A list of several values (multi_enum) is a check box per option; its value is codes joined by commas. */
const several = async (page: Page, code: string) => (await control(page, code).first().getAttribute("type")) === "checkbox";

async function fill(page: Page, values: Fields) {
  for (const [code, v] of Object.entries(values)) {
    const c = control(page, code);
    if (await several(page, code)) {
      for (const one of v.split(",")) await c.and(page.locator(`[value="${one}"]`)).check();
    } else if ((await c.evaluate((e) => e.tagName)) === "SELECT") await c.selectOption(v);
    else await c.fill(v);
  }
}

async function hasValue(page: Page, code: string, v: string) {
  if (await several(page, code)) {
    const on = await control(page, code).evaluateAll((boxes) => boxes.filter((b) => (b as HTMLInputElement).checked).map((b) => (b as HTMLInputElement).value));
    expect(on.join(",")).toBe(v);
    return;
  }
  await expect(control(page, code)).toHaveValue(v.includes(",") ? new RegExp(`^${v.replace(",", "[.,]")}$`) : v); // a draft keeps what was typed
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
  await page.locator("input[name=name_kk]").fill(`ТЕСТ ${name} (kk)`);
  await page.locator("input[name=name_ru]").fill(`ТЕСТ ${name} (ru)`);
}

/** A generated picture: no real product is shown. */
function picture(name: string, rgb: [number, number, number], [w, h]: [number, number] = [900, 700]) {
  const raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const inside = x > (w * 2) / 9 && x < (w * 7) / 9 && y > (h * 3) / 14 && y < (h * 11) / 14;
      for (let c = 0; c < 3; c++) raw[y * (w * 3 + 1) + 1 + x * 3 + c] = inside ? rgb[c]! : 240;
    }
  }
  const chunk = (type: string, data: Buffer) => {
    const body = Buffer.concat([Buffer.from(type), data]);
    const out = Buffer.alloc(body.length + 8);
    out.writeUInt32BE(data.length, 0);
    body.copy(out, 4);
    out.writeUInt32BE(crc32(body), body.length + 4);
    return out;
  };
  const head = Buffer.alloc(13);
  head.writeUInt32BE(w, 0);
  head.writeUInt32BE(h, 4);
  head.set([8, 2, 0, 0, 0], 8);
  const buffer = Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", head), chunk("IDAT", deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]);
  return { name, mimeType: "image/png", buffer };
}

/** Everything of the form that does not depend on the category. */
async function common(page: Page, photos = [picture("a.png", [40, 110, 70])]) {
  await page.locator("input[name=manufacturer]").fill("ТЕСТ өндіруші");
  await page.locator("select[name=country_code]").selectOption("KZ");
  await page.locator("input[name=mpn]").fill("TEST-77/1");
  await page.locator("textarea[name=description_kk]").fill("ТЕСТ сипаттама");
  await page.locator("textarea[name=description_ru]").fill("ТЕСТ описание");
  await page.locator("input[name=net_weight_g]").fill("0,75");
  await page.locator("input[name=gross_weight_g]").fill("0,9");
  await page.locator("input[name=package_length_mm]").fill("300");
  await page.locator("input[name=package_width_mm]").fill("65");
  await page.locator("input[name=package_height_mm]").fill("65");
  await page.locator("input[name=photos]").setInputFiles(photos);
  await expect(page.locator("[data-photos] li")).toHaveCount(photos.length);
}

async function commonSaved(page: Page, photos = 1) {
  for (const [name, v] of Object.entries({ manufacturer: "ТЕСТ өндіруші", country_code: "KZ", mpn: "TEST-77/1", net_weight_g: "0,75", gross_weight_g: "0,9", package_length_mm: "300" })) {
    await expect(page.locator(`main form [name=${name}]`)).toHaveValue(v);
  }
  await expect(page.locator("[data-photos] li")).toHaveCount(photos);
  await expect.poll(() => page.locator("[data-photos] img").first().evaluate((i) => (i as HTMLImageElement).naturalWidth)).toBeGreaterThan(0);
}

async function gtinFields(page: Page) {
  await page.locator("input[name=gtin]").fill(gtin());
  await page.locator("input[name=gtin_source]").fill("ТЕСТ, стенд");
}

let sa: BrowserContext;
let mrx: BrowserContext;
let owner: BrowserContext;

test.beforeAll(async ({ browser }) => {
  const db = env("DATABASE_URL");
  if (new URL(db).pathname !== "/qurylys_visual") throw new Error("the flow runs only on the stand database qurylys_visual");
  // Draft templates may be loaded only outside production.
  execFileSync("go", ["run", "./cmd/admin", "import-templates", "-allow-draft", "-apply", "-only", PRODUCTS.map((p) => p.slug).join(",")], { cwd: "../backend", stdio: "pipe" });
  sa = await signIn(browser, "sa-test@visual.test", "SA");
  mrx = await signIn(browser, "mrx-test@visual.test");
  owner = await signIn(browser, "cabinet-owner@visual.test");
  const page = await open(sa, "/account/admin/products/new");
  const res = await page.request.get(`${process.env.VISUAL_API_URL ?? "http://localhost:8293/api/v1"}/categories/tree`);
  type Node = { id: number; slug: string; children: Node[] };
  const walk = (nodes: Node[], above: number[]) => nodes.forEach((n) => { paths[n.slug] = [...above, n.id]; walk(n.children, paths[n.slug]!); });
  walk(((await res.json()) as { data: Node[] }).data, []);
  await page.close();
});

test.afterAll(async () => {
  for (const c of [sa, mrx, owner]) await c?.close();
});

/** The common part of the form of any cabinet, up to sending. */
async function fillProduct(page: Page, p: (typeof PRODUCTS)[number]) {
  await choose(page, p.slug);
  expect(await units(page)).toEqual(p.units);
  if (p.units.length > 1) await page.locator("select[name=unit]").selectOption(p.unit);
  await expect(page.locator("select[name=unit]")).toHaveValue(p.unit);
  if (p.cores) await fillCores(page, p.cores);
  await fill(page, p.fill);
  if (p.hidden) await expect(control(page, p.hidden)).toHaveCount(0);
  await names(page, p.slug);
  await gtinFields(page);
  await common(page);
  // The preview names what is missing and shows the card.
  await page.locator("button[aria-expanded=false]", { hasText: "Показать карточку" }).click();
  await expect(page.locator("[data-preview]")).toContainText(`ТЕСТ ${p.slug} (ru)`);
  await expect(page.locator("[data-preview]")).not.toContainText("Не заполнено");
}

async function savedValues(page: Page, p: (typeof PRODUCTS)[number]) {
  await commonSaved(page);
  for (const [code, v] of Object.entries({ ...p.fill, ...p.edit })) await hasValue(page, code, v);
  if (p.cores) await expect(page.locator('[data-attribute="core_groups"] input')).toHaveCount(p.cores.length * 2);
  await expect(page.locator("select[name=unit]")).toHaveValue(p.unit);
}

for (const [n, p] of PRODUCTS.entries()) {
  const no = String(n + 1).padStart(2, "0");
  for (const who of ["sa", "mrx"] as const) {
    test(`карточка: ${p.slug}, ${who}`, async () => {
      const cabinet = who === "sa" ? sa : mrx;
      await language(cabinet, "ru");
      const page = await open(cabinet, "/account/admin/products/new");
      await fillProduct(page, p);
      await shot(page, `${no}-${p.slug}-${who}-new-ru`);
      await page.locator("main form button[type=submit]").click();
      await page.waitForURL(/\/products\/\d+$/);
      const url = page.url();

      // Edit, save, open again.
      await hasValue(page, Object.keys(p.fill)[0]!, Object.values(p.fill)[0]!);
      await fill(page, p.edit);
      await page.locator("main form textarea[required]").first().fill("ТЕСТ: уточнение характеристик");
      await page.locator("main form button[type=submit]").first().click();
      // The journal entry appears after the saved card is read again.
      await expect(page.locator("ol li", { hasText: "ТЕСТ: уточнение характеристик" })).toBeVisible();
      await page.close();

      await language(cabinet, "kk");
      const again = await open(cabinet, url);
      await savedValues(again, p);
      await shot(again, `${no}-${p.slug}-${who}-saved-kk`);
      await again.close();
    });
  }

  test(`заявка поставщика: ${p.slug}`, async () => {
    await language(owner, "ru");
    const page = await open(owner, "/account/catalog-requests/new");
    await fillProduct(page, p);
    await page.locator("select[name=gtin_source_kind]").selectOption("manufacturer");
    await shot(page, `${no}-${p.slug}-supplier-new-ru`);
    await page.locator("main form button[type=submit]").click();
    await page.waitForURL(/\/catalog-requests\/\d+$/);
    await page.reload({ waitUntil: "networkidle" });
    await fill(page, p.edit);
    await page.locator("main form button[type=submit]").click();
    await expect(page.locator("main form [role=status]").last()).toBeVisible();
    await page.reload({ waitUntil: "networkidle" });
    await savedValues(page, p);
    // The server accepts it by the template.
    await page.getByRole("button", { name: "Отправить на модерацию" }).click();
    await expect(page.getByText("На модерации").first()).toBeVisible();
    await expect(page.locator("main form")).toHaveCount(0);
    await page.close();
  });
}

test("смена категории, набор, ошибки, телефон", async () => {
  await language(sa, "ru");
  const page = await open(sa, "/account/admin/products/new");
  // A heading of the tree is not a category of a product: the next step appears.
  await page.locator("select[name=category_0]").selectOption(String(paths["flow-tools"]![0]));
  await expect(page.locator("select[name=category_1]")).toHaveValue("");
  await expect(page.locator("main form button[type=submit]")).toBeDisabled();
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
  await expect(page.getByText(/В новой категории нет характеристик: .+\. Их значения не сохранятся/)).toBeVisible();
  await shot(page, "10-category-switched-ru");
  // Back: the values are there again.
  await choose(page, "drill-bits");
  await expect(control(page, "set_pieces")).toHaveValue("10");
  await hasValue(page, "drill_purpose", "metal");
  // Missing and wrong values are named under their fields, nothing is sent.
  await fill(page, { set_pieces: "1" });
  await names(page, "ошибки");
  await gtinFields(page);
  await page.locator("main form button[type=submit]").click();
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
  for (const [level, id] of paths.cement!.entries()) await page.locator(`select[name=category_${level}]`).selectOption(String(id));
  await expect(page.getByRole("button", { name: "Повторить" })).toBeVisible();
  await expect(page.locator("main form button[type=submit]")).toBeDisabled();
  await page.unroute("**/categories/*/template");
  await page.getByRole("button", { name: "Повторить" }).click();
  await expect(control(page, "cement_type")).toBeVisible();
  await page.close();
});

test("заявка поставщика без GTIN до карточки", async () => {
  await language(owner, "ru");
  const page = await open(owner, "/account/catalog-requests/new");
  await choose(page, "construction-sand");
  await page.locator("select[name=unit]").selectOption("tonne");
  const sand = PRODUCTS.find((p) => p.slug === "construction-sand")!;
  await fill(page, sand.fill);
  await page.locator("input[name=name_kk]").fill("ТЕСТ құм");
  await page.locator("input[name=name_ru]").fill("ТЕСТ песок");
  await common(page);
  await page.locator("input[name=has_gtin]").last().check();
  await page.locator("textarea[name=no_gtin_reason]").fill("ТЕСТ: отгружается навалом, упаковки нет");
  await shot(page, "13-supplier-request-sand-ru");
  // The draft is saved and opens with the same values.
  await page.locator("main form button[type=submit]").click();
  await page.waitForURL(/\/catalog-requests\/\d+$/);
  const id = page.url().split("/").at(-1)!;
  await page.reload({ waitUntil: "networkidle" });
  for (const [code, v] of Object.entries(sand.fill)) await hasValue(page, code, v);
  await expect(page.locator("textarea[name=no_gtin_reason]")).toHaveValue(/навалом/);
  await page.getByRole("button", { name: "Отправить на модерацию" }).click();
  await expect(page.locator("main form")).toHaveCount(0);
  await expect(page.getByText("Без GTIN, не проверено")).toBeVisible();
  await page.close();

  await language(sa, "ru");
  const review = await open(sa, `/account/admin/catalog-moderation/${id}`);
  await shot(review, "14-moderation-no-gtin-ru");
  await expect(review.getByRole("button", { name: "Одобрить" })).toBeDisabled();
  await review.getByRole("button", { name: "Подтвердить отсутствие GTIN" }).click();
  await expect(review.getByRole("button", { name: "Одобрить" })).toBeEnabled();
  await review.getByRole("button", { name: "Одобрить" }).click();
  await expect(review.getByText(/QB\d+/).first()).toBeVisible();
  await review.close();

  // The next step of the supplier: the offer, with the new card already found.
  const next = await open(owner, `/account/catalog-requests/${id}`);
  await shot(next, "15-supplier-approved-ru");
  await next.getByRole("link", { name: "Указать цену и остаток" }).click();
  await next.waitForURL(/\/offers\/new\?q=/);
  await next.getByRole("button", { name: "Выбрать" }).click();
  await expect(next.locator("input[name=seller_sku]")).toBeVisible();
  await shot(next, "16-supplier-offer-ru");
  await next.close();
});

test("фото с телефона: выбор камеры или галереи, отмена ничего не меняет", async ({ browser }) => {
  // A touch screen: «Добавить фотографии» offers the camera or the gallery.
  const phone = await browser.newContext({ storageState: await owner.storageState(), viewport: MOBILE, hasTouch: true, isMobile: true });
  // What the page sends: the browser does not show a multipart body with a file, so fetch is watched.
  await phone.addInitScript(() => {
    const sent: { name: string; type: string; width: number; height: number }[] = [];
    (window as unknown as { sentPhotos: typeof sent }).sentPhotos = sent;
    const original = window.fetch;
    window.fetch = async (input, init) => {
      const file = init?.body instanceof FormData ? init.body.get("file") : null;
      if (file instanceof File) {
        const b = await createImageBitmap(file);
        sent.push({ name: file.name, type: file.type, width: b.width, height: b.height });
      }
      return original(input, init);
    };
  });
  const page = await open(phone, "/account/catalog-requests/new", MOBILE);
  await page.getByRole("button", { name: "Добавить фотографии" }).click();
  const camera = page.getByRole("button", { name: "Снять камерой" });
  await expect(page.getByRole("button", { name: "Выбрать из галереи" })).toBeVisible();
  await expect(page.locator("input[name=photo-camera]")).toHaveAttribute("capture", "environment");
  let [chooser] = await Promise.all([page.waitForEvent("filechooser"), camera.click()]);
  expect(chooser.isMultiple()).toBe(false);
  await chooser.setFiles([]); // the camera closed without a shot
  await expect(page.locator("[data-photos] li")).toHaveCount(0);
  await page.getByRole("button", { name: "Добавить фотографии" }).click();
  // A big camera shot is made smaller in the browser: a JPEG up to 2000 px goes to the server.
  [chooser] = await Promise.all([page.waitForEvent("filechooser"), camera.click()]);
  const shot4000 = picture("shot.png", [30, 60, 160], [4000, 3000]);
  await chooser.setFiles([shot4000]);
  await expect.poll(() => page.evaluate(() => (window as unknown as { sentPhotos: unknown[] }).sentPhotos)).toEqual([
    { name: "shot.jpg", type: "image/jpeg", width: 2000, height: 1500 },
  ]);
  await expect(page.locator("[data-photos] li")).toHaveCount(1);
  await page.getByRole("button", { name: "Добавить фотографии" }).click();
  [chooser] = await Promise.all([page.waitForEvent("filechooser"), page.getByRole("button", { name: "Выбрать из галереи" }).click()]);
  expect(chooser.isMultiple()).toBe(true);
  await chooser.setFiles([picture("g1.png", [10, 10, 10]), picture("g2.png", [200, 200, 200])]);
  await expect(page.locator("[data-photos] li")).toHaveCount(3);
  await shot(page, "16a-photo-camera-phone-ru");
  await phone.close();

  // A computer: the same button opens the file choice at once.
  const desk = await open(owner, "/account/catalog-requests/new");
  const [files] = await Promise.all([desk.waitForEvent("filechooser"), desk.getByRole("button", { name: "Добавить фотографии" }).click()]);
  expect(files.isMultiple()).toBe(true);
  await expect(desk.getByRole("button", { name: "Снять камерой" })).toHaveCount(0);
  await desk.close();
});

test("заявка с двумя фото и черновиком предложения до публичной карточки", async ({ browser }) => {
  await language(owner, "ru");
  const page = await open(owner, "/account/catalog-requests/new");
  await choose(page, "cables-wires");
  const cable = PRODUCTS.find((p) => p.slug === "cables-wires")!;
  await fillCores(page, cable.cores!);
  await fill(page, cable.fill);
  await names(page, `кабель ${RUN}`);
  await gtinFields(page);
  await page.locator("select[name=gtin_source_kind]").selectOption("manufacturer");
  await common(page, [picture("a.png", [40, 110, 70]), picture("b.png", [190, 90, 40])]);
  // A wrong file and too many files are refused before sending.
  await page.locator("input[name=photos]").setInputFiles({ name: "a.pdf", mimeType: "application/pdf", buffer: Buffer.from("%PDF-1.7") });
  await expect(page.locator("[data-photos]")).toContainText("Подходят только фотографии JPEG и PNG");
  const second = await page.locator("[data-photos] img").nth(1).getAttribute("src");
  await page.getByRole("button", { name: "Сделать главной" }).click();
  await expect(page.locator("[data-photos] img").first()).toHaveAttribute("src", second!);

  await page.locator("input[name=with_offer]").check();
  const sku = `FLOW-${RUN}`;
  const pack = gtin();
  await page.locator("input[name=seller_sku]").fill(sku);
  await page.locator("select[name=vat_status]").selectOption("with_vat");
  await page.locator("input[name=pack_size]").fill("100");
  await page.locator("select[name=pack_kind]").selectOption("coil");
  await page.locator("input[name=pack_gtin]").fill(pack);
  await page.locator("input[name=stock_quantity]").fill("1000");
  await page.locator("input[name=retail_price]").fill("1250,50");
  // A wrong weight is named and nothing is lost.
  await page.locator("input[name=gross_weight_g]").fill("0,5");
  await page.locator("main form button[type=submit]").click();
  await expect(page.getByText(/Вес брутто: положительное число/)).toBeVisible();
  await page.locator("input[name=gross_weight_g]").fill("0,9");
  await shot(page, "17-supplier-request-offer-ru");
  await page.locator("main form button[type=submit]").click();
  await page.waitForURL(/\/catalog-requests\/\d+$/);
  const id = page.url().split("/").at(-1)!;
  await page.reload({ waitUntil: "networkidle" });
  await commonSaved(page, 2);
  await expect(page.locator("input[name=seller_sku]")).toHaveValue(sku);
  await expect(page.locator("select[name=pack_kind]")).toHaveValue("coil");
  await expect(page.locator("input[name=retail_price]")).toHaveValue("1250,50");
  await page.getByRole("button", { name: "Отправить на модерацию" }).click();
  await expect(page.locator("main form")).toHaveCount(0);
  await expect(page.getByText("Вместе с заявкой сохранён черновик предложения")).toBeVisible();
  await page.close();

  // MRX with the permission decides; the offer is not shown to them.
  await language(mrx, "kk");
  const review = await open(mrx, `/account/catalog-moderation/${id}`);
  await expect(review.getByText("TEST-77/1")).toBeVisible();
  await expect(review.locator("main img")).toHaveCount(2);
  await expect(review.locator("main")).not.toContainText(sku);
  await shot(review, "18-moderation-photos-kk");
  await review.locator("main form input").last().fill("ТЕСТ, стенд");
  await review.locator("main form button[type=submit]").click();
  const approve = review.getByRole("button", { name: "Мақұлдау" });
  await expect(approve).toBeEnabled();
  await approve.click();
  await expect(review.getByText(/QB\d+/).first()).toBeVisible();
  await review.close();

  const done = await open(owner, `/account/catalog-requests/${id}`);
  const product = (await done.getByRole("link", { name: "Открыть карточку" }).getAttribute("href"))!;
  await done.getByRole("link", { name: "Открыть предложение" }).click();
  await done.waitForURL(/\/offers\/\d+$/);
  await expect(done.locator("input[name=seller_sku]")).toHaveValue(sku);
  await expect(done.locator("input[name=pack_gtin]")).toHaveValue(new RegExp(pack));
  await expect(done.getByText("Черновик").first()).toBeVisible();
  await shot(done, "19-supplier-offer-draft-ru");
  await done.close();

  // A guest sees the photos and the fields, not the offer.
  const guest = await browser.newContext({ viewport: DESKTOP });
  await language(guest, "ru");
  const card = await open(guest, product);
  await expect(card.getByText("ТЕСТ өндіруші")).toBeVisible();
  await expect(card.getByText("Казахстан", { exact: true })).toBeVisible();
  await expect(card.getByText("300 × 65 × 65 мм")).toBeVisible();
  await expect(card.locator("main")).not.toContainText(sku);
  await expect.poll(() => card.locator("main img").first().evaluate((i) => (i as HTMLImageElement).naturalWidth)).toBe(900);
  await shot(card, "20-public-card-ru");
  const list = await open(guest, "/catalog?q=TEST-77/1");
  await expect(list.locator("main a img").first()).toBeVisible();
  await shot(list, "21-catalog-photo-ru");
  await guest.close();
});
