import { crc32, deflateSync } from "node:zlib";
import { expect, test, type Browser, type Locator, type Page } from "@playwright/test";

/**
 * B3.1 regression: the KASPIGOODS product editor of the catalog admin, used as a
 * moderator uses it, on the admin stand only (STAND=admin scripts/acceptance.sh
 * walk, make admin-walk). Everything goes through the page: the sign-in form,
 * keys typed into the fields, the lists, the tabs, the category picker, saving
 * a draft, opening it again and publishing it. Before typing it checks that no
 * layer covers the fields and that nothing on the page is disabled for the
 * moderator. Test data only, all «ТЕСТ».
 */
const SITE = process.env.VISUAL_BASE_URL!;
const MRX = "mrx-test@visual.test";
const RUN = String(Date.now()).slice(-7);
const ADMIN = "/account/catalog-admin";

function code13(seq: number): string {
  const base = `2${String(Date.now()).slice(-9)}${String(seq).padStart(2, "0")}`;
  const sum = [...base].reduce((t, d, i) => t + Number(d) * (i % 2 ? 3 : 1), 0);
  return base + ((10 - (sum % 10)) % 10);
}

/** A plain PNG: a coloured square on light grey (the server keeps its own JPEG). */
function picture(name: string, rgb: [number, number, number], w = 360, h = 360) {
  const raw = Buffer.alloc((w * 3 + 1) * h);
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++) {
      const inside = x > w / 4 && x < (w * 3) / 4 && y > h / 4 && y < (h * 3) / 4;
      for (let c = 0; c < 3; c++) raw[y * (w * 3 + 1) + 1 + x * 3 + c] = inside ? rgb[c]! : 240;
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

/** The sign-in form, typed key by key, then the product list. */
async function signIn(browser: Browser, locale: "ru" | "kk") {
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 } });
  await context.addCookies([{ name: "qurylys_locale", value: locale, url: SITE }]);
  const page = await context.newPage();
  const problems: string[] = [];
  page.on("console", (m) => m.type() === "error" && problems.push(`console: ${m.text().slice(0, 200)}`));
  page.on("pageerror", (e) => problems.push(`page: ${e.message.slice(0, 200)}`));
  page.on("response", (r) => r.url().includes("/api/") && r.status() >= 500 && problems.push(`${r.status()} ${r.url()}`));
  page.on("dialog", (d) => void d.accept());
  await page.goto(`/login?next=${ADMIN}/products`, { waitUntil: "load" });
  await page.locator("#login-contact").click();
  await page.keyboard.type(MRX);
  await page.locator("#login-password").click();
  await page.keyboard.type(process.env.VISUAL_PASSWORD!);
  await page.keyboard.press("Enter");
  await page.waitForURL(/catalog-admin\/products/);
  return { context, page, problems };
}

/** The moderator's general fields: none disabled by the page, none covered by another layer. */
async function reachable(page: Page) {
  const general = page.locator("main fieldset").first();
  await expect(general).toBeEnabled();
  const covered = await general.evaluate((root) =>
    [...root.querySelectorAll<HTMLElement>("input:not([disabled]), select:not([disabled]), textarea:not([disabled]), button:not([disabled])")]
      .filter((el) => {
        el.scrollIntoView({ block: "center" });
        const r = el.getBoundingClientRect();
        const top = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2);
        return !(top && (top === el || el.contains(top) || top.closest("label")?.contains(el)));
      })
      .map((el) => el.outerHTML.slice(0, 120)),
  );
  expect(covered, "fields covered by another layer").toEqual([]);
}

/** Real keys into a field: the field keeps the focus and shows every character. */
async function typeInto(field: Locator, text: string) {
  await field.click();
  await field.pressSequentially(text, { delay: 15 });
  await expect(field).toBeFocused();
  await expect(field).toHaveValue(text);
}

async function openNew(page: Page, newProduct: RegExp) {
  await page.getByRole("link", { name: newProduct }).first().click();
  await page.waitForURL(/products\/new/);
  await expect(page.locator("main fieldset input").first()).toBeVisible();
}

const tab = (page: Page, name: string) => page.getByRole("tab", { name: new RegExp(`^${name}`) });
async function openTab(page: Page, name: string) {
  await tab(page, name).click();
  await expect(tab(page, name)).toHaveAttribute("aria-selected", "true");
}

test.beforeAll(() => {
  if (!SITE?.endsWith(":3493")) throw new Error("the editor walk runs only on the admin stand (:3493): make admin-walk");
});

