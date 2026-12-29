# QURYLYS — правила проекта

B2B-маркетплейс строительных материалов для Казахстана. Несколько поставщиков, основной язык интерфейса — казахский, второй — русский.

**Продолжение работы:** сначала прочитать [docs/current-task.md](docs/current-task.md) — текущая незавершённая задача, следующий шаг и ограничения.

## Требования (читать перед изменением ролей, доступа и бизнес-логики)

- ТЗ (PDF): `docs/specifications/` (PDF не в git, репозиторий публичный; сверка по SHA-256 из README там же). Роли: `docs/roles-and-permissions.md`. Статус: `docs/requirements-status.md`. Отступления: `docs/spec-deviations.md`. Решения заказчика: `docs/decisions/` (этап 3 — `supplier-stage-3.md`, план — `docs/plans/stage-3-supplier.md`, приёмка — `docs/testing/supplier-stage-3-acceptance.md`; пункты «Доп.» — не требование PDF).
- Перед изменением ролей, прав, цен, заказов, проверки компаний прочитать эти документы. «Требует уточнения» не додумывать — спросить. `owner` ≠ CA.
- Вместе с поведением обновлять `docs/requirements-status.md`.

## Стек (не менять без отдельной задачи)

- Backend: Go 1.27 (тулчейн CI и Dockerfile; `go.mod` — язык 1.25) + Gin. БД через `database/sql` + `github.com/jackc/pgx/v5/stdlib`. **Без GORM и lib/pq.**
- Миграции: Goose, только SQL, файлы `backend/migrations/NNNNN_name.sql`, встроены в бинарник `migrate` через `embed`.
- PostgreSQL 17 (builtin-локаль `C.UTF-8`) локально; production — системный PostgreSQL 16 на VPS (libc `C.UTF-8`, БД `qurylys_b2b`, не пересоздавать). CI проверяет обе конфигурации.
- Frontend: Node.js 26 (`frontend/.nvmrc` = Dockerfile = CI), Next.js 16 (App Router) + TypeScript (strict) + Tailwind CSS 4.
- Инфраструктура: Docker Compose + Nginx (единый домен: `/api/` → API, остальное → Next.js). Production: образы из GHCR, `deploy/compose.prod.yml`, системный Nginx, деплой — `docs/deployment.md`.
- Платные сервисы не подключать без отдельной задачи. Ничего не деплоить без отдельной задачи.
- **Реестр образов — только GHCR** (`ghcr.io/almukhanbetov`, решение от 20.12.2026). В `ci.yml` и Dockerfile — только образы `ghcr.io/almukhanbetov/qurylys-*:<тег>@sha256:<digest>`; Amazon ECR Public и Docker Hub в CI/CD не использовать. Базовые образы (PostgreSQL 16 и 17, Go, Alpine, Node.js, BuildKit) — неизменённые копии официальных из списка `ci/base-images/Dockerfile` (единственное место версий и digest; политика версий — `ci/base-images/policy`). Обновления Dependabot доводит `base-image-sync` (политика → копия в GHCR → проверка копии → закрепление ссылок → CI; слияние — только заказчик), вручную — `mirror-base-images`; источник только `mirror.gcr.io`, с проверкой digest и provenance. Ссылки на новый образ — только после его публикации. Другой источник — по согласованию с заказчиком. Проверки: `registry-preflight` в CI, `.github/scripts/check-image-sources.sh`, самотест `.github/scripts/tests/base-images-test.sh`. Порядок — `docs/deployment.md`, раздел 11.

## Backend

