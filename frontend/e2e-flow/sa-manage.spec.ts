import { readFileSync, existsSync, mkdirSync } from "node:fs";
import { expect, test, type Browser, type BrowserContext, type Page } from "@playwright/test";
import { binChecksum } from "../src/lib/registration";

/**
 * The SA user and company management, end to end (docs/testing/visual.md,
 * «Функциональный сценарий SA»). Unlike e2e/, it changes the stand: it makes
 * users and companies with unique emails and BINs. Run it only after the
 * visual suite, on a stand that is rebuilt before the next visual run
 * (npm run test:flow). Links are read from the stand outbox (VISUAL_OUTBOX)
 * and never printed. FLOW_SHOTS: a folder for the report screenshots.
 */
const SA = "sa-test@visual.test";
const API = process.env.VISUAL_API_URL ?? "http://localhost:8193/api/v1";
const CSRF = { "X-Qurylys-Csrf": "1" };
const RUN = Date.now().toString(36);
const NEW_PASSWORD = `flow-${RUN}-Pass1`;
const SECOND_PASSWORD = `flow-${RUN}-Pass2`;
const DESKTOP = { width: 1440, height: 900 };
const MOBILE = { width: 390, height: 844 };

test.describe.configure({ mode: "serial" });

type Message = { to?: string; kind?: string; code?: string; link?: string };

function outbox(): Message[] {
  const file = process.env.VISUAL_OUTBOX;
  if (!file) throw new Error("VISUAL_OUTBOX is not set (docs/testing/visual.md)");
  if (!existsSync(file)) return [];
  return readFileSync(file, "utf8").split("\n").filter(Boolean).map((l) => JSON.parse(l) as Message);
}

/** The last link of this kind sent to the address. */
function link(to: string, kind: string): string {
  const found = outbox().filter((m) => m.to === to && m.kind === kind && m.link).at(-1);
  if (!found) throw new Error(`no ${kind} link for the flow address`);
  return found.link!;
}

function password(): string {
  const p = process.env.VISUAL_PASSWORD;
  if (!p) throw new Error("VISUAL_PASSWORD is not set (docs/testing/visual.md)");
  return p;
}

const email = (name: string) => `flow-${RUN}-${name}@visual.test`;

/** A unique BIN of a legal entity with a valid control digit. */
function bin(): string {
  for (;;) {
    const head = `940740${String(Math.floor(Math.random() * 1e5)).padStart(5, "0")}`;
    for (let d = 0; d <= 9; d++) if (binChecksum(head + d)) return head + d;
  }
}

async function shot(page: Page, name: string) {
  const dir = process.env.FLOW_SHOTS;
  if (!dir) return;
  mkdirSync(dir, { recursive: true });
  await page.mouse.move(0, 0);
  await page.screenshot({ path: `${dir}/${name}.png`, fullPage: true });
}

let sa: BrowserContext;
let me = 0;

async function signInSA(browser: Browser) {
  const context = await browser.newContext({ viewport: DESKTOP });
  await context.addCookies([{ name: "qurylys_locale", value: "ru", url: test.info().project.use.baseURL! }]);
  const page = await context.newPage();
  const before = outbox().filter((m) => m.to === SA && m.code).length;
  await page.goto("/login", { waitUntil: "networkidle" });
  await page.locator("#login-contact").fill(SA);
  await page.locator("#login-password").fill(password());
  await page.locator("#login-role").fill("SA");
  await page.locator("main form button[type=submit]").click();
  const code = page.locator("input[autocomplete=one-time-code]");
  await code.waitFor();
  await expect.poll(() => outbox().filter((m) => m.to === SA && m.code).length).toBeGreaterThan(before);
  await code.fill(outbox().filter((m) => m.to === SA && m.code).at(-1)!.code!);
  await page.locator("main form button[type=submit]").click();
  await page.waitForURL(/\/account\/admin$/);
  await page.close();
  return context;
}