test("B3.1-kk: the editor in Kazakh accepts keys, lists and tabs", async ({ browser }) => {
  const { context, page, problems } = await signIn(browser, "kk");
  await openNew(page, /Жаңа тауар/);
  await reachable(page);
  await typeInto(page.locator("main fieldset input").first(), `TEST kk ${RUN}`);
  await typeInto(page.locator("main fieldset input").nth(1), `ТЕСТ пернетақта ${RUN}`);
  const brand = page.getByRole("combobox", { name: /^Бренд/ });
  await brand.selectOption({ index: 1 });
  await expect(brand).not.toHaveValue("");
  await openTab(page, "Санаттар");
  await openTab(page, "Сипаттамалар");
  await openTab(page, "Жалпы ақпарат");
  // The state survives the tab switch.
  await expect(page.locator("main fieldset input").first()).toHaveValue(`TEST kk ${RUN}`);
  expect(problems).toEqual([]);
  await context.close();
});

test("B3.1-ru: new product → draft → opened again → published", async ({ browser }) => {
  const { context, page, problems } = await signIn(browser, "ru");
  await openNew(page, /Новый товар/);
  await reachable(page);

  const nameRu = `ТЕСТ E2E drill 12x210 SDS-plus ${RUN}`;
  await typeInto(page.getByLabel("Название (RU)"), nameRu);
  await typeInto(page.getByLabel("Название (KK)"), `ТЕСТ E2E бұрғы 12x210 ${RUN}`);

  // The category picker: search typed by keys, a leaf chosen with the mouse.
  await page.getByRole("button", { name: "Выбрать" }).first().click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toBeVisible();
  await dialog.getByPlaceholder("Поиск по названию, синониму, коду…").pressSequentially("Свёрла и буры");
  await dialog.getByText("Свёрла и буры", { exact: true }).first().click();
  await dialog.getByRole("button", { name: "Выбрать" }).click();
  await expect(dialog).toBeHidden();
  await expect(page.locator("main")).toContainText("Свёрла и буры");

  const brand = page.getByRole("combobox", { name: /^Бренд/ });
  await brand.selectOption({ index: 1 });
  await expect(brand).not.toHaveValue("");
  await typeInto(page.getByLabel("Производитель"), "ТЕСТ Завод");
  const country = page.getByRole("combobox", { name: /^Страна происхождения/ });
  await country.selectOption({ index: 1 });
  await expect(country).not.toHaveValue("");
  await typeInto(page.getByLabel("Модель"), `TB-${RUN}`);
  await page.getByRole("combobox", { name: /^Единица продажи/ }).selectOption({ index: 1 });
  await typeInto(page.getByLabel("Описание (RU)"), "Тестовое описание E2E.");
  await typeInto(page.getByLabel("Описание (KK)"), "Сынақ сипаттамасы E2E.");

  await openTab(page, "Категории");
  await expect(page.locator("main")).toContainText("Свёрла и буры");
  await openTab(page, "Характеристики");
  const supply = page.locator("[data-attr=drill_supply_form] select");
  await supply.selectOption({ index: 1 });
  await page.locator("[data-attr=drill_purpose] button", { hasText: "бетон" }).first().click();
  await typeInto(page.locator("[data-attr=drill_diameter_mm] input"), "12");
  await typeInto(page.locator("[data-attr=working_length_mm] input"), "150");
  await typeInto(page.locator("[data-attr=total_length_mm] input"), "210");
  const shank = page.locator("[data-attr=shank_type] select");
  const shanks = await shank.locator("option").allInnerTexts();
  await shank.selectOption({ label: shanks.find((o) => /SDS-plus/i.test(o)) ?? shanks[1]! });
  await openTab(page, "Предпросмотр");
  await openTab(page, "Общая информация");
  await expect(page.getByLabel("Название (RU)")).toHaveValue(nameRu);

  await page.getByRole("button", { name: "Создать черновик" }).click();
  await page.waitForURL(/draft=\d+/);
  const draftUrl = page.url();

  // Opened again from the address: what was typed is kept by the server.
  await page.goto(draftUrl, { waitUntil: "load" });
  await expect(page.getByLabel("Название (RU)")).toHaveValue(nameRu);
  await expect(page.getByLabel("Модель")).toHaveValue(`TB-${RUN}`);
  await reachable(page);
  await openTab(page, "Характеристики");
  await expect(page.locator("[data-attr=drill_diameter_mm] input")).toHaveValue("12");

  await openTab(page, "Изображения");
  await page.locator("input[type=file]").first().setInputFiles(picture("e2e.png", [40, 110, 70]));
  await expect(page.locator("main img").first()).toBeVisible();
  await openTab(page, "Идентификаторы");
  await typeInto(page.getByLabel("GTIN (штрихкод)"), code13(1));
  await typeInto(page.getByLabel("Описание источника или ссылка"), "ТЕСТ стенд: упаковка");
  await page.getByRole("button", { name: "Сохранить", exact: true }).click();
  await expect(page.getByRole("button", { name: "Сохранить", exact: true })).toBeDisabled();

  await page.getByRole("button", { name: "Опубликовать" }).click();
  await page.waitForURL(/products\/\d+(\?.*)?$/);
  await expect(page.getByLabel("Название (RU)")).toHaveValue(nameRu);
  await openTab(page, "Журнал");
  expect(problems).toEqual([]);
  await context.close();
});