- Модули по предметной области: `backend/internal/<module>/` с файлами `model.go`, `handler.go`, `service.go`, `repository.go` — только те, что реально нужны. Пустых файлов и абстракций «для структуры» не создавать.
- Зависимости строго: `router → handler → service → repository → PostgreSQL`. Handler не пишет SQL, repository не знает про HTTP.
- `cmd/api/main.go` только собирает конфигурацию, пул и сервер.
- SQL — только параметры `$n`. Пользовательский ввод никогда не попадает в текст запроса. Имена полей сортировки — только из фиксированной карты (`products.sortClauses`).
- Ошибки клиенту: `{"error": {"code", "message"}}` через `internal/httpx`. Внутренние ошибки логируются, клиенту — общее сообщение.
- Конфигурация — только переменные окружения (`internal/config`). Секреты не коммитить; `.env.example` без реальных значений.
- Межмодульные зависимости — без циклов (сейчас `products` использует `offers.PublicView`/`RetailInStock`/`DemoCondition` и `suppliers.PublicSupplierSQL`, `offers` — `companies.Authorize`, `selleroffers` — `offers.PublicView`, `companies` использует `auth.Principal`, `cards` — `gtin.SourceKinds`, `offers.PublicView` и `companies.InvolvedSQL`; GTIN нормализует только `gtin` (`cards`, `catalog`, `selleroffers`); заявку на изменение карточки (K2A) `catalog` проверяет и применяет только через `cards.CheckChange`/`cards.ApplyChange` (правила N3 — одни для правки модератором и заявки), кто может её подать — `selleroffers.ChangeAllowedSQL`, годность карточки — `selleroffers.UsableCardSQL`; сведения о товаре — `details` (`cards`, `catalog`, `products`), фото — `images` (`cards`, `catalog`; сам использует `products.PublicCardSQL`); `catalog` — `selleroffers.ParseDraft`/`CheckDraft` для черновика предложения в заявке, `companies` и `references` — `locations`, `verification` и `catalog` — `brands` для разрешённых брендов поставщика `company_brands`; `cards` и `catalog` — `templates`, `templates` — `products.Units`; `admin` читает `delivery` (режимы почты) и `ratelimit.Used`; `catalogadmin` (панель каталога на основе KASPIGOODS, [docs/decisions/catalog-admin.md](docs/decisions/catalog-admin.md)) — `offers.PublicView`/`DemoCondition`/`ListByProduct` и `details`; `router` передаёт `admin` список файлов `migrations`).
- Доступ: сессии — `internal/auth` (HttpOnly-cookie), CSRF — `middleware.CSRF` на всём `/api/v1`. Любой запрос к данным компании проходит через `companies.Authorize` (членство → активная компания → роль). См. `docs/accounts.md`.
- Статус проверки компании меняется только через `internal/verification` (и триггеры миграции 00008; триггер ключевых реквизитов заменён в 00016); список ключевых реквизитов — в триггере, `companies.keyChange`, `verification.keyChanged` и `CompanyForm.KEY_FIELDS`, меняются вместе. Файлы — только через обработчики с проверкой прав.
- `catalog.moderate`, `catalog.categories`, `catalog.brands` — разрешения (`platform_permissions`, `auth.GrantablePermissions`), не роли; каждое проверяется в транзакции действия (`auth.HasPermission`), ни одно не следует из `sa`/`mrx` или из другого. Список меняется вместе с CHECK `platform_permissions_valid`.
- Карточка товара создаётся только одобрением заявки (`internal/catalog`), модератором (`internal/cards`, в том числе публикацией черновика `product_drafts` — это не карточка, CA10) или seed; GTIN — только подтверждённый. Без GTIN — только в категориях, где шаблон это разрешает (`gtin_optional`), с причиной и подтверждением модератора (T1). Правка карточки с настоящими предложениями — только косметика (N3: `cards.sameNumbers` и триггер `products_linked_guard`). Демо-карточки меняет только seed.
- Характеристики: шаблоны конечных категорий — `internal/templates` ([docs/decisions/catalog-templates.md](docs/decisions/catalog-templates.md)). Одна форма на все категории, данные — `internal/templates/data/*.json`, загрузка — `admin import-templates`. Опубликованная версия неизменна, правка — новая версия; один код характеристики — один смысл. После правки JSON: `make templates-review check-templates templates-functional`; остальные шаблоны PDF — `make templates-scaffold/accept/approve` ([порядок](docs/plans/product-templates/README.md)). Категорию, единицу, характеристики и исключение GTIN проверяет только `templates.CheckProduct`; форма одна — `features/product-form` (разделы — `ProductSections`), подсказки `lib/characteristics.ts` повторяют `templates.Check`; в панели каталога — редактор KASPIGOODS (`features/catalog-admin`, решение CA12) на тех же API, шаблонах и `lib/characteristics.ts`, своих проверок у него нет. Список единиц — в `products_unit_valid`, `catalog_requests_unit_valid`, `attribute_template_versions_units`, `products.Units` и `UNITS`, виды упаковки — в `attribute_template_versions_packages`, `offers_pack_kind_valid`, `templates.packages` и `PackKind`: меняются вместе. Catalog 2.0 ([план](docs/plans/catalog-2.0/README.md)): единицы измерения характеристик (не единицы продажи) — справочник `measure_units` (00026, меняется только миграцией вместе с `units.tsv` и `data/units.json`, их сверяет `TestCatalogV2Units`), число в базовой единице — `value_base`, выбранные значения списков — строки `product_attribute_options`; всё это пишет только `templates.Checked.Save` вместе с `value`. Список типов — в `attributes_type_valid` и реестре `templates.Kind` (`kinds.go`; их сверяет `TestCatalogV2TypesMatchDatabase`); multi_enum не бывает вариантом и условием (`template_attributes_multi_guard`). Файлы шаблонов — `schema: 2`: у характеристики `unit` (код справочника), объединённые коды — `data/merges.json` (старый код в файлах не возвращается), общие поля — базовые наборы `data/bases/*.json` через `include` (только в категориях под категорией набора); развёртку делают `templates.Parse` и `datafiles.py` одинаково. Отличия от формата 1 проверяет `make catalog-v2-compare`. Тип, которого не знает старое мобильное приложение, требует возможности в `X-Qurylys-Features` (`Kind.Feature`); без неё шаблон отдаётся `QURYLYS-Mobile/*` с 409 `client_update_required`. Возможности приложения — `clientFeatures` (`core/network/api_client.dart`); новый тип добавляется в `Kind`, в обе формы (`ProductFields.tsx`, `characteristic_fields.dart`), в подсказки (`lib/characteristics.ts`, `product_form/data/characteristics.dart`) и в `clientFeatures`; `make templates-functional` сверяет подсказки сайта и Flutter с ответами сервера на всех шаблонах.
- Производитель, страна, артикул производителя, модель, вес и габариты — только `internal/details` (`details.Names`, CHECK в 00025 и 00028, `lib/details.ts`; меняются вместе); у карточки с настоящими предложениями заполненные не меняются (`products_details_guard`, для модели — `products_model_guard`). Фото — только `internal/images`: сервер хранит свой JPEG, исходные байты и EXIF не хранятся; публично — только фото публичной карточки. Черновик предложения заявки (`catalog_request_offers`) видит только компания, не модератор (S3). Документов и сертификатов пока нет (отложено). Те же поля и правила — во Flutter (`features/product_form`).
- `products.brand` — отображаемый текст; у привязанной карточки его ставит триггер из `brands`. Похожие тексты брендов не объединять автоматически.
- 19 ролей ТЗ — справочник `system_roles` (только чтение, `internal/roles`): он ничего не выдаёт. Действуют `owner`/`employee`, `sa`, `mrx` и разрешения каталога; `owner` ≠ CA/GD. Будущие назначения — только по `system_roles.code`, у ERP-ролей с `organization_id`.
- Суперадминистратор SA (`platform_roles.sa`, миграция 00019, [docs/decisions/super-admin.md](docs/decisions/super-admin.md)) действует только в сессии, открытой кодом SA и одноразовым кодом (`sessions.mfa_at`); в коде нет привязки к конкретному пользователю. Последнего действующего SA нельзя снять, заблокировать или удалить (триггер `platform_last_sa_guard`). SA (`internal/admin`) видит пользователей, компании с реквизитами и контактами и заявки на проверку только для просмотра (решения SA14–SA17): решения по проверке — только MRX; каждое открытие документа проверки пишется в журнал без содержимого; просмотр журнала — `audit.viewed`, одинаковый не чаще раза в минуту, изменения — всегда. Паролей, хешей, токенов, кодов, строк подключения и IP в ответах нет; детали журнала — только из списка `admin.auditDetailKeys`.
- Деньги и количества предложений — `internal/quantity`, `sale_rule_ok` и `frontend/src/lib/quantity.ts` меняются вместе. Опт (`offer_price_tiers`) читает только `offers.Prices` (`GET /companies/:id/prices`, N1); в публичные ответы, SSR и HTML он не попадает. `owner_state = published` не означает публичный показ: показ — только представление `public_offers` (docs/catalog.md).
- Персональные ответы — `Cache-Control: no-store`. Коды, пароли и токены не попадают в логи, аудит и ответы API.