async function saPage(path: string, viewport = DESKTOP) {
  const page = await sa.newPage();
  await page.setViewportSize(viewport);
  page.on("dialog", (d) => void d.accept());
  await page.goto(path, { waitUntil: "networkidle" });
  return page;
}

/** A fresh browser without a session, in the given language. */
async function guest(browser: Browser, locale: "ru" | "kk" = "ru", viewport = DESKTOP) {
  const context = await browser.newContext({ viewport });
  await context.addCookies([{ name: "qurylys_locale", value: locale, url: test.info().project.use.baseURL! }]);
  const page = await context.newPage();
  return { context, page };
}

/** Opens an activation link and sets the password and consents; the cabinet opens. */
async function activate(browser: Browser, url: string, shotName?: string, locale: "ru" | "kk" = "ru", viewport = DESKTOP) {
  const { context, page } = await guest(browser, locale, viewport);
  await page.goto(url, { waitUntil: "networkidle" });
  expect(new URL(page.url()).hash).toBe("");
  await page.locator("input[type=password]").fill(NEW_PASSWORD);
  await page.locator("#reg-consentData").check();
  await page.locator("#reg-consentTerms").check();
  if (shotName) await shot(page, shotName);
  await page.locator("main form button[type=submit]").click();
  await page.waitForURL(/\/account(\/|$)/);
  return { context, page };
}

async function login(browser: Browser, contact: string, pass: string) {
  const context = await browser.newContext();
  const r = await context.request.post(`${API}/auth/login`, { headers: CSRF, data: { contact, password: pass } });
  return { context, status: r.status() };
}

async function api(method: "GET" | "POST" | "PUT" | "PATCH" | "DELETE", path: string, data?: unknown) {
  const r = await sa.request.fetch(`${API}${path}`, { method, headers: CSRF, data });
  return { status: r.status(), body: r.status() === 204 ? null : ((await r.json()) as { data?: unknown; error?: { code: string } }) };
}

/** The account id by its email, through the SA users list. */
async function userId(address: string) {
  const r = await api("GET", `/admin/users?q=${encodeURIComponent(address)}`);
  const items = (r.body!.data as { items: { id: number; email: string | null }[] }).items.filter((u) => u.email === address);
  expect(items).toHaveLength(1);
  return items[0]!.id;
}

type Company = { bin: string; name: string };

async function fillCompany(page: Page, c: Company) {
  await page.locator("input[name=legal_form]").nth(1).check();
  await page.locator("#reg-bin").fill(c.bin);
  await page.locator("#reg-name").fill(c.name);
  await page.locator("#reg-oked").selectOption({ index: 1 });
  await page.locator("input[name=vat]").nth(1).check();
  await page.locator("#reg-taxRegime").selectOption({ index: 1 });
  await page.locator("#reg-commercialName").fill(`${c.name} торговое`);
  await page.locator("#reg-legalAddress").fill("ТЕСТ, ул. 1");
  await page.locator("#reg-actualAddress").fill("ТЕСТ, ул. 2");
  await page.locator("#reg-city").fill("Астана");
  await page.locator("#reg-fullName").fill("ТЕСТ Директор");
  await page.locator("#reg-position").selectOption("director");
  await page.locator("#reg-phone").fill("7012345678");
  await page.locator("#reg-email").fill(`office-${c.bin}@visual.test`);
}

async function fillPerson(page: Page, name: string, address: string) {
  await page.locator("#reg-person-name").fill(name);
  await page.locator("#reg-person-email").fill(address);
}


// The flow's people and companies, filled in as the steps go.
const companyA: Company = { bin: bin(), name: `ТОО «ТЕСТ Поток ${RUN}»` };
const companyB: Company = { bin: bin(), name: `ТОО «ТЕСТ Форма ${RUN}»` };
const people = { alone: email("alone"), owner: email("owner"), staff: email("staff"), pending: email("pending"), moved: email("moved") };
let companyAId = 0;
let companyBId = 0;
let aloneId = 0;
let ownerId = 0;
let staffId = 0;

