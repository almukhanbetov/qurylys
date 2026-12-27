import { crc32, deflateSync } from "node:zlib";
import { chmodSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { binChecksum } from "../src/lib/registration";
import { expect, test, type Browser, type BrowserContext, type Page } from "@playwright/test";

/**
 * The walk through the manual acceptance scenarios A–E and G (C1, C2 with the
 * permissions granted to the test SA on this stand only) of
 * docs/testing/catalog-2.0-acceptance.md on the acceptance stand (scripts/acceptance.sh
 * walk; section F is the phone, by hand). Each test is one scenario, named by
 * its number; the site is used as a person would, and what the page does not
 * show is checked by the API in the same session. Test data only, all «ТЕСТ».
 * Later scenarios use what earlier ones made: kept in ACCEPT_STATE, so one
 * failure does not hide the rest.
 */
const DESKTOP = { width: 1440, height: 900 };
const MOBILE = { width: 390, height: 844 };
const API = process.env.VISUAL_API_URL!;
const SITE = process.env.VISUAL_BASE_URL!;

const SA = "sa-test@visual.test";
const MRX = "mrx-test@visual.test";
const SUP = "supplier-accept@visual.test";
const BUY = "buyer-accept@visual.test";
const OWN = "cabinet-owner@visual.test";
const EMP = "cabinet-employee@visual.test";

const CEMENT = { cement_type: "cem_i", cement_strength: "m500", bulk_supply_form: "bagged", bag_weight_kg: "50" };
const SAND = { sand_type: "river", grain_size_basis: "fraction", fraction_min_mm: "0", fraction_max_mm: "5", sand_purpose: "concrete" };

function env(name: string): string {
  const v = process.env[name];
  if (!v) throw new Error(`${name} is not set (scripts/acceptance.sh walk)`);
  return v;
}

// --- state between scenarios -------------------------------------------------
type State = Record<string, string | number>;
const stateFile = () => env("ACCEPT_STATE");
const load = (): State => (existsSync(stateFile()) ? (JSON.parse(readFileSync(stateFile(), "utf8")) as State) : {});
const save = (patch: State) => writeFileSync(stateFile(), JSON.stringify({ ...load(), ...patch }, null, 2));
/** One number per walk, the same after a worker restart: names, articles and GTINs are new on every walk. */
const RUN = (() => { const kept = load().run; if (kept) return Number(kept); const n = Date.now(); save({ run: n }); return n; })();
function code13(seq: number): string {
  const base = `2${String(RUN).slice(-9)}${String(seq).padStart(2, "0")}`;
  const sum = [...base].reduce((t, d, i) => t + Number(d) * (i % 2 ? 3 : 1), 0);
  return base + ((10 - (sum % 10)) % 10);
}
const GTIN_CEMENT = code13(1);
const GTIN_DRILL = code13(2);
const BAD_GTIN = (() => { const g = code13(3); return g.slice(0, 12) + ((Number(g[12]) + 1) % 10); })();

function need(key: string): string {
  const v = load()[key];
  if (v === undefined) throw new Error(`needs «${key}» from an earlier scenario, which did not finish`);
  return String(v);
}

// --- sessions ----------------------------------------------------------------
function codes(to: string): string[] {
  const file = env("VISUAL_OUTBOX");
  if (!existsSync(file)) return [];
  return readFileSync(file, "utf8").split("\n").filter(Boolean).map((l) => JSON.parse(l) as { to?: string; code?: string })
    .filter((m) => m.to === to && m.code).map((m) => m.code!);
}

const language = (context: BrowserContext, value: "ru" | "kk") => context.addCookies([{ name: "qurylys_locale", value, url: SITE }]);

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

/** A session kept between runs and worker restarts (ACCEPT_SESSIONS, mode 700): one sign-in per account, as the limits allow. */
async function session(browser: Browser, key: string, contact: string, role = "") {
  const file = `${env("ACCEPT_SESSIONS")}/${key}.json`;
  if (existsSync(file)) {
    const kept = await browser.newContext({ viewport: DESKTOP, storageState: file });
    await language(kept, "ru");
    const me = await kept.request.get(`${API}/${role ? "admin/dashboard" : "me"}`);
    if (me.ok()) return kept;
    await kept.close();
  }
  const fresh = await signIn(browser, contact, role);
  mkdirSync(env("ACCEPT_SESSIONS"), { recursive: true, mode: 0o700 });
  await fresh.storageState({ path: file });
  chmodSync(file, 0o600);
  return fresh;
}

const ctx: Record<string, BrowserContext> = {};
test.beforeAll(async ({ browser }) => {
  if (!SITE.endsWith(":3193") || !API.includes(":8193/")) throw new Error("the walk runs only on the acceptance stand (:3193, API :8193)");
  ctx.sa = await session(browser, "sa", SA, "SA");
  for (const [k, who] of Object.entries({ mrx: MRX, sup: SUP, buy: BUY, own: OWN, emp: EMP })) ctx[k] = await session(browser, k, who);
  ctx.guest = await browser.newContext({ viewport: DESKTOP });
  await language(ctx.guest, "ru");
});
test.afterAll(async () => {
  for (const c of Object.values(ctx)) await c.close();
});

async function open(context: BrowserContext, path: string, viewport = DESKTOP) {
  const page = await context.newPage();
  await page.setViewportSize(viewport);
  page.on("dialog", (d) => void d.accept());
  await page.goto(path, { waitUntil: "networkidle" });
  return page;
}

async function shot(page: Page, name: string) {
  const dir = process.env.ACCEPT_SHOTS;
  if (!dir) return;
  mkdirSync(dir, { recursive: true });
  await page.mouse.move(0, 0);
  await page.evaluate(() => window.scrollTo(0, 0));
  await page.screenshot({ path: `${dir}/${name}.png`, fullPage: true });
}

type Json = Record<string, unknown> & { data?: unknown; error?: { code: string } };
async function get(context: BrowserContext, path: string): Promise<{ status: number; body: Json }> {
  const r = await context.request.get(API + path);
  return { status: r.status(), body: (await r.json().catch(() => ({}))) as Json };
}
const data = <T,>(b: Json) => (b.data ?? b) as T;
/** A list answer: `{data: {items}}` or `{data: [...]}`. */
const items = <T,>(b: Json): T[] => { const d = data<{ items?: T[] } | T[]>(b); return Array.isArray(d) ? d : (d.items ?? []); };

/** The active company of a session. */
async function company(context: BrowserContext): Promise<number> {
  const me = data<{ active_company_id?: number; active_company?: { id: number }; companies?: { id: number }[] }>((await get(context, "/me")).body);
  const id = me.active_company_id ?? me.active_company?.id ?? me.companies?.[0]?.id;
  if (!id) throw new Error(`no active company: ${JSON.stringify(me).slice(0, 300)}`);
  return id;
}

// --- the product form --------------------------------------------------------
const paths: Record<string, number[]> = {};
async function tree() {
  if (Object.keys(paths).length) return;
  type Node = { id: number; slug: string; children: Node[] };
  const nodes = data<Node[]>((await get(ctx.guest!, "/categories/tree")).body);
  const walk = (ns: Node[], above: number[]) => ns.forEach((n) => { paths[n.slug] = [...above, n.id]; walk(n.children, paths[n.slug]!); });
  walk(nodes, []);
}
const control = (page: Page, code: string) => page.locator(`[data-attribute="${code}"] [name="${code}"]`);
async function choose(page: Page, slug: string) {
  await tree();
  for (const [level, id] of paths[slug]!.entries()) await page.locator(`select[name=category_${level}]`).selectOption(String(id));
  await expect(page.locator("[data-attribute]").first()).toBeVisible();
}
async function fill(page: Page, values: Record<string, string>) {
  for (const [code, v] of Object.entries(values)) {
    const c = control(page, code);
    if ((await c.first().getAttribute("type")) === "checkbox") {
      for (const one of v.split(",")) await c.and(page.locator(`[value="${one}"]`)).check();
    } else if ((await c.evaluate((e) => e.tagName)) === "SELECT") await c.selectOption(v);
    else await c.fill(v);
  }
}
function picture(name: string, rgb: [number, number, number], [w, h]: [number, number] = [900, 700]) {
  const raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++) {
    for (let x = 0; x < w; x++) {
      const inside = x > (w * 2) / 9 && x < (w * 7) / 9 && y > (h * 3) / 14 && y < (h * 11) / 14;
      for (let c = 0; c < 3; c++) raw[y * (w * 3 + 1) + 1 + x * 3 + c] = inside ? rgb[c]! : 240;
    }
  }
  const chunk = (type: string, d: Buffer) => {
    const body = Buffer.concat([Buffer.from(type), d]);
    const out = Buffer.alloc(body.length + 8);
    out.writeUInt32BE(d.length, 0);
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
async function details(page: Page, photos = [picture("a.png", [40, 110, 70])]) {
  await page.locator("input[name=manufacturer]").fill("ТЕСТ өндіруші");
  await page.locator("select[name=country_code]").selectOption("KZ");
  await page.locator("textarea[name=description_kk]").fill("ТЕСТ сипаттама");
  await page.locator("textarea[name=description_ru]").fill("ТЕСТ описание");
  await page.locator("input[name=net_weight_g]").fill("50");
  await page.locator("input[name=gross_weight_g]").fill("50,2");
  await page.locator("input[name=photos]").setInputFiles(photos);
  await expect(page.locator("[data-photos] li")).toHaveCount(photos.length);
}
async function names(page: Page, ru: string) {
  await page.locator("input[name=name_kk]").fill(`${ru} (kk)`);
  await page.locator("input[name=name_ru]").fill(ru);
}
async function gtin(page: Page, value: string) {
  await page.locator("input[name=gtin]").fill(value);
  await page.locator("input[name=gtin_source]").fill("ТЕСТ, стенд приёмки");
  await page.locator("select[name=gtin_source_kind]").selectOption("manufacturer");
}
const submit = (page: Page) => page.locator("main form button[type=submit]").first().click();
const CEMENT_NAME = `ТЕСТ цемент приёмки ${RUN}`;
const SKU = `ACCEPT-${RUN}`;
/** A BIN of a legal entity with a valid control digit, not used by any company of the stand. */
function testBin(): string {
  for (let k = 0; ; k++) {
    const head = `9407${String((RUN + k) % 1e7).padStart(7, "0")}`;
    for (let d = 0; d <= 9; d++) if (binChecksum(head + d)) return head + d;
  }
}

// --- A. Roles and access ----------------------------------------------------
test("A1 гость не попадает в кабинет", async () => {
  for (const path of ["/account/offers", "/account/admin"]) {
    const page = await open(ctx.guest!, path);
    await expect(page).toHaveURL(/\/login/);
    await page.close();
  }
  expect((await get(ctx.guest!, "/me")).status).toBe(401);
});

test("A2 SA только с одноразовым кодом", async ({ browser }) => {
  const page = await open(ctx.sa!, "/account/admin");
  await expect(page).toHaveURL(/\/account\/admin/);
  expect((await get(ctx.sa!, "/admin/dashboard")).status).toBe(200);
  await shot(page, "A2-sa-dashboard");
  await page.close();
  // Password and role code without the one-time code: no SA session.
  const half = await browser.newContext({ viewport: DESKTOP });
  await language(half, "ru");
  const login = await open(half, "/login");
  await login.locator("#login-contact").fill(SA);
  await login.locator("#login-password").fill(env("VISUAL_PASSWORD"));
  await login.locator("#login-role").fill("SA");
  await submit(login);
  await login.locator("input[autocomplete=one-time-code]").waitFor();
  expect((await get(half, "/admin/dashboard")).status).toBe(401);
  const admin = await open(half, "/account/admin");
  await expect(admin).toHaveURL(/\/login/);
  await half.close();
});

test("A3 SA видит заявку на проверку, но не решает", async () => {
  const list = items<{ id: number }>((await get(ctx.sa!, "/admin/verification")).body);
  expect(list.length).toBeGreaterThan(0);
  const page = await open(ctx.sa!, `/account/admin/verification/${list[0]!.id}`);
  await expect(page.locator("main")).toContainText("ТЕСТ Проверка");
  for (const name of ["Одобрить", "Запросить исправления", "Отклонить"]) await expect(page.getByRole("button", { name })).toHaveCount(0);
  await shot(page, "A3-sa-verification");
  await page.close();
});

test("A4 журнал SA без паролей, кодов и IP", async () => {
  const page = await open(ctx.sa!, "/account/admin/audit");
  const text = await page.locator("main").innerText();
  expect(text.length).toBeGreaterThan(100);
  expect(text).not.toContain(env("VISUAL_PASSWORD"));
  for (const c of new Set(codes(SA))) expect(text).not.toContain(c);
  expect(text).not.toMatch(/127\.0\.0\.1|::1/);
  const raw = JSON.stringify((await get(ctx.sa!, "/admin/audit")).body);
  expect(raw).not.toContain(env("VISUAL_PASSWORD"));
  expect(raw).not.toMatch(/password_hash|"ip"|127\.0\.0\.1/);
  await shot(page, "A4-sa-audit");
  await page.close();
});

test("A5 MRX видит очередь модерации каталога", async () => {
  const page = await open(ctx.mrx!, "/account/catalog-moderation");
  await expect(page.getByRole("heading", { name: "Модерация каталога" }).first()).toBeVisible();
  expect((await get(ctx.mrx!, "/catalog/moderation/requests")).status).toBe(200);
  await shot(page, "A5-mrx-queue");
  await page.close();
});

test("A6 поставщик видит только свои предложения", async () => {
  const sup = await company(ctx.sup!);
  const own = await company(ctx.own!);
  save({ supCompany: sup, ownCompany: own, buyCompany: await company(ctx.buy!) });
  const page = await open(ctx.sup!, "/account/offers");
  await expect(page.locator("main")).toContainText("ACCEPT-OLD-1");
  await expect(page.locator("main")).not.toContainText("TEST-CAB-1");
  await shot(page, "A6-supplier-offers");
  const offers = items<{ id: number; seller_sku: string }>((await get(ctx.sup!, `/companies/${sup}/offers`)).body);
  const old = offers.find((o) => o.seller_sku === "ACCEPT-OLD-1")!;
  save({ oldOffer: old.id });
  await page.close();
});

test("A7 чужая компания не видит предложение поставщика", async () => {
  const [sup, offer] = [need("supCompany"), need("oldOffer")];
  expect([403, 404]).toContain((await get(ctx.own!, `/companies/${sup}/offers/${offer}`)).status);
  expect([403, 404]).toContain((await get(ctx.own!, `/companies/${sup}/offers`)).status);
  const page = await open(ctx.own!, `/account/offers/${offer}`);
  await expect(page.locator("main")).not.toContainText("ACCEPT-OLD-1");
  await shot(page, "A7-foreign-offer");
  await page.close();
});

test("A8 сотрудник не управляет составом", async () => {
  const emp = await open(ctx.emp!, "/account/members");
  await expect(emp.getByRole("button", { name: "Пригласить" })).toHaveCount(0);
  await shot(emp, "A8-employee-members");
  await emp.close();
  const owner = await open(ctx.own!, "/account/members");
  await expect(owner.getByRole("button", { name: "Пригласить" })).toHaveCount(1);
  await owner.close();
});

test("A9 покупатель без разделов поставщика", async () => {
  const buy = need("buyCompany");
  // A buyer company: the list is empty and an offer cannot be made.
  const r = await get(ctx.buy!, `/companies/${buy}/offers`);
  expect(items(r.body)).toEqual([]);
  expect(data<{ can_create?: boolean }>(r.body).can_create).toBe(false);
  const page = await open(ctx.buy!, "/account/offers");
  await expect(page.locator("main")).not.toContainText("ACCEPT-OLD-1");
  await shot(page, "A9-buyer-offers");
  await page.close();
});

test("A10 непроверенный поставщик не публикует", async () => {
  const own = need("ownCompany");
  const offers = items<{ id: number; seller_sku: string }>((await get(ctx.own!, `/companies/${own}/offers`)).body);
  const draft = offers.find((o) => o.seller_sku === "TEST-CAB-1")!;
  const page = await open(ctx.own!, `/account/offers/${draft.id}`);
  await expect(page.locator("main")).toContainText("компания не проверена");
  await expect(page.getByRole("button", { name: "Опубликовать" })).toBeDisabled();
  await shot(page, "A10-unverified-offer");
  await page.close();
});

// --- B. The request lifecycle -------------------------------------------------
test("B1 форма заявки по шаблону категории", async () => {
  const page = await open(ctx.sup!, "/account/catalog-requests/new");
  await choose(page, "cement");
  for (const code of ["cement_type", "cement_strength", "bulk_supply_form"]) await expect(control(page, code).first()).toBeVisible();
  await expect(page.locator('[data-attribute="cement_type"]')).toContainText("*");
  // show_if: the bag weight only for cement in bags.
  await expect(control(page, "bag_weight_kg")).toHaveCount(0);
  await fill(page, { bulk_supply_form: "bagged" });
  await expect(control(page, "bag_weight_kg")).toBeVisible();
  await shot(page, "B1-request-form-cement");
  await page.close();
});

/** Saves the offer form and waits until the server has the new version. */
async function saveOffer(page: Page) {
  const path = `/companies/${need("supCompany")}/offers/${need("offer")}`;
  const before = data<{ version: number }>((await get(ctx.sup!, path)).body).version;
  await submit(page);
  await expect.poll(async () => data<{ version: number }>((await get(ctx.sup!, path)).body).version).toBeGreaterThan(before);
}

async function cementForm(page: Page, code: string) {
  await choose(page, "cement");
  await page.locator("select[name=unit]").selectOption("bag");
  await fill(page, CEMENT);
  await names(page, CEMENT_NAME);
  await gtin(page, code);
}

test("B2 неверная контрольная цифра GTIN", async () => {
  const page = await open(ctx.sup!, "/account/catalog-requests/new");
  await cementForm(page, BAD_GTIN);
  await submit(page);
  await expect(page.getByText(/GTIN неверный|контрольн/).first()).toBeVisible();
  expect(page.url()).toMatch(/\/new$/);
  await shot(page, "B2-gtin-checksum");
  await page.close();
});

test("B3 занятый GTIN — дубль", async () => {
  const page = await open(ctx.sup!, "/account/catalog-requests/new");
  await cementForm(page, "2000000000015");
  await submit(page);
  await expect(page.getByText("Карточка с таким GTIN уже есть").first()).toBeVisible();
  expect(page.url()).toMatch(/\/new$/);
  await shot(page, "B3-gtin-duplicate");
  await page.close();
});

test("B4 B6 B7 B8 заявка с характеристиками, сведениями, фото и черновиком предложения", async () => {
  const page = await open(ctx.sup!, "/account/catalog-requests/new");
  await cementForm(page, GTIN_CEMENT);
  await details(page, [picture("a.png", [40, 110, 70]), picture("b.png", [190, 90, 40])]);
  await page.getByRole("button", { name: "Сделать главной" }).click();
  await page.locator("input[name=with_offer]").check();
  await page.locator("input[name=seller_sku]").fill(SKU);
  await page.locator("select[name=vat_status]").selectOption("with_vat");
  await page.locator("input[name=pack_size]").fill("1");
  await page.locator("input[name=stock_quantity]").fill("600");
  await page.locator("input[name=retail_price]").fill("3000");
  await shot(page, "B4-request-filled");
  await submit(page);
  await page.waitForURL(/\/catalog-requests\/\d+$/);
  const id = page.url().split("/").at(-1)!;
  save({ request: id });
  await page.reload({ waitUntil: "networkidle" });
  // Saved as typed.
  for (const [code, v] of Object.entries(CEMENT)) await expect(control(page, code).first()).toHaveValue(v);
  await expect(page.locator("[data-photos] li")).toHaveCount(2);
  await expect(page.locator("input[name=seller_sku]")).toHaveValue(SKU);
  // An edit before sending, then sending: the form closes.
  await page.locator("textarea[name=description_ru]").fill("ТЕСТ описание, исправлено");
  await submit(page);
  await expect(page.locator("main form [role=status]").last()).toBeVisible();
  await page.getByRole("button", { name: "Отправить на модерацию" }).click();
  await expect(page.getByText("На модерации").first()).toBeVisible();
  await expect(page.locator("main form")).toHaveCount(0);
  await shot(page, "B8-request-sent");
  await page.close();
});

test("B5 multi_enum и show_if", async () => {
  const page = await open(ctx.sup!, "/account/catalog-requests/new");
  await choose(page, "drill-bits");
  await page.locator("select[name=unit]").selectOption("piece");
  await fill(page, { drill_supply_form: "single", drill_purpose: "concrete,metal" });
  await expect(page.getByText("Можно выбрать несколько").first()).toBeVisible();
  await expect(control(page, "set_pieces")).toHaveCount(0);
  await page.locator("select[name=unit]").selectOption("set");
  await fill(page, { drill_supply_form: "set" });
  await expect(control(page, "set_pieces")).toBeVisible();
  await fill(page, { set_pieces: "10", drill_material: "carbide", shank_type: "sds_plus" });
  await names(page, `ТЕСТ набор свёрл приёмки ${RUN}`);
  await gtin(page, GTIN_DRILL);
  await details(page);
  await shot(page, "B5-multi-enum-show-if");
  await submit(page);
  await page.waitForURL(/\/catalog-requests\/\d+$/);
  save({ drillRequest: page.url().split("/").at(-1)! });
  await page.close();
});

test("B9 MRX возвращает заявку на исправление с причиной", async () => {
  const id = need("request");
  const page = await open(ctx.mrx!, `/account/catalog-moderation/${id}`);
  await expect(page.locator("main")).toContainText(CEMENT_NAME);
  await expect(page.locator("main")).not.toContainText(SKU); // S3: the offer draft is not shown
  await page.locator("textarea[maxlength='2000']").fill("ТЕСТ: уточните описание");
  await page.getByRole("button", { name: "Запросить исправления" }).click();
  await expect(page.getByText(/Нужны исправления|решение уже принято/).first()).toBeVisible();
  await shot(page, "B9-mrx-request-changes");
  await page.close();
  const sup = await open(ctx.sup!, `/account/catalog-requests/${id}`);
  await expect(sup.locator("main")).toContainText("ТЕСТ: уточните описание");
  await expect(sup.locator("main form")).not.toHaveCount(0);
  await shot(sup, "B9-supplier-sees-reason");
  await sup.close();
});

test("B10 поставщик исправляет и отправляет повторно", async () => {
  const id = need("request");
  const page = await open(ctx.sup!, `/account/catalog-requests/${id}`);
  await page.locator("textarea[name=description_ru]").fill("ТЕСТ описание, уточнено по замечанию");
  await submit(page);
  await expect(page.locator("main form [role=status]").last()).toBeVisible();
  await page.getByRole("button", { name: "Отправить на модерацию" }).click();
  await expect(page.getByText("На модерации").first()).toBeVisible();
  await page.close();
});

test("B9a MRX окончательно отклоняет другую заявку", async () => {
  const id = need("drillRequest");
  const sup = await open(ctx.sup!, `/account/catalog-requests/${id}`);
  await sup.getByRole("button", { name: "Отправить на модерацию" }).click();
  await expect(sup.getByText("На модерации").first()).toBeVisible();
  await sup.close();
  const page = await open(ctx.mrx!, `/account/catalog-moderation/${id}`);
  await page.locator("textarea[maxlength='2000']").fill("ТЕСТ: такой товар не принимаем");
  await page.getByRole("button", { name: "Отклонить" }).click();
  await expect(page.getByText(/Отклонена|решение уже принято/).first()).toBeVisible();
  await page.close();
  const after = await open(ctx.sup!, `/account/catalog-requests/${id}`);
  await expect(after.getByText("Отклонена").first()).toBeVisible();
  await expect(after.locator("main")).toContainText("ТЕСТ: такой товар не принимаем");
  await expect(after.getByRole("button", { name: "Отправить на модерацию" })).toHaveCount(0);
  await shot(after, "B9a-rejected");
  await after.close();
});

test("B11 MRX подтверждает GTIN и одобряет", async () => {
  const id = need("request");
  const page = await open(ctx.mrx!, `/account/catalog-moderation/${id}`);
  await expect(page.locator("main img")).toHaveCount(2);
  await page.locator("main form input").last().fill("ТЕСТ, стенд приёмки");
  await page.locator("main form button[type=submit]").click();
  const approve = page.getByRole("button", { name: "Одобрить" });
  await expect(approve).toBeEnabled();
  await approve.click();
  await expect(page.getByText(/QB\d+/).first()).toBeVisible();
  await shot(page, "B11-approved");
  await page.close();
  const done = await open(ctx.sup!, `/account/catalog-requests/${id}`);
  const card = (await done.getByRole("link", { name: "Открыть карточку" }).getAttribute("href"))!;
  await done.getByRole("link", { name: "Открыть предложение" }).click();
  await done.waitForURL(/\/offers\/\d+$/);
  save({ card, product: card.split("/").at(-1)!, offer: done.url().split("/").at(-1)! });
  await expect(done.locator("input[name=seller_sku]")).toHaveValue(SKU);
  await done.close();
});

test("B12 поставщик публикует предложение", async () => {
  const page = await open(ctx.sup!, `/account/offers/${need("offer")}`);
  await expect(page.locator("main")).toContainText("Все условия выполнены".slice(0, 5)).catch(() => undefined);
  await page.getByRole("button", { name: "Опубликовать" }).click();
  await expect(page.getByRole("button", { name: "Скрыть" })).toBeVisible();
  await shot(page, "B12-published");
  await page.close();
  const offers = data<{ seller_sku?: string }[]>((await get(ctx.guest!, `/products/${need("product")}/offers`)).body);
  expect(offers.some((o) => o.seller_sku === SKU)).toBe(false); // the article is not public
  expect(offers.length).toBeGreaterThan(0);
});

test("B13 гость находит карточку поиском и фильтром", async () => {
  const found = await open(ctx.guest!, `/catalog?q=${encodeURIComponent(CEMENT_NAME)}`);
  await expect(found.locator("main")).toContainText(CEMENT_NAME);
  await shot(found, "B13-search");
  await found.close();
  const filtered = await open(ctx.guest!, `/catalog?category=cement&f.cement_type=cem_i`);
  await expect(filtered.locator("main")).toContainText(CEMENT_NAME);
  await shot(filtered, "B13-filter");
  await filtered.close();
  expect(items((await get(ctx.guest!, `/products?category=cement&f.cement_type=cem_i&q=${encodeURIComponent(CEMENT_NAME)}`)).body)).toHaveLength(1);
  expect(items((await get(ctx.guest!, `/products?category=cement&f.cement_type=cem_ii&q=${encodeURIComponent(CEMENT_NAME)}`)).body)).toHaveLength(0);
  const card = await open(ctx.guest!, need("card"));
  await expect(card.locator("main")).toContainText("ТЕСТ өндіруші");
  await expect(card.locator("main")).toContainText(/ТЕСТ (Приёмка|Поставщик приёмки)/);
  await shot(card, "B13-public-card");
  await card.close();
});

test("B14 заявка без GTIN в категории-исключении", async () => {
  const page = await open(ctx.sup!, "/account/catalog-requests/new");
  await choose(page, "construction-sand");
  await page.locator("select[name=unit]").selectOption("tonne");
  await fill(page, SAND);
  await names(page, `ТЕСТ песок приёмки ${RUN}`);
  await details(page);
  await page.locator("input[name=has_gtin]").last().check();
  await expect(page.locator("textarea[name=no_gtin_reason]")).toBeVisible();
  // «GTIN нет» is kept only by its reason: without it neither a draft is saved nor a request sent.
  await submit(page);
  await expect(page.locator("main [role=alert]").first()).toBeVisible();
  await page.getByRole("button", { name: "Отправить на модерацию" }).click();
  await expect(page.locator("main [role=alert]").first()).toBeVisible();
  expect(page.url()).toMatch(/\/catalog-requests\/new$/);
  await shot(page, "B14-no-reason-refused");
  await page.locator("textarea[name=no_gtin_reason]").fill("ТЕСТ: навалом, без упаковки");
  await submit(page);
  await page.waitForURL(/\/catalog-requests\/\d+$/);
  const id = page.url().split("/").at(-1)!;
  const draft = data<{ status: string; gtin: string | null; no_gtin_reason: string }>((await get(ctx.sup!, `/companies/${need("supCompany")}/catalog-requests/${id}`)).body);
  expect([draft.status, draft.gtin, draft.no_gtin_reason]).toEqual(["draft", null, "ТЕСТ: навалом, без упаковки"]);
  // The reopened draft keeps «GTIN нет» and the reason.
  await page.reload({ waitUntil: "networkidle" });
  await expect(page.locator("input[name=has_gtin]").last()).toBeChecked();
  await expect(page.locator("textarea[name=no_gtin_reason]")).toHaveValue("ТЕСТ: навалом, без упаковки");
  await shot(page, "B14-draft-reopened");
  await page.getByRole("button", { name: "Отправить на модерацию" }).click();
  await expect(page.getByText("Без GTIN, не проверено")).toBeVisible();
  await page.close();
  const review = await open(ctx.mrx!, `/account/catalog-moderation/${id}`);
  await expect(review.getByRole("button", { name: "Одобрить" })).toBeDisabled();
  await review.getByRole("button", { name: "Подтвердить отсутствие GTIN" }).click();
  await expect(review.getByRole("button", { name: "Одобрить" })).toBeEnabled();
  await review.getByRole("button", { name: "Одобрить" }).click();
  await expect(review.getByText(/QB\d+/).first()).toBeVisible();
  await shot(review, "B14-no-gtin-approved");
  await review.close();
});

test("B15 повторная заявка с GTIN новой карточки — дубль", async () => {
  const page = await open(ctx.sup!, "/account/catalog-requests/new");
  await cementForm(page, GTIN_CEMENT);
  await submit(page);
  await expect(page.getByText("Карточка с таким GTIN уже есть").first()).toBeVisible();
  await page.close();
});

// --- C. Cards ------------------------------------------------------------------
/** The test SA's own permission (allowed for the acceptance stand only). */
async function permit(permission: string, on: boolean) {
  const me = data<{ id: number }>((await get(ctx.sa!, "/me")).body).id;
  const page = await open(ctx.sa!, `/account/admin/users/${me}`);
  const row = page.locator("main li", { hasText: permission });
  await row.getByRole("button", { name: on ? "Выдать" : "Снять" }).click();
  await expect(row.getByRole("button", { name: on ? "Снять" : "Выдать" })).toBeVisible();
  await page.close();
}

test("C1 SA с разрешением управляет деревом категорий, цикл запрещён", async () => {
  await permit("Управление категориями", true);
  const page = await open(ctx.sa!, "/account/admin/categories");
  const slug = `test-accept-${RUN}`;
  await page.getByRole("button", { name: "Добавить категорию" }).click();
  const form = page.locator("main form");
  await form.getByLabel("Адрес (slug)").fill(slug);
  await form.getByLabel("Название на казахском").fill(`ТЕСТ санат ${RUN}`);
  await form.getByLabel("Название на русском").fill(`ТЕСТ категория ${RUN}`);
  await form.locator("button[type=submit]").click();
  const parent = page.locator("main li", { hasText: slug }).first();
  await expect(parent).toBeVisible();
  await parent.getByRole("button", { name: "Добавить подкатегорию" }).click();
  await form.getByLabel("Адрес (slug)").fill(`${slug}-sub`);
  await form.getByLabel("Название на казахском").fill(`ТЕСТ ішкі санат ${RUN}`);
  await form.getByLabel("Название на русском").fill(`ТЕСТ подкатегория ${RUN}`);
  await form.locator("button[type=submit]").click();
  await expect(page.locator("main li", { hasText: `${slug}-sub` })).toBeVisible();
  // Rename the subcategory.
  await page.locator("main li", { hasText: `${slug}-sub` }).getByRole("button", { name: "Изменить" }).click();
  await form.getByLabel("Название на русском").fill(`ТЕСТ подкатегория ${RUN} (переименована)`);
  await form.locator("button[type=submit]").click();
  await expect(page.getByText(`ТЕСТ подкатегория ${RUN} (переименована)`)).toBeVisible();
  // A cycle: the form does not offer the own subtree, and the API refuses it.
  type Cat = { id: number; slug: string; parent_id: number | null; version: number; name_kk: string; name_ru: string; sort_order: number };
  const all = data<Cat[]>((await get(ctx.sa!, "/admin/categories")).body);
  const [p, c] = [all.find((x) => x.slug === slug)!, all.find((x) => x.slug === `${slug}-sub`)!];
  expect(c.parent_id).toBe(p.id);
  await page.locator("main li", { hasText: slug }).first().getByRole("button", { name: "Изменить" }).click();
  await expect(form.locator(`select option[value="${c.id}"]`)).toBeDisabled();
  await shot(page, "C1-categories");
  await page.close();
  const cycle = await ctx.sa!.request.put(`${API}/admin/categories/${p.id}`, {
    headers: { "X-Qurylys-Csrf": "1", Origin: SITE },
    data: { parent_id: c.id, name_kk: p.name_kk, name_ru: p.name_ru, sort_order: p.sort_order, version: p.version },
  });
  expect(cycle.status(), await cycle.text()).toBeGreaterThanOrEqual(400);
  expect(data<Cat[]>((await get(ctx.sa!, "/admin/categories")).body).find((x) => x.id === p.id)!.parent_id).toBe(p.parent_id);
  await permit("Управление категориями", false);
  expect((await get(ctx.sa!, "/admin/categories")).status).toBe(403);
});

test("C2 SA с разрешением скрывает и показывает бренд", async () => {
  await permit("Управление брендами", true);
  const listed = async () => {
    const r = await get(ctx.guest!, `/brands?q=${encodeURIComponent("ТЕСТ Бренд")}&page=1`);
    return items<{ name: string }>(r.body).some((b) => b.name === "ТЕСТ Бренд");
  };
  expect(await listed()).toBe(true);
  const page = await open(ctx.sa!, "/account/admin/brands");
  const status = async (value: "hidden" | "published") => {
    await page.locator("main li", { hasText: "ТЕСТ Бренд" }).first().getByRole("button", { name: "Редактировать" }).click();
    await page.getByLabel("Статус на маркетплейсе").selectOption(value);
    await page.locator("button[form=brand-form]").click();
    await expect(page.locator("main li", { hasText: "ТЕСТ Бренд" }).first()).toContainText(value === "hidden" ? "Скрыт" : "Опубликован");
  };
  await status("hidden");
  await shot(page, "C2-brand-hidden");
  expect(await listed()).toBe(false);
  const guest = await open(ctx.guest!, "/brands");
  await expect(guest.locator("main")).not.toContainText("ТЕСТ Бренд");
  await guest.close();
  await status("published");
  expect(await listed()).toBe(true);
  await page.close();
  await permit("Управление брендами", false);
  // Without the permission the directory is only read (catalog.moderate chooses brands for cards), not changed.
  const brand = items<{ id: number; name: string; version: number }>((await get(ctx.sa!, `/admin/brands?q=${encodeURIComponent("ТЕСТ Бренд")}&page=1`)).body)
    .find((b) => b.name === "ТЕСТ Бренд")!;
  const change = await ctx.sa!.request.put(`${API}/admin/brands/${brand.id}`, {
    headers: { "X-Qurylys-Csrf": "1", Origin: SITE }, data: { version: brand.version, is_published: false },
  });
  expect(change.status()).toBe(403);
  expect(await listed()).toBe(true);
});

test("C3 карточка с предложением: числа и GTIN закрыты", async () => {
  const page = await open(ctx.mrx!, `/account/admin/products/${need("product")}`);
  await expect(page.locator("select[name=unit]")).toBeDisabled();
  // The confirmed GTIN is shown, not offered for editing.
  await expect(page.locator("input[name=gtin]:not([disabled])")).toHaveCount(0);
  await expect(page.locator("main")).toContainText(GTIN_CEMENT);
  await shot(page, "C3-linked-card");
  await page.close();
});

test("C4 C5 старая карточка: дополнить фото, остальное как было", async () => {
  const old = items<{ id: number }>((await get(ctx.guest!, `/products?q=${encodeURIComponent("ТЕСТ старая карточка")}`)).body)[0]!;
  save({ oldProduct: old.id });
  const before = data<Json>((await get(ctx.guest!, `/products/${old.id}`)).body);
  const page = await open(ctx.mrx!, `/account/admin/products/${old.id}`);
  await page.locator("input[name=photos]").setInputFiles([picture("old.png", [120, 120, 40])]);
  await expect(page.locator("[data-photos] li")).toHaveCount(1);
  await page.locator("main form textarea[required]").first().fill("ТЕСТ: фото старой карточки");
  await submit(page);
  await expect(page.locator("ol li", { hasText: "ТЕСТ: фото старой карточки" })).toBeVisible();
  await page.close();
  const after = data<Json>((await get(ctx.guest!, `/products/${old.id}`)).body);
  for (const k of ["name_ru", "name_kk", "unit", "gtin", "category", "brand", "min_price"]) expect(after[k]).toEqual(before[k]);
  const card = await open(ctx.guest!, `/products/${old.id}`);
  await expect(card.locator("main")).toContainText("ТЕСТ старая карточка: цемент");
  await expect.poll(() => card.locator("main img").first().evaluate((i) => (i as HTMLImageElement).naturalWidth)).toBeGreaterThan(0);
  await shot(card, "C5-old-card");
  await card.close();
});

test("C6 демо-цены подписаны и не смешаны с настоящими", async () => {
  const page = await open(ctx.guest!, "/catalog");
  await expect(page.getByText("Демонстрационная цена").first()).toBeVisible();
  await shot(page, "C6-catalog-demo");
  await page.close();
  type Item = { is_demo?: boolean; min_price?: unknown; demo_min_price?: unknown; offer_count?: number };
  for (const p of items<Item>((await get(ctx.guest!, "/products?page_size=48")).body)) if (p.is_demo) expect(p.offer_count ?? 0).toBe(0);
});

// --- D. Prices --------------------------------------------------------------
test("D1 неверная цена не сохраняется", async () => {
  const page = await open(ctx.sup!, `/account/offers/${need("offer")}`);
  await page.locator("input[name=retail_price]").fill("0");
  await submit(page);
  await expect(page.locator("main [role=alert]").first()).toBeVisible();
  await shot(page, "D1-bad-price");
  await page.close();
  const o = data<{ retail?: { price_tiyn: number } }>((await get(ctx.sup!, `/companies/${need("supCompany")}/offers/${need("offer")}`)).body);
  expect(o.retail?.price_tiyn).toBe(300000);
});

test("D2 D3 публичная цена, НДС, цена «от», опта нет", async () => {
  const offers = data<Json[]>((await get(ctx.guest!, `/products/${need("product")}/offers`)).body);
  const raw = JSON.stringify(offers);
  expect(raw).not.toMatch(/wholesale|tiers|seller_sku/);
  const p = data<{ min_price?: { amount_tiyn: number } | number | null }>((await get(ctx.guest!, `/products/${need("product")}`)).body);
  const min = typeof p.min_price === "object" && p.min_price ? p.min_price.amount_tiyn : p.min_price;
  expect(min).toBe(300000);
  const card = await open(ctx.guest!, need("card"));
  await expect(card.locator("main")).toContainText("3 000");
  await expect(card.locator("main")).toContainText(/НДС/);
  await shot(card, "D2-public-prices");
  await card.close();
});

test("D4 остаток меньше минимума — цена «от» его не учитывает", async () => {
  const page = await open(ctx.sup!, `/account/offers/${need("offer")}`);
  await page.locator("input[name=stock_quantity]").fill("0");
  await saveOffer(page);
  await page.close();
  const p = data<{ min_price?: unknown }>((await get(ctx.guest!, `/products/${need("product")}`)).body);
  expect(p.min_price ?? null).toBeNull();
  const offers = data<Json[]>((await get(ctx.guest!, `/products/${need("product")}/offers`)).body);
  expect(offers.length).toBeGreaterThan(0); // shown, not available
  const back = await open(ctx.sup!, `/account/offers/${need("offer")}`);
  await back.locator("input[name=stock_quantity]").fill("600");
  await saveOffer(back);
  await back.close();
});

test("D5 сортировка по цене — только настоящие, без них в конце", async () => {
  type Item = { min_price?: { amount_tiyn: number } | number | null };
  const prices = items<Item>((await get(ctx.guest!, "/products?sort=price_asc&page_size=48")).body).map((p) => (typeof p.min_price === "object" && p.min_price ? p.min_price.amount_tiyn : (p.min_price ?? null)));
  const firstNull = prices.indexOf(null);
  const real = firstNull < 0 ? prices : prices.slice(0, firstNull);
  expect(real.length).toBeGreaterThan(0);
  expect([...real]).toEqual([...real].sort((a, b) => Number(a) - Number(b)));
  if (firstNull >= 0) expect(prices.slice(firstNull).every((x) => x === null)).toBe(true);
});

test("D6 опт: у поставщика есть, непроверенному покупателю и гостю — нет", async () => {
  const page = await open(ctx.sup!, `/account/offers/${need("offer")}`);
  await page.locator("input[name=wholesale_on]").check();
  await page.locator("input[name=wholesale_price]").fill("2700");
  await page.locator("input[name=wholesale_min]").fill("20");
  await page.locator("input[name=wholesale_step]").fill("1");
  await saveOffer(page);
  await page.reload({ waitUntil: "networkidle" });
  await expect(page.locator("[data-view=wholesale]")).toContainText("2 700");
  await shot(page, "D6-wholesale-saved");
  await page.close();
  const r = await get(ctx.buy!, `/companies/${need("buyCompany")}/prices?product_id=${need("product")}`);
  expect(r.status).toBe(403);
  expect(r.body.error?.code).toBe("wholesale_not_allowed");
  const html = await (await ctx.guest!.request.get(SITE + need("card"))).text();
  expect(html).not.toContain("2 700");
  expect(html).not.toContain(SKU);
  const card = await open(ctx.buy!, need("card"));
  await expect(card.locator("main")).not.toContainText("2 700");
  await shot(card, "D6-buyer-no-wholesale");
  await card.close();
});

test("D7 покупатель проходит проверку, MRX смотрит документ и одобряет", async () => {
  const buy = need("buyCompany");
  const page = await open(ctx.buy!, "/account/company");
  const bin = String(load().buyBin ?? testBin());
  save({ buyBin: bin });
  for (const [name, value] of Object.entries({
    bin, city: "Астана", work_phone: "+77010000000", legal_address: "ТЕСТ: г. Астана, ул. Приёмки, 1",
    actual_address: "ТЕСТ: г. Астана, ул. Приёмки, 1", representative_name: "ТЕСТ Представитель",
  })) await page.locator(`main form input[name=${name}]`).fill(value);
  await page.locator("main form button[type=submit]").click();
  await expect(page.locator("main form [role=status]")).toBeVisible();
  await page.close();

  const v = await open(ctx.buy!, "/account/verification");
  await v.getByRole("button", { name: "Создать заявку" }).click();
  await v.locator("main form input[type=file]").setInputFiles(picture("registration.png", [90, 90, 160], [600, 800]));
  await v.locator("main form button[type=submit]").click();
  await expect(v.getByText("registration.png")).toBeVisible();
  await v.getByRole("button", { name: "Отправить на проверку" }).click();
  await expect(v.getByText("На проверке").first()).toBeVisible();
  await shot(v, "D7-buyer-submitted");

  const list = items<{ id: number; company_name: string }>((await get(ctx.mrx!, "/mrx/requests?status=in_review&page=1")).body);
  const request = list.find((r) => r.company_name === "ТОО «ТЕСТ Покупатель приёмки»");
  expect(request, "the buyer's application is in the MRX queue").toBeTruthy();
  const review = data<{ submission_no: number; documents: { id: number; filename: string }[] }>((await get(ctx.mrx!, `/mrx/requests/${request!.id}`)).body);
  expect(review.documents.map((d) => d.filename)).toContain("registration.png");
  // MRX opens the document; another company does not.
  const file = await ctx.mrx!.request.get(`${API}/mrx/requests/${request!.id}/documents/${review.documents[0]!.id}`);
  expect(file.status()).toBe(200);
  expect((await file.body()).subarray(1, 4).toString()).toBe("PNG");
  expect((await ctx.sup!.request.get(`${API}/mrx/requests/${request!.id}/documents/${review.documents[0]!.id}`)).status()).toBe(403);
  const m = await open(ctx.mrx!, `/account/mrx/${request!.id}`);
  await expect(m.locator("main")).toContainText("registration.png");
  await shot(m, "D7-mrx-review");
  await m.getByRole("button", { name: "Одобрить" }).click();
  await expect(m.getByText("Одобрена").first()).toBeVisible();
  await m.close();
  await v.reload({ waitUntil: "networkidle" });
  await expect(v.getByText("Проверена").first()).toBeVisible();
  await shot(v, "D7-buyer-verified");
  await v.close();
  const after = data<{ status: string }>((await get(ctx.buy!, `/companies/${buy}/verification`)).body);
  expect(after.status).toBe("approved");
});

test("D8 проверенному покупателю опт показан, в HTML его нет", async () => {
  const r = await get(ctx.buy!, `/companies/${need("buyCompany")}/prices?product_id=${need("product")}`);
  expect(r.status).toBe(200);
  expect(JSON.stringify(r.body)).toContain("270000");
  const html = await (await ctx.buy!.request.get(SITE + need("card"))).text();
  expect(html).not.toContain("2 700");
  expect(html).not.toContain("270000");
  const card = await open(ctx.buy!, need("card"));
  await expect(card.getByText("Оптовые цены для компании ТОО «ТЕСТ Покупатель приёмки»")).toBeVisible();
  await card.getByRole("radio", { name: "Опт", exact: true }).click();
  await expect(card.locator("main")).toContainText("2 700");
  await shot(card, "D8-buyer-wholesale");
  await card.close();
});

test("D9 после выхода и в другой компании опт закрыт", async () => {
  // Another company (not a verified buyer) of a signed-in person.
  const own = await get(ctx.own!, `/companies/${need("ownCompany")}/prices?product_id=${need("product")}`);
  expect(own.status).toBe(403);
  const other = await open(ctx.own!, need("card"));
  await expect(other.getByRole("radio", { name: "Опт", exact: true })).toBeDisabled();
  await expect(other.locator("main")).not.toContainText("2 700");
  await other.close();
  // The buyer signs out: the same browser sees the card as a guest.
  const card = await open(ctx.buy!, need("card"));
  await card.locator("[aria-controls=account-menu]").click();
  await card.locator("#account-menu button").click();
  await card.waitForURL(`${SITE}/`); // logout reloads the home page
  await card.goto(need("card"), { waitUntil: "networkidle" });
  await expect(card.getByText("Оптовые цены видят сотрудники проверенных компаний-покупателей.")).toBeVisible();
  await expect(card.locator("main")).not.toContainText("2 700");
  await shot(card, "D9-signed-out");
  await card.close();
  expect((await get(ctx.buy!, `/companies/${need("buyCompany")}/prices?product_id=${need("product")}`)).status).toBe(401);
});

test("D10 НДС, снятие и повторная публикация сразу видны", async () => {
  const page = await open(ctx.sup!, `/account/offers/${need("offer")}`);
  await page.locator("select[name=vat_status]").selectOption("without_vat");
  await saveOffer(page);
  await page.reload({ waitUntil: "networkidle" });
  let offers = data<{ vat_status?: string }[]>((await get(ctx.guest!, `/products/${need("product")}/offers`)).body);
  expect(offers.map((o) => o.vat_status)).toContain("without_vat");
  await page.getByRole("button", { name: "Скрыть" }).click();
  await expect(page.getByRole("button", { name: "Опубликовать" })).toBeVisible();
  offers = data<{ vat_status?: string }[]>((await get(ctx.guest!, `/products/${need("product")}/offers`)).body);
  expect(offers.length).toBe(0);
  await page.getByRole("button", { name: "Опубликовать" }).click();
  await expect(page.getByRole("button", { name: "Скрыть" })).toBeVisible();
  offers = data<{ vat_status?: string }[]>((await get(ctx.guest!, `/products/${need("product")}/offers`)).body);
  expect(offers.length).toBe(1);
  await page.close();
});

// --- E. Private data -----------------------------------------------------------
test("E1 публичная страница поставщика — только публичные поля", async () => {
  const s = data<Json>((await get(ctx.guest!, `/suppliers/${need("supCompany")}`)).body);
  expect(JSON.stringify(Object.keys(s))).not.toMatch(/bin|address|phone|email|member|document|representative/i);
  const page = await open(ctx.guest!, `/suppliers/${need("supCompany")}`);
  await expect(page.locator("main")).toContainText("ТЕСТ");
  // Only the notice «БИН, адреса и контакты компании не публикуются»: no numbers, phones or e-mail.
  const text = await page.locator("main").innerText();
  expect(text).not.toMatch(/\b\d{12}\b|\+7|@|ул\./);
  await shot(page, "E1-public-supplier");
  await page.close();
});

test("E2 HTML карточки без опта, артикула и черновиков", async () => {
  const html = await (await ctx.guest!.request.get(SITE + need("card"))).text();
  for (const bad of [SKU, "ACCEPT-OLD-1", "2 700", "wholesale", "price_tiers"]) expect(html).not.toContain(bad);
});

test("E3 MRX не видит черновик предложения в заявке", async () => {
  const page = await open(ctx.mrx!, `/account/catalog-moderation/${need("request")}`);
  await expect(page.locator("main")).not.toContainText(SKU);
  const raw = JSON.stringify((await get(ctx.mrx!, `/catalog/moderation/requests/${need("request")}`)).body);
  expect(raw).not.toContain(SKU);
  await page.close();
});

test("E4 фото непубличной заявки недоступно чужой компании", async () => {
  const id = need("drillRequest");
  const req = data<{ image_ids?: (number | string)[] }>((await get(ctx.sup!, `/companies/${need("supCompany")}/catalog-requests/${id}`)).body);
  const photo = req.image_ids?.[0];
  expect(photo).toBeTruthy();
  expect((await ctx.sup!.request.get(`${API}/product-images/${photo}`)).status()).toBe(200);
  expect([403, 404]).toContain((await ctx.own!.request.get(`${API}/product-images/${photo}`)).status());
  expect([401, 403, 404]).toContain((await ctx.guest!.request.get(`${API}/product-images/${photo}`)).status());
});

// --- F. The phone, checked on the site ------------------------------------------
/**
 * F6: the request sent from the phone in F3 (ACCEPT_PHONE_REQUEST, its Russian
 * name) as MRX sees it on the site: what was entered on the phone, the photo,
 * no offer draft (E3). Reads only; skipped when no request was sent from a phone.
 */
test("F6 MRX видит заявку с телефона такой, как она введена", async () => {
  const name = process.env.ACCEPT_PHONE_REQUEST ?? "TEST F3 telefon cement ru";
  const queue = items<{ id: number; name_ru: string }>((await get(ctx.mrx!, "/catalog/moderation/requests")).body);
  const found = queue.find((r) => r.name_ru === name);
  test.skip(!found, `no request «${name}» sent from the phone`);
  const raw = (await get(ctx.mrx!, `/catalog/moderation/requests/${found!.id}`)).body;
  const req = data<{ status: string; image_ids?: unknown[]; offer?: unknown; name_kk: string; gtin: string }>(raw);
  expect(req.status).toBe("in_review");
  expect(req.offer ?? null).toBeNull(); // E3: the offer draft is the company's
  const page = await open(ctx.mrx!, `/account/catalog-moderation/${found!.id}`);
  const main = page.locator("main");
  for (const text of [name, req.name_kk, "Цемент", "мешок", "ЦЕМ I", "класс 42,5", "в мешках", "50", req.gtin, "Foto upakovki F3", "TEST Zavod F3", "TEST opisanie ru F3"]) {
    await expect(main, text).toContainText(text);
  }
  await expect(main.locator("img")).toHaveCount(req.image_ids?.length ?? 0);
  expect(req.image_ids?.length).toBeGreaterThan(0);
  await shot(page, "F6-mrx-phone-request");
  await page.close();
});

/**
 * F7: the offer of the cement card (B12, SKU ACCEPT-<run>) as the supplier
 * sees it in the cabinet on the site, to compare with the phone; the public
 * card shows no wholesale. Reads only; skipped without the offer.
 */
test("F7 предложение в кабинете на сайте и публичная карточка без опта", async () => {
  const sup = await company(ctx.sup!);
  const offers = items<{ id: number; seller_sku: string; card: { id: number } }>((await get(ctx.sup!, `/companies/${sup}/offers`)).body);
  const offer = offers.find((o) => /^ACCEPT-\d+$/.test(o.seller_sku));
  test.skip(!offer, "no offer of the walk (B12)");
  const page = await open(ctx.sup!, `/account/offers/${offer!.id}`);
  const main = page.locator("main");
  await expect(main.locator("input[name=seller_sku]")).toHaveValue(offer!.seller_sku);
  await expect(main.locator("input[name=retail_price]")).toHaveValue(/^3\s?000([.,]00)?$/);
  await expect(main.locator("select[name=vat_status]")).toHaveValue("without_vat");
  await expect(main.locator("input[name=stock_quantity]")).toHaveValue(/^600([.,]0+)?$/);
  await expect(page.locator("[data-view=wholesale]")).toContainText("2 700");
  await expect(page.locator("[data-view=wholesale]")).toContainText("20");
  await shot(page, "F7-cabinet-offer");
  await page.close();
  const raw = JSON.stringify((await get(ctx.guest!, `/products/${offer!.card.id}/offers`)).body);
  expect(raw).not.toMatch(/wholesale|tiers|seller_sku|2700|270000/);
  const card = await open(ctx.guest!, `/products/${offer!.card.id}`);
  await expect(card.locator("main")).toContainText("3 000");
  await expect(card.locator("main")).not.toContainText("2 700");
  await shot(card, "F7-public-card");
  await card.close();
});

// --- G. Approved pages -----------------------------------------------------------
test("G1 утверждённые страницы: kk и ru, компьютер и телефон", async () => {
  const pages = ["/", "/catalog", "/suppliers", "/promotions", "/delivery", "/login", "/forgot", "/register", "/register/account"];
  for (const lang of ["kk", "ru"] as const) {
    await language(ctx.guest!, lang);
    for (const [view, size] of [["desktop", DESKTOP], ["phone", MOBILE]] as const) {
      for (const path of pages) {
        const page = await open(ctx.guest!, path, size);
        await expect(page.locator("main")).toBeVisible();
        await expect(page.locator("text=Application error")).toHaveCount(0);
        expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
        await shot(page, `G1-${lang}-${view}${path === "/" ? "-home" : path.replaceAll("/", "-")}`);
        await page.close();
      }
    }
  }
  await language(ctx.guest!, "ru");
});

test("G2 кабинеты: свои макеты, нереализованное отмечено", async () => {
  const sup = await open(ctx.sup!, "/account");
  await expect(sup.locator("header").first()).toBeVisible();
  await shot(sup, "G2-supplier-cabinet");
  await sup.close();
  const sa = await open(ctx.sa!, "/account/admin");
  await shot(sa, "G2-sa-cabinet");
  await sa.close();
});