## Предметная модель

- **Product** — общая карточка (название kk/ru, категория, характеристики, единица измерения). **Offer** — условия конкретного поставщика (цена, остаток, мин. заказ, доставка). Не смешивать. Корзина/заказы ссылаются на `offers.id`.
- Категории — дерево через `parent_id`; циклы запрещены триггером.
- Компания: покупатель и/или поставщик. Пользователь связан с компанией через членство (`company_members`: owner/employee). Платформенный администратор — отдельный уровень. Права никогда не выдаются по вводимому пользователем «коду роли».
- **Деньги — целые тиыны (`BIGINT`/`int64`/`amount_tiyn`), никогда float.** См. `docs/money.md`. Количества — `NUMERIC`, в API строкой.
- Публичный показ предложения — представление `public_offers` (миграция 00013, `offers.PublicView`); причины в кабинете — `selleroffers.reasonsSQL`; цена «от» — `offers.RetailInStock`; демо — `offers.DemoCondition`, отдельно от настоящих (R7). Правило описано в `docs/catalog.md`, меняются вместе.

## Данные

- Демо-данные: только `backend/internal/seed/demo.sql`, идемпотентно (upsert по slug), `is_demo = TRUE`, компании «Демо жеткізуші №N» без БИН. Seed не запускается автоматически и отказывается работать при `APP_ENV=production` без `-allow-production`.
- Не выдумывать реальные компании, бренды, отзывы, статистику. Демо-данные в UI помечать как демо.