test.beforeAll(async ({ browser }) => {
  sa = await signInSA(browser);
  me = ((await (await sa.request.get(`${API}/me`)).json()) as { data: { id: number } }).data.id;
});

test.afterAll(async () => {
  await sa?.close();
});

test("1. an ordinary user: activation link by email", async ({ browser }) => {
  const page = await saPage("/account/admin/users/new");
  await fillPerson(page, "ТЕСТ Одиночка", people.alone);
  await page.getByRole("button", { name: "Отправить" }).click();
  await expect(page.locator("main [role=status]").first()).toContainText(`На ${people.alone} отправлена ссылка активации`);
  await shot(page, "01-user-created-ru");
  const { context, page: user } = await activate(browser, link(people.alone, "account_invite"), "02-activate-ru");
  await shot(user, "03-activated-cabinet-ru");
  await context.close();
  // The used link does not work twice.
  const again = await guest(browser);
  await again.page.goto(link(people.alone, "account_invite"), { waitUntil: "networkidle" });
  await expect(again.page.locator("main [role=alert]")).toContainText("Ссылка недействительна");
  await again.context.close();
  expect((await login(browser, people.alone, NEW_PASSWORD)).status).toBe(204);
  aloneId = await userId(people.alone);
});

test("2. a new company with its owner", async ({ browser }) => {
  const page = await saPage("/account/admin/companies/new");
  await fillCompany(page, companyA);
  await fillPerson(page, "ТЕСТ Владелец потока", people.owner);
  await shot(page, "04-company-new-filled-ru");
  await page.getByRole("button", { name: "Создать компанию" }).click();
  await expect(page.locator("main [role=status]").first()).toContainText("Компания создана.");
  companyAId = Number(/companies\/(\d+)/.exec((await page.getByRole("link", { name: "Открыть компанию" }).getAttribute("href"))!)![1]);
  await shot(page, "05-company-created-ru");
  // The owner activates on a phone, in Kazakh: the page names the company and the role.
  const { context, page: owner } = await guest(browser, "kk", MOBILE);
  await owner.goto(link(people.owner, "account_invite"), { waitUntil: "networkidle" });
  await expect(owner.locator("main")).toContainText(companyA.name);
  await owner.locator("input[type=password]").fill(NEW_PASSWORD);
  await owner.locator("#reg-consentData").check();
  await owner.locator("#reg-consentTerms").check();
  await shot(owner, "06-owner-activate-mobile-kk");
  await owner.locator("main form button[type=submit]").click();
  await owner.waitForURL(/\/account(\/|$)/);
  const mine = (await (await owner.context().request.get(`${API}/me`)).json()) as { data: { companies?: { id: number; role: string }[] } };
  expect(JSON.stringify(mine.data)).toContain(String(companyAId));
  await context.close();
  ownerId = await userId(people.owner);
});

test("3. a user into an existing company", async ({ browser }) => {
  const page = await saPage("/account/admin/users/new");
  await page.getByText("В существующую компанию").click();
  await page.locator("#reg-company-search").fill(companyA.bin);
  await page.getByRole("button", { name: new RegExp(companyA.name.replace(/[«»]/g, ".")) }).click();
  await fillPerson(page, "ТЕСТ Сотрудник потока", people.staff);
  await shot(page, "07-user-into-company-ru");
  await page.getByRole("button", { name: "Отправить" }).click();
  await expect(page.locator("main [role=status]").first()).toContainText(`На ${people.staff} отправлена ссылка активации`);
  const { context } = await activate(browser, link(people.staff, "account_invite"));
  await context.close();
  const card = await saPage(`/account/admin/companies/${companyAId}`);
  await expect(card.locator("main")).toContainText("ТЕСТ Сотрудник потока");
  await expect(card.locator("main")).toContainText("ТЕСТ Владелец потока");
  await shot(card, "08-company-staff-ru");
});

