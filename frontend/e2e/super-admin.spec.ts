import { readFileSync, existsSync } from "node:fs";
import { expect, test, type Browser, type BrowserContext, type Page } from "@playwright/test";

/**
 * SA cabinet (docs/testing/visual.md, «Кабинет SA»). Signs in as the stand's
 * only SA with the SA code and the one-time code. The stand API delivers codes
 * to a local file (CONTACT_DELIVERY=local); the test reads the code from it
 * (VISUAL_OUTBOX) and never prints it. Passwords come from VISUAL_PASSWORD.
 * sa-target is the account the SA acts on, so the supplier-cabinet users stay
 * untouched while both files run in parallel.
 */
const SA = "sa-test@visual.test";
const TARGET = "sa-target@visual.test";
const EMPLOYEE = "cabinet-employee@visual.test";
const API = process.env.VISUAL_API_URL ?? "http://localhost:8193/api/v1";

type State = Awaited<ReturnType<BrowserContext["storageState"]>>;
let saSession: State | undefined;

function password(): string {
  const p = process.env.VISUAL_PASSWORD;
  if (!p) throw new Error("VISUAL_PASSWORD is not set: the SA tests sign in as the stand users (docs/testing/visual.md)");
  return p;
}

/** Codes sent to the contact so far, oldest first (local stand outbox only). */
function codes(contact: string): string[] {
  const file = process.env.VISUAL_OUTBOX;
  if (!file) throw new Error("VISUAL_OUTBOX is not set: path to the stand API outbox.jsonl (docs/testing/visual.md)");
  if (!existsSync(file)) return [];
  return readFileSync(file, "utf8")
    .split("\n")
    .filter(Boolean)
    .map((l) => JSON.parse(l) as { to?: string; code?: string })
    .filter((m) => m.to === contact && m.code)
    .map((m) => m.code!);
}

/** One SA sign-in per run: the API limits code sends (5 per 15 minutes, 15 a day). */
async function signInSA(browser: Browser) {
  const context = await browser.newContext();
  const page = await context.newPage();
  const before = codes(SA).length;
  await page.goto("/login", { waitUntil: "networkidle" });
  await page.locator("#login-contact").fill(SA);
  await page.locator("#login-password").fill(password());
  await page.locator("#login-role").fill("SA");
  await page.locator("main form button[type=submit]").click();
  const code = page.locator("input[autocomplete=one-time-code]");
  await code.waitFor();
  await expect.poll(() => codes(SA).length).toBeGreaterThan(before);
  await code.fill(codes(SA).at(-1)!);
  await page.locator("main form button[type=submit]").click();
  await page.waitForURL(/\/account\/admin$/);
  saSession = await context.storageState();
  await context.close();
}

async function open(browser: Browser, locale: "kk" | "ru", viewport: { width: number; height: number }, path = "/account/admin", collapsed = false) {
  const context = await browser.newContext({ storageState: saSession, viewport });
  const url = test.info().project.use.baseURL!;
  await context.addCookies([
    { name: "qurylys_locale", value: locale, url },
    ...(collapsed ? [{ name: "qurylys_sidebar", value: "collapsed", url }] : []),
  ]);
  const page = await context.newPage();
  page.on("dialog", (d) => void d.accept());
  await page.goto(path, { waitUntil: "networkidle" });
  await page.evaluate(() => document.fonts.ready);
  return page;
}

/**
 * Values that change with the day or with other test runs (dates, last
 * activity, session counts, «new in 7 days») are replaced by fixed text before
 * a snapshot, so the layout is compared, not the clock.
 */