## Frontend

- Тексты интерфейса — только в словарях `src/lib/i18n/dictionaries/{kk,ru}.ts`. `kk.ts` — эталон, тип `Dictionary` заставляет `ru.ts` иметь те же ключи.
- Язык хранится в cookie `qurylys_locale`, меняется Server Action `setLocale`; серверные компоненты читают `getI18n()`, клиентские — `useI18n()`. Поля из API: `pick(locale, x_kk, x_ru)`.
- Каждый экран с данными имеет состояния: загрузка, пусто, ошибка с повтором.
- Нереализованные функции (корзина и т. п.) либо скрыты, либо явно отключены с меткой «Жақында/Скоро». Никаких заглушек, имитирующих работу.
- Публичная карточка — `products.PublicCardSQL`, публичный поставщик — `suppliers.PublicSupplierSQL`; публичные поля поставщика — только перечисленные в решениях A8 и A13 (без БИН, адресов, контактов). Новые публичные поля — только по решению.
- Браузер ходит в `NEXT_PUBLIC_API_BASE_URL` (`/api/v1` за Nginx), SSR — в `API_INTERNAL_URL`.
- Структура: `app/(public)` (маркетплейс, вход, регистрация компании), `app/(cabinet)` (кабинет `/account/**`) и `app/(auth)` (регистрация аккаунта и восстановление) — маршруты, `components/ui` и `components/layout` (общие), `features/<область>` (логика экранов), `lib`, `hooks`, `types`.

## Утверждённые страницы (обязательно)