test("4. a company through the shared registration form, owner with an account", async ({ browser }) => {
  const page = await saPage("/account/admin/users/new");
  await page.getByText("Вместе с новой компанией").click();
  // The client checks of the public form run before anything is sent.
  await page.getByRole("button", { name: "Создать компанию" }).click();
  await expect(page.locator("#reg-bin-error")).toBeVisible();
  await fillPerson(page, "", people.alone);
  await fillCompany(page, companyB);
  await page.getByRole("button", { name: "Создать компанию" }).click();
  await expect(page.locator("main [role=status]").first()).toContainText(`У ${people.alone} уже есть аккаунт`);
  companyBId = Number(/companies\/(\d+)/.exec((await page.getByRole("link", { name: "Открыть компанию" }).getAttribute("href"))!)![1]);
  await shot(page, "09-company-via-form-invitation-ru");
  // The person accepts as the owner: the consents are asked first.
  const { context } = await login(browser, people.alone, NEW_PASSWORD);
  await context.addCookies([{ name: "qurylys_locale", value: "ru", url: test.info().project.use.baseURL! }]);
  const user = await context.newPage();
  await user.goto("/account/invitations", { waitUntil: "networkidle" });
  const accept = user.getByRole("button", { name: "Принять" });
  await expect(accept).toBeDisabled();
  await user.locator("[id^=reg-consentData-]").check();
  await user.locator("[id^=reg-consentTerms-]").check();
  await shot(user, "10-invitation-owner-consents-ru");
  await accept.click();
  await expect(user.getByRole("button", { name: "Принять" })).toHaveCount(0);
  await context.close();
  const card = await saPage(`/account/admin/companies/${companyBId}`);
  await expect(card.locator("main")).toContainText("ТЕСТ Одиночка");
});

test("5. editing a user and a company", async () => {
  const page = await saPage(`/account/admin/users/${aloneId}`);
  const profile = page.locator("section, div").filter({ has: page.getByRole("heading", { name: "Профиль" }) }).last();
  await profile.getByLabel("ФИО").fill("ТЕСТ Одиночка Изменён");
  await profile.getByRole("button", { name: "Сохранить" }).click();
  await expect(page.getByText("Сохранено.")).toBeVisible();
  await page.reload({ waitUntil: "networkidle" });
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("ТЕСТ Одиночка Изменён");

  const edit = await saPage(`/account/admin/companies/${companyAId}/edit`);
  await edit.locator("#reg-commercialName").fill(`Новое название ${RUN}`);
  await edit.getByRole("button", { name: "Сохранить" }).click();
  await edit.waitForURL(new RegExp(`/companies/${companyAId}$`));
  await expect(edit.locator("main")).toContainText(`Новое название ${RUN}`);
  await shot(edit, "11-company-edited-ru");
});

test("6. MRX keeps its role through the SA's edits", async ({ browser }) => {
  expect((await api("PUT", `/admin/users/${aloneId}/mrx`, { enabled: true })).status).toBe(204);
  // Email change: the old address works until the link is opened.
  const page = await saPage(`/account/admin/users/${aloneId}`);
  await page.getByLabel("Новый email").fill(people.moved);
  await page.getByRole("button", { name: "Сменить email" }).click();
  await expect(page.getByText(`Ссылка подтверждения отправлена на ${people.moved}.`)).toBeVisible();
  await page.reload({ waitUntil: "networkidle" });
  await expect(page.locator("main")).toContainText(`Смена email: ${people.moved}`);
  await shot(page, "12-user-card-pending-email-ru");
  expect((await login(browser, people.alone, NEW_PASSWORD)).status).toBe(204);
  const { context, page: confirm } = await guest(browser);
  await confirm.goto(link(people.moved, "confirm_new_email"), { waitUntil: "networkidle" });
  await shot(confirm, "13-confirm-email-ru");
  await confirm.getByRole("button", { name: "Подтвердить" }).click();
  await expect(confirm.locator("main")).toContainText("Email изменён. Входите с новым адресом.");
  await context.close();
  expect((await login(browser, people.alone, NEW_PASSWORD)).status).not.toBe(204);
  const moved = await login(browser, people.moved, NEW_PASSWORD);
  expect(moved.status).toBe(204);
  const mrx = (await (await moved.context.request.get(`${API}/me`)).json()) as { data: { platform_roles: string[] } };
  expect(mrx.data.platform_roles).toEqual(["mrx"]);
  expect((await moved.context.request.get(`${API}/mrx/requests?status=in_review`)).status()).toBe(200);
  await moved.context.close();
});