async function freeze(page: Page) {
  await page.evaluate(() => {
    // ru: «19 дек. 2026 г., 13:48»; kk: «2026 ж. 19 жел., 13:48» or «2026 M12 19 13:48».
    const date = /\d{1,2} [^\s\d,·]+\.? \d{4}( г\.)?(,? \d{2}:\d{2})?/g;
    const dateKk = /\d{4} ж\. \d{1,2} [^\s\d,·]+\.?(,? \d{2}:\d{2})?/g;
    // Chromium without kk month names: «2026 M12 19 22:13».
    const dateKkNumeric = /\d{4} M\d{1,2} \d{1,2}(,? \d{2}:\d{2})?/g;
    const walker = document.createTreeWalker(document.querySelector("main") ?? document.body, NodeFilter.SHOW_TEXT);
    for (let n = walker.nextNode(); n; n = walker.nextNode()) {
      const t = n.textContent ?? "";
      let v = t.replace(date, "1 янв. 2026 г., 00:00").replace(dateKk, "2026 ж. 1 қаң., 00:00").replace(dateKkNumeric, "2026 ж. 1 қаң., 00:00");
      if (v.trim() === "не входил") v = "1 янв. 2026 г., 00:00";
      if (v.trim() === "кірмеген") v = "2026 ж. 1 қаң., 00:00";
      // A count above zero depends on earlier runs; zero is a real result and stays.
      v = v.replace(/^(Активных сессий|Белсенді сессиялар|Завершено сессий|Аяқталған сессиялар): [1-9]\d*$/, "$1: 1");
      if (v !== t) n.textContent = v;
    }
    for (const li of document.querySelectorAll("main li")) {
      const label = li.querySelector("span");
      if (label && /^(Новые за 7 дней|7 күндегі жаңалары)$/.test(label.textContent ?? "")) {
        const value = label.nextElementSibling;
        if (value) value.textContent = "0";
      }
    }
  });
}

/**
 * The pointer stays where the last click was and would light up whatever lies
 * under it (a «Выдать» button on the user card, for example). Every snapshot
 * moves it to the top-left corner, an empty part of the frame, first.
 */
async function calm(page: Page) {
  await page.mouse.move(0, 0);
}

const W1920 = { width: 1920, height: 1080 };
const DESKTOP = { width: 1440, height: 900 };
const MOBILE = { width: 390, height: 844 };

const menu = (page: Page) => page.getByRole("complementary", { name: /Меню суперадминистратора|Суперәкімші мәзірі/ });