Дизайн-система, макеты, список маршрутов и утверждённые страницы — [docs/design-system.md](docs/design-system.md). Визуальные тесты — [docs/testing/visual.md](docs/testing/visual.md).

- Меняя одну страницу, не трогать другие без необходимости. Задача «переделать страницу X» меняет только X.
- Утверждённый вид страниц (главная, каталог, поставщики, акции, доставка, вход, восстановление пароля, регистрация; список — design-system.md, раздел 9) не заменять без явного согласия.
- Существующие маршруты и компоненты не удалять и не переименовывать без согласия. Новые дублирующие маршруты, страницы и отдельные HTML-шаблоны вне приложения не создавать.
- Визуальная задача не переписывает работающую бизнес-логику: API, проверки прав, отправку форм, сессии.
- Макеты разделены: `(public)` — маркетплейс (`Header`, `MainNav`, `Footer`), в нём же вход `/login` и регистрация компании `/register` (общие шапка, меню и подвал, у входа — панель `AuthCard`); `(auth)` — регистрация аккаунта и восстановление (своя светлая шапка, `AuthCard`). Шапку, меню и подвал не копировать в страницы: только через макет. Кабинет — группа `(cabinet)`: у активной компании-поставщика `SupplierShell` (свои шапка и меню), у остальных — `MarketplaceFrame` (те же шапка и подвал) и `AccountShell` (выбирает `CabinetFrame`, макет группы `account/(work)`). `/account/admin/**` в сессии SA — `SAShell` (`features/super-admin`: свои `SASidebar`, `SAHeader`, `SAContent`), иначе — `CabinetFrame`.
- Перед изменением общего компонента (`components/layout`, `components/ui`, `AuthCard`, `LoginIntro`, `globals.css`) найти все страницы, которые его используют (`grep`), и проверить их. Глобальные стили для всех `button`, `input`, `h1` и т. п. не добавлять.
- Палитра — только токены `globals.css` (HEX в design-system.md); логотип — `Logo`/`BrandLogo` (здание QURYLYS).
- Если задача противоречит утверждённому дизайну или этим правилам — сначала спросить пользователя.
- Задача, меняющая интерфейс, сдаётся с прогоном `npm run test:visual`.
- Визуальные эталоны (`frontend/e2e/__screenshots__`) нельзя перезаписывать ради прохождения тестов. Изменение утверждённого дизайна и его эталона — только после согласования с пользователем, в том числе когда эталон изменился из-за новых тестовых данных стенда. До согласования показать снимки до и после. Без согласования допустим только `--update-snapshots=missing` (эталоны новых страниц).
- Тестовые данные визуального стенда — только [visual-stand.sql](frontend/e2e/fixtures/visual-stand.sql) и [visual-cabinet.sql](frontend/e2e/fixtures/visual-cabinet.sql) в локальной базе `qurylys_visual`; на VPS и в общие базы не загружать. Пароль тестовых пользователей кабинета — только в `VISUAL_PASSWORD`, в репозиторий не попадает.

## Рабочий процесс и проверки

Скрипты и уровни — [docs/development.md](docs/development.md). Результаты, журналы и отчёты — в `.work/` (не в git).

```bash
make check-fast      # после каждой правки: только изменённое относительно origin/main (~15 с)
make test-backend PG=both PKG=./internal/router RUN=TestSA   # модуль; также test-frontend, test-sa, test-visual, test-flow, test-migrations
make check-all       # один раз на окончательном коммите перед приёмкой: PG16+17, frontend, визуальные ×2, сценарий SA, миграции, отчёт
make report          # отчёт в .work/reports — основа отчёта заказчику
```

- Не повторять проверки неизменённого кода; повторять полную проверку, если после неё менялся код.
- Не заявлять об успешной проверке, если она не запускалась.
- Состояние задачи — только в [docs/current-task.md](docs/current-task.md) (кратко: задача, ветка, коммит, результаты, ожидающие решения, следующий шаг); история — в `docs/task-history.md`. Секреты в документы не писать.