test("7. password reset by link", async ({ browser }) => {
  const page = await saPage(`/account/admin/users/${aloneId}`);
  await page.getByRole("button", { name: "Отправить ссылку" }).click();
  await expect(page.getByText("Ссылка отправлена.")).toBeVisible();
  const before = await login(browser, people.moved, NEW_PASSWORD);
  expect(before.status).toBe(204);
  const { context, page: reset } = await guest(browser);
  await reset.goto(link(people.moved, "admin_password_reset"), { waitUntil: "networkidle" });
  await reset.locator("input[type=password]").fill(SECOND_PASSWORD);
  await shot(reset, "14-reset-password-ru");
  await reset.getByRole("button", { name: "Сохранить пароль" }).click();
  await expect(reset.locator("main")).toContainText("Пароль изменён. Все сессии завершены");
  await context.close();
  // Every session ends; the old password stops working.
  expect((await before.context.request.get(`${API}/me`)).status()).toBe(401);
  expect((await login(browser, people.moved, NEW_PASSWORD)).status).not.toBe(204);
  const after = await login(browser, people.moved, SECOND_PASSWORD);
  expect(after.status).toBe(204);
  expect(((await (await after.context.request.get(`${API}/me`)).json()) as { data: { platform_roles: string[] } }).data.platform_roles).toEqual(["mrx"]);
});

test("8. resending and cancelling an invitation", async ({ browser }) => {
  const page = await saPage("/account/admin/users/new");
  await fillPerson(page, "ТЕСТ Ожидающий", people.pending);
  await page.getByRole("button", { name: "Отправить" }).click();
  await expect(page.locator("main [role=status]").first()).toBeVisible();
  const first = link(people.pending, "account_invite");
  const list = await saPage("/account/admin/users/invites");
  const row = list.locator("main li").filter({ hasText: people.pending });
  await row.getByRole("button", { name: "Отправить заново" }).click();
  await expect(list.getByText("Новая ссылка отправлена.")).toBeVisible();
  await shot(list, "15-invites-resent-ru");
  const second = link(people.pending, "account_invite");
  expect(second).not.toBe(first);
  const old = await guest(browser);
  await old.page.goto(first, { waitUntil: "networkidle" });
  await expect(old.page.locator("main [role=alert]")).toContainText("Ссылка недействительна");
  await row.getByRole("button", { name: "Отменить" }).click();
  await expect(list.locator("main li").filter({ hasText: people.pending })).toHaveCount(0);
  await old.page.goto(second, { waitUntil: "networkidle" });
  await expect(old.page.locator("main [role=alert]")).toContainText("Ссылка недействительна");
  await old.context.close();
});

test("9. the last owner of a company stays", async () => {
  // Company B: its only owner is the person from step 4.
  const page = await saPage(`/account/admin/companies/${companyBId}`);
  const owner = page.locator("main li").filter({ hasText: "ТЕСТ Одиночка" });
  await owner.getByLabel("Роль").selectOption("employee");
  await expect(page.getByText("В компании должен остаться хотя бы один владелец.")).toBeVisible();
  await owner.getByRole("button", { name: "Исключить" }).click();
  await expect(page.getByText("В компании должен остаться хотя бы один владелец.")).toBeVisible();
  await shot(page, "16-last-owner-ru");
  await page.reload({ waitUntil: "networkidle" });
  await expect(page.locator("main li").filter({ hasText: "ТЕСТ Одиночка" }).getByLabel("Роль")).toHaveValue("owner");
});