test.describe("SA cabinet", () => {
  test.describe.configure({ mode: "serial" });
  test.beforeAll(async ({ browser }) => {
    await signInSA(browser);
  });

  test("dashboard 1920 ru: own frame, real counts, last SA warning", async ({ browser }) => {
    const page = await open(browser, "ru", W1920);
    await expect(menu(page).locator("a[href='/account/admin']")).toHaveAttribute("aria-current", "page");
    // The SA cabinet has its own frame: no marketplace footer.
    await expect(page.locator("footer")).toHaveCount(0);
    // The stand has exactly one SA (docs/testing/visual.md), so the warning shows.
    await expect(page.getByRole("note")).toContainText("один действующий суперадминистратор");
    await freeze(page);
    await calm(page);
    await expect(page).toHaveScreenshot("sa-dashboard-1920-ru.png", { fullPage: true });
  });

  test("dashboard 1440 ru and kk, 390 kk and ru", async ({ browser }) => {
    for (const [locale, viewport, name] of [
      ["ru", DESKTOP, "sa-dashboard-desktop-ru.png"],
      ["kk", DESKTOP, "sa-dashboard-desktop-kk.png"],
      ["kk", MOBILE, "sa-dashboard-mobile-kk.png"],
      ["ru", MOBILE, "sa-dashboard-mobile-ru.png"],
    ] as const) {
      const page = await open(browser, locale, viewport);
      await freeze(page);
      await calm(page);
      await expect(page).toHaveScreenshot(name, { fullPage: true });
      await page.context().close();
    }
  });

  test("collapsed menu and phone drawer", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin", true);
    await freeze(page);
    await calm(page);
    await expect(page).toHaveScreenshot("sa-collapsed-desktop-ru.png");
    const phone = await open(browser, "ru", MOBILE);
    await phone.getByRole("button", { name: "Открыть меню" }).click();
    await expect(menu(phone)).toBeVisible();
    await calm(phone);
    await expect(phone).toHaveScreenshot("sa-drawer-mobile-ru.png");
  });

  // Stage 2 (migration 00022): the SA's forms. Nothing is sent here, so the
  // stand's lists stay as the other snapshots expect; the flow itself (link,
  // activation, invitation) is covered by the API integration tests.
  test("new user: scenarios and the shared registration fields", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/users/new");
    await expect(menu(page).locator("a[href='/account/admin/users']")).toHaveAttribute("aria-current", "page");
    await expect(page.locator("#reg-person-email")).toBeVisible();
    await expect(page.locator("#reg-bin")).toHaveCount(0);
    await calm(page);
    await expect(page).toHaveScreenshot("sa-user-new-desktop-ru.png", { fullPage: true });
    // Into a company: the picker and the role.
    await page.getByText("В существующую компанию").click();
    await expect(page.locator("#reg-company-search")).toBeVisible();
    await expect(page.locator("input[name=member-role]")).toHaveCount(2);
    // With a new company: the fields of the public registration form, checked before sending.
    const kk = await open(browser, "kk", MOBILE, "/account/admin/users/new");
    await kk.getByText("Жаңа компаниямен бірге").click();
    await expect(kk.locator("#reg-bin")).toBeVisible();
    await kk.getByRole("button", { name: "Компания жасау" }).click();
    await expect(kk.locator("#reg-person-email-error")).toBeVisible();
    await expect(kk.locator("#reg-bin-error")).toBeVisible();
    await calm(kk);
    await expect(kk).toHaveScreenshot("sa-user-new-company-mobile-kk.png", { fullPage: true });
  });

  test("new company, invited people, company edit", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/companies/new");
    await expect(page.locator("#reg-bin")).toBeVisible();
    await expect(page.locator("#reg-person-email")).toBeVisible();
    await calm(page);
    await expect(page).toHaveScreenshot("sa-company-new-desktop-ru.png", { fullPage: true });

    await page.goto("/account/admin/users/invites", { waitUntil: "networkidle" });
    await expect(page.getByRole("heading", { name: "Приглашённые" })).toBeVisible();
    await calm(page);
    await expect(page).toHaveScreenshot("sa-invites-desktop-ru.png", { fullPage: true });

    // The company under review: the form opens with its details; key details stay frozen by the API.
    await page.goto("/account/admin/companies?verification=in_review", { waitUntil: "networkidle" });
    await page.locator("main li").getByRole("link").click();
    await page.getByRole("heading", { name: CHECKED }).waitFor();
    await page.getByRole("link", { name: "Изменить данные" }).click();
    await page.waitForURL(/\/account\/admin\/companies\/\d+\/edit$/);
    await page.waitForLoadState("networkidle");
    await expect(page.locator("#reg-bin")).toHaveValue("000000000000");
    await calm(page);
    await expect(page).toHaveScreenshot("sa-company-edit-desktop-ru.png", { fullPage: true });
  });

  test("link page: no session needed, a bad link is refused without details", async ({ browser }) => {
    for (const [locale, viewport, name] of [["ru", DESKTOP, "activate-invalid-desktop-ru.png"], ["kk", MOBILE, "activate-invalid-mobile-kk.png"]] as const) {
      const context = await browser.newContext({ viewport });
      await context.addCookies([{ name: "qurylys_locale", value: locale, url: test.info().project.use.baseURL! }]);
      const page = await context.newPage();
      await page.goto(`/activate#${"A".repeat(43)}`, { waitUntil: "networkidle" });
      await expect(page.locator("main [role=alert]")).toBeVisible();
      // The token leaves the address bar at once.
      expect(new URL(page.url()).hash).toBe("");
      await calm(page);
      await expect(page).toHaveScreenshot(name, { fullPage: true });
      await context.close();
    }
  });

  test("users, header search and URL filters", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/users");
    await expect(page.getByText(EMPLOYEE)).toBeVisible();
    await freeze(page);
    await calm(page);
    await expect(page).toHaveScreenshot("sa-users-desktop-ru.png", { fullPage: true });
    await page.getByRole("searchbox").fill("sa-target");
    await page.getByRole("searchbox").press("Enter");
    await page.waitForURL(/\/account\/admin\/users\?q=sa-target/);
    await expect(page.getByText(TARGET)).toBeVisible();
    await expect(page.getByText(EMPLOYEE)).toHaveCount(0);
    const kk = await open(browser, "kk", MOBILE, "/account/admin/users?access=sa");
    await expect(kk.getByText(SA)).toBeVisible();
    await expect(kk.getByText(EMPLOYEE)).toHaveCount(0);
    await freeze(kk);
    await calm(kk);
    await expect(kk).toHaveScreenshot("sa-users-sa-mobile-kk.png", { fullPage: true });
  });

  test("user card", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/users");
    await page.locator("li", { hasText: EMPLOYEE }).getByRole("link").click();
    await page.getByRole("heading", { name: "ТЕСТ Сотрудник" }).waitFor();
    await page.waitForLoadState("networkidle");
    await freeze(page);
    await calm(page);
    await expect(page).toHaveScreenshot("sa-user-card-desktop-ru.png", { fullPage: true });
  });

  test("roles", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/roles");
    await calm(page);
    await expect(page).toHaveScreenshot("sa-roles-desktop-ru.png", { fullPage: true });
  });

  test("permissions: holders, grant and revoke on the user card", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/permissions");
    const brands = page.locator("section", { has: page.getByRole("heading", { name: "Управление брендами" }) });
    await expect(brands).toContainText("Никому не выдано.");
    await calm(page);
    await expect(page).toHaveScreenshot("sa-permissions-desktop-ru.png", { fullPage: true });
    const kk = await open(browser, "kk", DESKTOP, "/account/admin/permissions");
    await calm(kk);
    await expect(kk).toHaveScreenshot("sa-permissions-desktop-kk.png", { fullPage: true });

    // Grant on the user card, see the holder, revoke.
    await page.goto("/account/admin/users?q=sa-target", { waitUntil: "networkidle" });
    await page.locator("li", { hasText: TARGET }).getByRole("link").click();
    const row = page.locator("li", { hasText: "Управление брендами" }).first();
    await row.getByRole("button", { name: "Выдать" }).click();
    await expect(row.getByRole("button", { name: "Снять" })).toBeVisible();
    const card = page.url();
    await page.goto("/account/admin/permissions", { waitUntil: "networkidle" });
    await expect(brands).toContainText(TARGET);
    await calm(page);
    await expect(page).toHaveScreenshot("sa-permissions-granted-desktop-ru.png", { fullPage: true });
    await page.goto(card, { waitUntil: "networkidle" });
    await row.getByRole("button", { name: "Снять" }).click();
    await expect(row.getByRole("button", { name: "Выдать" })).toBeVisible();
  });

  test("forced sign-out ends every session of the user", async ({ browser }) => {
    // The target signs in through the API in its own browser context.
    const target = await browser.newContext();
    const signIn = await target.request.post(`${API}/auth/login`, {
      headers: { "X-Qurylys-Csrf": "1" },
      data: { contact: TARGET, password: password() },
    });
    expect(signIn.status()).toBe(204);
    expect((await target.request.get(`${API}/me`)).status()).toBe(200);
    // Not an SA: the SA API stays closed to it.
    expect((await target.request.get(`${API}/admin/dashboard`)).status()).toBe(403);

    const page = await open(browser, "ru", DESKTOP, "/account/admin/users?q=sa-target");
    await page.locator("li", { hasText: TARGET }).getByRole("link").click();
    const access = page.locator("section", { has: page.getByRole("heading", { name: "Доступ к аккаунту" }) });
    await expect(access.getByRole("button", { name: "Завершить все сессии" })).toBeVisible();
    await freeze(page);
    await calm(page);
    await expect(access).toHaveScreenshot("sa-user-sessions-ru.png");
    await access.getByRole("button", { name: "Завершить все сессии" }).click();
    await expect(access.getByRole("status")).toContainText("Завершено сессий");
    expect((await target.request.get(`${API}/me`)).status()).toBe(401);
    await expect(access.getByRole("button", { name: "Завершить все сессии" })).toHaveCount(0);
    await freeze(page);
    await calm(page);
    await expect(access).toHaveScreenshot("sa-user-signed-out-ru.png");
    await target.close();
  });

  // Stage 3 (docs/plans/sa-stage-3.md): companies, verification, journal, settings, moderation.
  const CHECKED = "ТОО «ТЕСТ Проверка»";

  test("menu: stage 3 sections are open", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP);
    for (const href of ["/account/admin/verification", "/account/admin/audit", "/account/admin/settings", "/account/admin/catalog-moderation"]) {
      await expect(menu(page).locator(`a[href='${href}']`)).toBeVisible();
    }
    // Catalogue moderation needs its own permission: without it the entry is marked.
    await expect(menu(page).locator("a[href='/account/admin/catalog-moderation']")).toContainText("нет права");
  });

  test("companies: URL filters and the company card", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/companies");
    await expect(page.getByText(CHECKED)).toBeVisible();
    await calm(page);
    await expect(page).toHaveScreenshot("sa-companies-desktop-ru.png", { fullPage: true });
    await page.goto("/account/admin/companies?verification=in_review", { waitUntil: "networkidle" });
    await expect(page.locator("main li")).toHaveCount(1);
    await expect(page.locator("main li")).toContainText(CHECKED);
    await page.locator("main li").getByRole("link").click();
    await page.getByRole("heading", { name: CHECKED }).waitFor();
    await page.waitForLoadState("networkidle");
    await expect(page.getByText("000000000000").first()).toBeVisible();
    await expect(page.getByText("applicant@visual.test")).toBeVisible();
    await freeze(page);
    await calm(page);
    await expect(page).toHaveScreenshot("sa-company-card-desktop-ru.png", { fullPage: true });
    const kk = await open(browser, "kk", MOBILE, page.url().replace(/^https?:\/\/[^/]+/, ""));
    await kk.getByRole("heading", { name: CHECKED }).waitFor();
    await freeze(kk);
    await calm(kk);
    await expect(kk).toHaveScreenshot("sa-company-card-mobile-kk.png", { fullPage: true });
  });

  test("verification: read-only, every document opening is journaled", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/verification?status=in_review");
    await expect(page.locator("main li")).toHaveCount(1);
    await freeze(page);
    await calm(page);
    await expect(page).toHaveScreenshot("sa-verification-desktop-ru.png", { fullPage: true });
    await page.locator("main li").getByRole("link").click();
    await page.getByRole("heading", { name: CHECKED }).waitFor();
    await page.waitForLoadState("networkidle");
    // No decisions for SA: they stay with MRX.
    for (const name of ["Одобрить", "Запросить исправления", "Отклонить"]) {
      await expect(page.getByRole("button", { name })).toHaveCount(0);
    }
    await expect(page.getByRole("note")).toContainText("Решение по заявке принимает MRX");
    await freeze(page);
    await calm(page);
    await expect(page).toHaveScreenshot("sa-verification-card-desktop-ru.png", { fullPage: true });
    const kk = await open(browser, "kk", MOBILE, page.url().replace(/^https?:\/\/[^/]+/, ""));
    await kk.getByRole("heading", { name: CHECKED }).waitFor();
    await freeze(kk);
    await calm(kk);
    await expect(kk).toHaveScreenshot("sa-verification-card-mobile-kk.png", { fullPage: true });

    // Opening the document: the file comes back and the journal gets one more entry.
    const href = await page.getByRole("link", { name: "Скачать" }).getAttribute("href");
    const count = async () => {
      const r = await page.context().request.get(`${API}/admin/audit?action=verification.document_viewed`);
      expect(r.status()).toBe(200);
      return ((await r.json()) as { data: { total: number } }).data.total;
    };
    const before = await count();
    const file = await page.context().request.get(href!);
    expect(file.status()).toBe(200);
    expect(file.headers()["content-type"]).toContain("application/pdf");
    expect(file.headers()["cache-control"]).toBe("no-store");
    expect(await count()).toBe(before + 1);
    // The SA cannot decide through the API either.
    const id = /\/admin\/verification\/(\d+)\//.exec(href!)![1];
    const decide = await page.context().request.post(`${API}/mrx/requests/${id}/decision`, {
      headers: { "X-Qurylys-Csrf": "1" },
      data: { decision: "approve", comment: "", submission_no: 1 },
    });
    expect(decide.status()).toBe(403);
  });

  test("journal: filters from the URL, offers only by their filter", async ({ browser }) => {
    // A fixed event of the stand keeps the snapshot stable from run to run.
    const path = "/account/admin/audit?action=verification.request_submitted";
    const page = await open(browser, "ru", DESKTOP, path);
    await expect(page.locator("main ol > li")).toHaveCount(1);
    await expect(page.locator("main ol > li")).toContainText("Заявка отправлена на проверку");
    await expect(page.locator("main ol > li")).toContainText("ТЕСТ Заявитель");
    await calm(page);
    await expect(page).toHaveScreenshot("sa-audit-desktop-ru.png", { fullPage: true });
    const kk = await open(browser, "kk", MOBILE, path);
    await expect(kk.locator("main ol > li")).toContainText("Өтінім тексеруге жіберілді");
    await calm(kk);
    await expect(kk).toHaveScreenshot("sa-audit-mobile-kk.png", { fullPage: true });

    // Dates: dd.mm.yyyy in both languages, in the list and in the filter.
    await expect(page.locator("main ol > li time")).toHaveText("25.01.2026, 10:00");
    await expect(kk.locator("main ol > li time")).toHaveText("25.01.2026, 10:00");
    await page.getByLabel("С даты").fill("25.01.2026");
    await page.getByLabel("По дату").fill("25.01.2026");
    await page.getByRole("button", { name: "Показать" }).click();
    await expect(page.locator("main ol > li")).toHaveCount(1);
    await page.getByLabel("С даты").fill("26.01.2026");
    await page.getByLabel("По дату").fill("26.01.2026");
    await page.getByRole("button", { name: "Показать" }).click();
    await expect(page.getByText("Событий нет.")).toBeVisible();
    // «From» after «to»: the API refuses, the page says why.
    await page.getByLabel("По дату").fill("25.01.2026");
    await page.getByRole("button", { name: "Показать" }).click();
    await expect(page.locator("main").getByRole("alert")).toContainText("не позже");
    await expect(page.getByLabel("С даты")).toHaveValue("26.01.2026");
    // Not a calendar day: the form says so and sends nothing.
    await page.getByLabel("С даты").fill("31.02.2026");
    await page.getByRole("button", { name: "Показать" }).click();
    expect(await page.getByLabel("С даты").evaluate((i: HTMLInputElement) => i.validationMessage)).toContain("дд.мм.гггг");

    // Reading the journal is journaled too.
    await page.goto("/account/admin/audit?action=audit.viewed", { waitUntil: "networkidle" });
    await expect(page.locator("main ol > li").first()).toContainText("Просмотр журнала");
    // Without the offers filter no offer event is listed.
    await page.goto("/account/admin/audit", { waitUntil: "networkidle" });
    await expect(page.locator("main ol > li").first()).toBeVisible();
    await expect(page.locator("main ol > li", { hasText: /^Предложени/ })).toHaveCount(0);
    for (const badge of await page.locator("main ol > li span.rounded-full").allTextContents()) {
      expect(badge).not.toBe("Предложения");
    }
  });

  test("settings: read-only, no secrets", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/settings");
    await expect(page.getByText("Эта сессия")).toBeVisible();
    const body = (await page.locator("main").innerText()).toLowerCase();
    for (const secret of ["password", "postgres://", "tmp-only", "token"]) expect(body).not.toContain(secret);
    // Sessions pile up between runs: only the cards with fixed values are compared.
    await calm(page);
    await expect(page.locator("main section").nth(0)).toHaveScreenshot("sa-settings-versions-ru.png");
    await calm(page);
    await expect(page.locator("main section").nth(1)).toHaveScreenshot("sa-settings-mail-ru.png");
    const kk = await open(browser, "kk", DESKTOP, "/account/admin/settings");
    await expect(kk.getByText("Осы сессия")).toBeVisible();
  });

  test("catalogue moderation opens inside the SA frame, the old route stays", async ({ browser }) => {
    const page = await open(browser, "ru", DESKTOP, "/account/admin/catalog-moderation");
    await expect(menu(page).locator("a[href='/account/admin/catalog-moderation']")).toHaveAttribute("aria-current", "page");
    // Without catalog.moderate the section explains where it is granted.
    await expect(page.getByRole("heading", { name: "Модерация каталога", level: 1 })).toBeVisible();
    await expect(page.getByText("Для раздела нужно право")).toBeVisible();
    await calm(page);
    await expect(page).toHaveScreenshot("sa-moderation-gate-desktop-ru.png", { fullPage: true });
    const old = await page.goto("/account/catalog-moderation");
    expect(old?.status()).toBe(200);
  });
});