test("10. deleting and restoring a user and a company", async ({ browser }) => {
  // The only owner of a company is not deleted: the company would be left without one.
  const owner = await saPage(`/account/admin/users/${aloneId}`);
  await owner.getByLabel("Причина").fill("Проверка удаления");
  await owner.getByRole("button", { name: "Удалить", exact: true }).click();
  await expect(owner.getByText("В компании должен остаться хотя бы один владелец.")).toBeVisible();
  await expect(owner.getByRole("button", { name: "Восстановить" })).toHaveCount(0);

  staffId = await userId(people.staff);
  const page = await saPage(`/account/admin/users/${staffId}`);
  await page.getByLabel("Причина").fill("Проверка удаления");
  await page.getByRole("button", { name: "Удалить", exact: true }).click();
  await expect(page.getByRole("button", { name: "Восстановить" })).toBeVisible();
  await expect(page.locator("main")).toContainText("Удалён");
  await shot(page, "17-user-deleted-ru");
  expect((await login(browser, people.staff, NEW_PASSWORD)).status).not.toBe(204);
  await page.getByRole("button", { name: "Восстановить" }).click();
  await expect(page.getByLabel("Причина")).toBeVisible();
  expect((await login(browser, people.staff, NEW_PASSWORD)).status).toBe(204);

  const card = await saPage(`/account/admin/companies/${companyBId}`);
  await card.getByLabel("Причина").fill("Проверка удаления");
  await card.getByRole("button", { name: "Удалить", exact: true }).click();
  await expect(card.locator("main")).toContainText("Удалено");
  await shot(card, "18-company-deleted-ru");
  await card.getByRole("button", { name: "Восстановить" }).click();
  await expect(card.getByLabel("Причина")).toBeVisible();
});

test("11. the last active SA cannot be removed", async () => {
  const page = await saPage(`/account/admin/users/${me}`);
  // No deletion and no blocking of oneself in the interface.
  await expect(page.getByLabel("Причина")).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Заблокировать" })).toHaveCount(0);
  await shot(page, "19-sa-own-card-ru");
  const del = await api("POST", `/admin/users/${me}/delete`, { reason: "Проверка" });
  expect([del.status, del.body?.error?.code]).toEqual([409, "self_action"]);
  const role = await api("PUT", `/admin/users/${me}/sa`, { enabled: false });
  expect(role.status).toBe(409);
  const block = await api("PUT", `/admin/users/${me}/status`, { blocked: true });
  expect(block.status).toBe(409);
});

test("12. every action is in the journal, without secrets", async () => {
  type Entry = { action: string; details: Record<string, unknown> };
  const entries: Entry[] = [];
  for (const q of [`user=${aloneId}`, `user=${ownerId}`, `user=${staffId}`, `company=${companyAId}`, `company=${companyBId}`, "action=user.invite_resent", "action=user.invite_cancelled"]) {
    const r = await api("GET", `/admin/audit?${q}`);
    expect(r.status).toBe(200);
    entries.push(...(r.body!.data as { items: Entry[] }).items);
  }
  const actions = new Set(entries.map((e) => e.action));
  for (const a of [
    "user.invited", "user.activated", "user.updated", "user.email_change_requested", "user.email_changed",
    "user.password_reset_requested", "user.password_reset", "user.deleted", "user.restored",
    "company.created_by_sa", "company.updated_by_sa", "company.member_invited", "company.deleted", "company.restored",
    "user.invite_resent", "user.invite_cancelled",
  ]) expect.soft(actions, a).toContain(a);
  const text = JSON.stringify(entries);
  for (const secret of [NEW_PASSWORD, SECOND_PASSWORD, ...outbox().filter((m) => m.link?.includes("#")).map((m) => m.link!.split("#")[1]!)]) {
    expect(text).not.toContain(secret);
  }
  const page = await saPage(`/account/admin/audit?user=${aloneId}`);
  await shot(page, "20-journal-ru");
});
