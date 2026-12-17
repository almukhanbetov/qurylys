# Статус требований ТЗ

Источник — текст [ТЗ 1.0](specifications/README.md), отступления — [spec-deviations.md](spec-deviations.md), роли — [roles-and-permissions.md](roles-and-permissions.md).

Статусы определены по коду ревизии `0f63f96` (в `main`; на production — `8e7e5b2`: шаги 3.1–3.4, администрирование, публичные бренды и поставщики) и шагу 3.4 «Публичный показ предложений» (`8e7e5b2`, выложен на production 30.11.2026). Развёртывание на VPS не оценивается. **Реализовано** — есть код и тест либо однозначное подтверждение в коде; **частично** — выполнена часть; **требует проверки** — по репозиторию установить нельзя. Отступление и принятое решение не делают требование реализованным.

| реализовано | частично | не реализовано | требует проверки | всего |
|---|---|---|---|---|
| 22 | 24 | 38 | 4 | 88 |

## Основа и доступ

| Требование | Источник | Статус | Подтверждение |
|---|---|---|---|
| Пользователь в нескольких организациях, контексты раздельны | §01, с. 3 | частично | `TestMembershipAndActiveCompany`, `TestCompanyIsolation` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)); ролей ТЗ внутри компании нет |
| Регистрация доступна каждому | §01, с. 3 | частично | `TestRegistrationLoginLogout` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)); на практике только email, [smtp.go](../backend/internal/delivery/smtp.go) |
| Платформа не принимает оплату и не организует доставку | §01, с. 3 | реализовано | платёжных и логистических модулей нет: [router.go](../backend/internal/router/router.go) |
| Backend проверяет членство и роль на каждый запрос | §03, с. 5 | реализовано | [companies.Authorize](../backend/internal/companies/repository.go); `TestCompanyIsolation` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)) |
| Доступ к филиалу, `branch_id` | §03, с. 5; BR-14, с. 15 | не реализовано | таблицы филиалов в [00007_company_accounts.sql](../backend/migrations/00007_company_accounts.sql) и других миграциях нет |
| 19 ролей и разрешения (RBAC) | §02, с. 3–4; §03, с. 5 | не реализовано | справочник 19 ролей без назначений (локально): [00012](../backend/migrations/00012_system_roles.sql), `TestRolesDirectory`, `TestSystemRolesAreFixed` ([roles_integration_test.go](../backend/internal/router/roles_integration_test.go)); действуют только `owner`/`employee` ([00007_company_accounts.sql](../backend/migrations/00007_company_accounts.sql)) и `mrx`/`admin` ([00006_users_auth.sql](../backend/migrations/00006_users_auth.sql)); из ролей ТЗ частично работают MP, SL, MRX |
| Смена организации: контекст меняется полностью, кэш очищается | §17, с. 16 | частично | `TestMembershipAndActiveCompany` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)); кэш — [hardNavigate](../frontend/src/lib/redirect.ts), автотеста на кэш нет |
| JWT/refresh | §03, с. 5 | не реализовано | сессии в cookie — [B1](../docs/spec-deviations.md); безопасность входа: `TestLoginBruteForce`, `TestCSRF` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)) |
| Аудит всех важных действий | §17, с. 16 | частично | [audit.go](../backend/internal/audit/audit.go) — аккаунты, компании, роли; `TestPlatformRoles` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)); просмотра журнала нет |
| `GET /audit/events` по разрешению | §15, с. 15 | не реализовано | маршрута нет: [handler.go](../backend/internal/auth/handler.go) |
| Ограничение доступа к персональным данным | §17, с. 16 | частично | контакты сотрудников скрыты от `employee`: `TestMembershipAndActiveCompany` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)); администратор видит контакты всех |
| Текст предупреждения безопасности | §13, с. 14 | частично | показан только при регистрации: [RegisterForm.tsx](../frontend/src/features/auth/RegisterForm.tsx); профиль продавца, предложение, заказ, справка — нет |
| Факт ознакомления при заказе — в журнале | §13, с. 14 | не реализовано | заказов нет |
| Push и in-app уведомления | §03, с. 5 | не реализовано | только email: [templates.go](../backend/internal/delivery/templates.go) |

## MP — покупатель

| Требование | Источник | Статус | Подтверждение |
|---|---|---|---|
| MP-01: поиск по названию, SKU и GTIN | §05, с. 7 | реализовано (выложено 30.11.2026, 3.4) | название, бренд, артикул каталога, подтверждённый GTIN в любой длине и `seller_sku` только публичных предложений: `TestPublicOfferSearchSortAndAssortment`, `TestPublicOfferLeaks` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)); `TestSearch` ([router_integration_test.go](../backend/internal/router/router_integration_test.go)) |
| MP-01: порядок предложений по цене | §05, с. 7 | реализовано | настоящие и демо раздельно, внутри — доступные по цене выбранного уровня: `TestPublicOfferSearchSortAndAssortment` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)), `TestOffersForProduct`; сравнение по уровню — [offers.ts](../frontend/src/lib/offers.ts) |
| MP-02: фильтры категория, бренд, город, цена, наличие | §05, с. 7 | частично | категория: `TestFilterByCategoryIncludesDescendants` ([router_integration_test.go](../backend/internal/router/router_integration_test.go)); бренд (только явно привязанные карточки, локально): `TestPublicBrands` ([public_integration_test.go](../backend/internal/router/public_integration_test.go)); город, цена и наличие — нет |
| MP-02: общая карточка, без дублей ([S3](decisions/supplier-stage-3.md)) | §05, с. 7; §01, с. 3 | частично | карточка отделена от предложения: [00005_offers.sql](../backend/migrations/00005_offers.sql); дубль по подтверждённому GTIN запрещён при заявке, одобрении и создании модератором: `TestCardAdministration` ([admin_integration_test.go](../backend/internal/router/admin_integration_test.go)); дубли карточек без GTIN не выявляются |
| MP-03: фото, SKU, GTIN, хранение, партия | §05, с. 7 | не реализовано | полей нет: [00004_products.sql](../backend/migrations/00004_products.sql) (есть описание и характеристики) |
| MP-04: цена, НДС, объём, минимум, остаток, компания | §05, с. 7 | реализовано (выложено 30.11.2026, 3.4) | продавец, город, уровни, цена за единицу и упаковки отдельно, минимум, шаг, остаток, НДС: `TestPublicOfferFields` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)); [OffersList.tsx](../frontend/src/features/products/OffersList.tsx) |
| MP-05: корзина одного продавца | §05, с. 7 | не реализовано | в репозитории нет |
| MP-06: подтверждение заказа | §05, с. 7 | не реализовано | в репозитории нет |
| MP-07: история заказов | §05, с. 7 | не реализовано | в репозитории нет |
| MP-08: профиль, данные компании, заявка на проверку | §05, с. 7 | реализовано | [CompanyView.tsx](../frontend/src/features/account/CompanyView.tsx), [VerificationView.tsx](../frontend/src/features/account/VerificationView.tsx); `TestVerificationFullFlow` ([verification_integration_test.go](../backend/internal/router/verification_integration_test.go)) |
| MP-08: РРЦ зарегистрированным, опт только одобренным | §05, с. 7; §01, с. 3 | реализовано (выложено 30.11.2026, 3.4) | опт — только `GET /companies/:id/prices` члену выбранной проверенной компании-покупателя (N1): `TestWholesaleAccess` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)); РРЦ видна и гостям ([A7](../docs/spec-deviations.md)) |

## SL — продавец

| Требование | Источник | Статус | Подтверждение |
|---|---|---|---|
| SL-01: дашборд | §06, с. 9 | не реализовано | в репозитории нет |
| SL-02: свои предложения, публикация, цена | §06, с. 9 | реализовано (выложено 30.11.2026, 3.4) | кабинет и выбор владельца: `TestSellerOfferReferenceExample` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)); публичный показ по `public_offers`: `TestPublicOfferConditions` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)) |
| SL-03: форма товара, 23 поля | §06, с. 9 | не реализовано | в репозитории нет |
| SL-04: РРЦ/Опт/Крупный опт и минимумы | §06, с. 9 | реализовано | `TestSellerOfferValidation`, `TestSellerOfferReferenceExample` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)) |
| SL-05: простой остаток | §06, с. 9 | реализовано | изменение владельцем, проверка единиц: `TestSellerOfferValidation` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)); синхронизация с WMS — ERP |
| SL-06: заказы и статусы | §06, с. 9 | не реализовано | в репозитории нет |
| SL-07: БИН, адреса, директор, телефон, город, часы работы | §06, с. 9 | частично | нет часов работы; представитель вместо директора: `TestCompanyDetails` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)) |

## MRX — верификация

| Требование | Источник | Статус | Подтверждение |
|---|---|---|---|
| MRX-01: список и статусы | §07, с. 11 | частично | новая и проверяется объединены: `TestVerificationFullFlow` ([verification_integration_test.go](../backend/internal/router/verification_integration_test.go)) |
| MRX-02: название, БИН/ИИН, данные, документы, заявитель | §07, с. 11 | частично | ИИН отдельно не поддержан; заявитель виден в истории: [MrxReviewView.tsx](../frontend/src/features/account/MrxReviewView.tsx) |
| MRX-03: одобрить, отказать с обоснованием, вернуть | §07, с. 11 | реализовано | `TestVerificationFullFlow`, `TestVerificationRejectAndReapply`, `TestDecisionRace` ([verification_integration_test.go](../backend/internal/router/verification_integration_test.go)) |
| MRX-04: реестр со статусом и датой решения | §07, с. 11 | частично | статус в списке, дата решения только в карточке: [MrxListView.tsx](../frontend/src/features/account/MrxListView.tsx) |
| MRX-05: неизменяемый журнал | §07, с. 11 | реализовано | `TestVerificationDatabaseGuards` ([verification_integration_test.go](../backend/internal/router/verification_integration_test.go)); [00008_verification.sql](../backend/migrations/00008_verification.sql) |
| MRX не меняет цены, товары, заказы, подписки, финансы | §07, с. 11 | частично | данные компании — 404: `TestVerificationPermissions` ([verification_integration_test.go](../backend/internal/router/verification_integration_test.go)); API изменения цен и заказов ещё нет, проверять нечего |
| Знак проверки — только статус, не гарантия | §07, с. 11 | реализовано (локально) | публичная отметка «Проверена» с пояснением, что это не гарантия товара и сделки: страница поставщика ([suppliers/[id]/page.tsx](../frontend/src/app/(public)/suppliers/[id]/page.tsx)), «Проверенный поставщик» в предложениях ([OffersList.tsx](../frontend/src/features/products/OffersList.tsx)) |
| Закрытые документы: антивирус, срок доступа | §03, с. 5; §17, с. 16 | частично | доступ по правам и проверка формата: `TestDocumentUploadRules`, `TestVerificationPermissions` ([verification_integration_test.go](../backend/internal/router/verification_integration_test.go)); антивируса и срока нет |

## Бизнес-правила BR

| Требование | Источник | Статус | Подтверждение |
|---|---|---|---|
| BR-01: новый пользователь видит РРЦ, опт закрыт | §14, с. 15 | реализовано (выложено 30.11.2026, 3.4) | `TestWholesaleAccess`, `TestPublicOfferLeaks` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)) |
| BR-02: одобрение открывает опт | §14, с. 15 | реализовано (выложено 30.11.2026, 3.4) | опт открывается после одобрения компании с направлением «Покупатель» и закрывается при потере проверки: `TestWholesaleAccess` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)) |
| BR-03: розница 50 000 ₸ не принимается | §14, с. 15 | не реализовано | в репозитории нет |
| BR-04: розница 50 001 ₸ принимается | §14, с. 15 | не реализовано | в репозитории нет |
| BR-05: два продавца — раздельные корзины | §14, с. 15 | не реализовано | в репозитории нет |
| BR-06: опт ниже минимума не принимается | §14, с. 15 | не реализовано | в репозитории нет |
| BR-07: 5 коробок по 12 = 60 штук | §14, с. 15 | частично | кратность и пример 5 × 12 = 60: `TestSaleRule` ([quantity_test.go](../backend/internal/quantity/quantity_test.go)); заказов нет |
| BR-08: одна карточка, 5 предложений | §14, с. 15 | требует проверки | тест на 3 предложения: `TestOffersForProduct` ([router_integration_test.go](../backend/internal/router/router_integration_test.go)); ограничения числа в запросе нет, теста на 5 нет |
| BR-09: снижение цены меняет порядок | §14, с. 15 | частично | порядок по цене при каждом запросе: [repository.go](../backend/internal/offers/repository.go); изменить цену и выбрать уровень нельзя |
| BR-10: SKU и GTIN — два обязательных поля | §14, с. 15 | реализовано | GTIN обязателен карточке, артикул — публикации: `TestPublicationConditions` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)) |
| BR-11: срок годности только для применимых категорий | §14, с. 15 | не реализовано | в репозитории нет |
| BR-12: признак НДС у предложения | §14, с. 15 | реализовано (выложено 30.11.2026, 3.4) | обязателен для публикации: `TestPublicationConditions`; показывается покупателю: `TestPublicOfferFields` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)) |
| BR-13: MRX меняет цену — 403 | §14, с. 15 | реализовано | `TestSellerOfferPermissions` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)) |
| BR-14: BD не видит чужой филиал | §14, с. 15 | не реализовано | в репозитории нет |
| BR-15: при заказе предупреждение и условия продавца | §14, с. 15 | не реализовано | в репозитории нет |

## ERP, CRM, WMS

| Требование | Источник | Статус | Подтверждение |
|---|---|---|---|
| GD: KPI, назначение директора, цели, отчёты | §08, с. 13 | не реализовано | в репозитории нет |
| BD: филиал | §08, с. 13 | не реализовано | в репозитории нет |
| ACC: счета, акты, дебиторка | §08, с. 13 | не реализовано | в репозитории нет |
| HR: кадры | §08, с. 13 | не реализовано | в репозитории нет |
| WH, AU: склад, инвентаризация | §09, с. 13 | не реализовано | в репозитории нет |
| SR, OP, SV: CRM | §10, с. 13 | не реализовано | в репозитории нет |
| LG, DR: логистика, QR | §11, с. 14 | не реализовано | в репозитории нет |
| PR: закупки | §11, с. 14 | не реализовано | в репозитории нет |
| CA: сотрудники, приглашения, роли, филиалы, безопасность | §08, с. 13 | не реализовано | роли CA нет; близкие функции `owner`: `TestMembershipAndActiveCompany` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)) |
| Смена роли в компании — запись в аудите | §08, с. 13 | частично | событие `company.member_role`: [repository.go](../backend/internal/companies/repository.go); автотеста на запись нет |

## Платформа

| Требование | Источник | Статус | Подтверждение |
|---|---|---|---|
| TS: тикеты, FAQ | §12, с. 14 | не реализовано | в репозитории нет |
| CC: лиды, onboarding | §12, с. 14 | не реализовано | в репозитории нет |
| SA: тарифы, подписки, состояние системы, модерация, аудит | §12, с. 14 | не реализовано | `admin` ≠ SA: пользователи, состав компаний (только чтение), выдача MRX и разрешений каталога ([admin](../backend/internal/admin/handler.go), [handler.go](../backend/internal/auth/handler.go)); тарифов, подписок, состояния системы и просмотра аудита нет; `TestAdminUsersAndGrants` ([admin_integration_test.go](../backend/internal/router/admin_integration_test.go)) |
| SA: усиленная MFA | §12, с. 14 | не реализовано | в репозитории нет |
| SA: все действия в журнале | §12, с. 14 | не реализовано | роли SA нет; у `admin` журналируются выдача и снятие прав, изменения категорий, брендов и карточек — тоже; просмотр списков не журналируется: [audit.go](../backend/internal/audit/audit.go) |
| Тарифы и подписки | §12, с. 14 | не реализовано | отложено: [A3](../docs/spec-deviations.md) |

## API и качество

| Требование | Источник | Статус | Подтверждение |
|---|---|---|---|
| Серверная валидация, структурированные ошибки | §15, с. 15 | реализовано | [app_error.go](../backend/internal/httpx/app_error.go); `TestInvalidParams` ([router_integration_test.go](../backend/internal/router/router_integration_test.go)), `TestCompanyDetails` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)) |
| Пагинация | §15, с. 15 | частично | `TestPagination` ([router_integration_test.go](../backend/internal/router/router_integration_test.go)); список пользователей администратора обрезан до 50: [repository.go](../backend/internal/auth/repository.go) |
| Ограничение частоты | §15, с. 15 | частично | вход, коды, загрузки, компании: [ratelimit.go](../backend/internal/ratelimit/ratelimit.go); `TestLoginBruteForce` ([accounts_integration_test.go](../backend/internal/router/accounts_integration_test.go)); каталог без лимита |
| Idempotency key для заказа | §15, с. 15 | не реализовано | в репозитории нет |
| Оптимистичная блокировка остатка и цены | §15, с. 15 | не реализовано | для цен и остатка нет; у решений MRX есть `submission_no` |
| Snapshot заказа | §17, с. 16 | не реализовано | в репозитории нет |
| Каталог отделён от предложений | §17, с. 16 | реализовано | [00005_offers.sql](../backend/migrations/00005_offers.sql); `TestDatabaseConstraints` ([router_integration_test.go](../backend/internal/router/router_integration_test.go)) |
| Unit, integration, e2e; проверка прав | §16, с. 16 | частично | unit и integration есть; e2e в репозитории нет: [ci.yml](../.github/workflows/ci.yml) |
| CI/CD, миграции | §16, с. 16 | реализовано | [ci.yml](../.github/workflows/ci.yml); `TestMigrationLock` ([router_integration_test.go](../backend/internal/router/router_integration_test.go)), `TestVerificationMigrationKeepsData` ([verification_integration_test.go](../backend/internal/router/verification_integration_test.go)) |
| Backup/restore | §16, с. 16 | требует проверки | копия в [deploy.sh](../deploy/bin/deploy.sh); восстановление описано в [deployment.md](../docs/deployment.md), в production не подтверждено репозиторием |
| README, API, deploy/runbook, руководство администратора | §16, с. 16 | частично | [README.md](../README.md), [deployment.md](../docs/deployment.md); формальной спецификации API и отдельного руководства нет |
| Пустые, ошибочные, загрузочные состояния экранов | §04, с. 5; §16, с. 16 | требует проверки | [QueryState.tsx](../frontend/src/features/account/QueryState.tsx); автотестов интерфейса нет |
| Казахский и русский | §04, с. 5 | реализовано | тип `Dictionary` требует одинаковых ключей: [types.ts](../frontend/src/lib/i18n/types.ts) |
| Архитектура для английского и китайского | §04, с. 5 | частично | словари отдельны, но поля БД и `pick` — только kk/ru: [index.ts](../frontend/src/lib/i18n/index.ts) |
| Android/iOS, Flutter | §01, с. 3; §16, с. 16 | частично | клиент Flutter на существующем API: [flutter/](../flutter/README.md), экраны и готовность — [implementation-plan.md](../flutter/docs/implementation-plan.md); Android-сборка проверена на телефоне с production API, iOS не собирался; корзины и заказов нет (этап 4); в магазины не опубликовано, ключа подписи нет; backend остаётся Go — [A1](../docs/spec-deviations.md) |
| Crash/error logging | §16, с. 16 | частично | журнал API и обработка паник: [logging.go](../backend/internal/middleware/logging.go); сбора ошибок интерфейса нет |
| Утверждённые макеты экранов, акт приёмки | §16, с. 16 | требует проверки | в репозитории отсутствуют; могут храниться вне его |

## Согласованные дополнения этапа 3

Источник — [decisions/supplier-stage-3.md](decisions/supplier-stage-3.md), связанное требование ТЗ указано для справки. В счётчик выше не входят.

| Решение | Связано с ТЗ | Статус | Подтверждение |
|---|---|---|---|
| S1.1 черновики непроверенной компании | SL-02 | реализовано (выложено 27.11.2026) | `TestPublicationConditions` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)) |
| S1.2 публикация только проверенным поставщиком | SL-02 | реализовано (выложено 27.11.2026; показ — выложено 30.11.2026, 3.4) | `TestPublicationConditions` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)); показ — `public_offers` ([00013](../backend/migrations/00013_public_offers.sql)) |
| S1.3, C8 снятие верификации исключает из каталога, возврат после одобрения | — | реализовано (выложено 30.11.2026, 3.4) | показ вычисляется представлением `public_offers` ([00013](../backend/migrations/00013_public_offers.sql)), выбор владельца не меняется; скрытые не возвращаются: `TestPublicOfferConditions`, `TestReverificationRestoresPublished` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)) |
| S1.4 история заказов сохраняется | — | не реализовано | заказов в репозитории нет |
| S2, N2 управляет только владелец, сотрудник смотрит; назначаемое право — позже | SL-02 | реализовано (выложено 27.11.2026) | `TestSellerOfferPermissions` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)); назначаемого права нет |
| S3, C1, C2, R2–R5 заявки на карточки, GTIN в заявке, `catalog.moderate` | MP-02 | реализовано (выложено 27.11.2026) | [catalog](../backend/internal/catalog/repository.go); `TestCatalogRequestFullFlow`, `TestCatalogPermissionGrant`, `TestModeratorConflictOfInterest` ([catalog_integration_test.go](../backend/internal/router/catalog_integration_test.go)) |
| R6, R11, N3 правка и блокировка карточек | MP-02 | реализовано (локально) | правка с причиной и журналом, косметическая при предложениях, запрет смены единицы, GTIN, категории, бренда и чисел в названии, блокировка с причиной, конфликт интересов: [cards](../backend/internal/cards/repository.go), триггер `products_linked_guard` ([00011](../backend/migrations/00011_admin_catalog.sql)); `TestCardAdministration` ([admin_integration_test.go](../backend/internal/router/admin_integration_test.go)). Блокировка снимает показ предложений, разблокировка возвращает его только опубликованным: `TestPublicOfferConditions` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)) |
| Доп. (задача 28.11.2026) категории в интерфейсе, право `catalog.categories` | MP-02 | реализовано (локально) | дерево, создание, переименование, порядок, перенос без циклов, удаление только неиспользуемой: [categories](../backend/internal/categories/repository.go); `TestCategoryManagement`, `TestCategoryConcurrentMovesCannotFormACycle` |
| Доп. (задача 28.11.2026) справочник брендов, право `catalog.brands` | §06, поле 05 | реализовано (локально) | старые тексты не объединяются автоматически, привязка явная: [brands](../backend/internal/brands/repository.go); `TestBrandDirectory`, `TestApprovalLinksAnExistingBrand`. Публичный фильтр по бренду (MP-02) — нет |
| Доп. (задача 05.12.2026) импорт брендов DIDAR | — | реализовано (локально, стенд) | только названия, пробный прогон, карта старых id, журнал, откат по журналу, выключатель `LEGACY_IMPORT_ENABLED`: [legacyimport](../backend/internal/legacyimport/service.go), [00014](../backend/migrations/00014_legacy_import.sql); `TestDIDARBrandsImport` ([legacyimport_integration_test.go](../backend/internal/router/legacyimport_integration_test.go)); [docs/migration/didar.md](migration/didar.md). Рабочие данные DIDAR не переносились |
| Доп. (задача 11.12.2026) карточка бренда по образцу DIDAR (A9) | §06, поле 05 | реализовано (локально) | категория, страна, дистрибьютор, альтернативные названия, сертификаты, статус, логотип JPG/PNG/WebP ≤ 3 МБ с проверкой по содержимому; скрытый бренд не публичен: [brands](../backend/internal/brands/repository.go), [logo.go](../backend/internal/brands/logo.go), [00015](../backend/migrations/00015_brand_details.sql); `TestBrandAdministration`, `TestHiddenBrandIsNotPublic`, `TestImportedBrandEditing` ([brand_admin_integration_test.go](../backend/internal/router/brand_admin_integration_test.go)), `TestDetectLogo`; [didar-brand-admin.md](migration/didar-brand-admin.md). Данные DIDAR этих полей не переносились |
| Доп. (задача 17.12.2026) страница «Каталог» (A10) | — | частично (локально) | блок брендов с логотипами, поиск и иконки категорий, фильтры цены, бренда, поставщика, наличия, штрихкод и QR со сканера, вкладки «Новинки» и «ТОП»: [features/catalog](../frontend/src/features/catalog/CatalogView.tsx), [products](../backend/internal/products/repository.go), [brands](../backend/internal/brands/repository.go). Не реализовано, данных нет: фото, рейтинг и отзывы, избранное, корзина, скидки, популярные; камера — вторым шагом |
| Доп. (задача 17.12.2026) страницы «Акции» и «Доставка» (A11) | §01, с. 3 | частично (локально) | только интерфейс: [/promotions](../frontend/src/app/(public)/promotions/page.tsx) — вкладки типов с пустым состоянием, размещение рекламы отключено; [/delivery](../frontend/src/app/(public)/delivery/page.tsx) — информация. Модуля акций, заявок на доставку и API нет. «Категории» и «Бренды» — в меню «Каталог»; «ИИ-помощник» — «Скоро» |
| Доп. (задача 17.12.2026) главная страница (A12) | — | частично (локально, ждёт приёмки) | [page.tsx](../frontend/src/app/(public)/page.tsx), [features/home](../frontend/src/features/home): слайдер, 5 разделов, показатели из API, баннеры, «Почему QURYLYS B2B?»; поиск в шапке с подсказками, штрихкодом и QR (ввод или сканер, без камеры): [SearchForm.tsx](../frontend/src/components/layout/SearchForm.tsx); `/register?role=buyer\|supplier` выбирает роль в форме; [/assistant](../frontend/src/app/(public)/assistant/page.tsx) — «Скоро». Не реализованы: ИИ, выбор города, уведомления, избранное, корзина |
| Доп. (задача 18.12.2026) страница «Поставщики» (A13) | — | частично (локально, ждёт приёмки) | API: [suppliers](../backend/internal/suppliers/repository.go) (`/suppliers`, `/suppliers/filters`), тест `TestPublicSupplierFilters`; страница: [features/suppliers](../frontend/src/features/suppliers) — фильтры по категории, региону и городу, поиск, сортировка, плитка и список; «Посмотреть товары» ведёт в каталог с фильтром поставщика. Не реализованы: тип компании, ТОП, рейтинг, минимальная сумма заказа, логотипы компаний |
| Доп. (задача 11.12.2026) регистрация бизнес-аккаунта по макетам ru/kz | §01, с. 3 | реализовано (локально, стенд) | `/register`: одна страница (компания, контакт, документы, два согласия), пароль у гостя, аккаунт и заявка — после кода; БИН/ИИН с контрольной цифрой, форма ИП/ТОО и НДС — ключевые, ОКЭД и налоговый режим — справочники (официальные файлы в [deploy/references](../deploy/references/README.md): ОКЭД НК РК 03-2019 от 01.07.2026 и режимы по ст. 715–716 НК РК 2026; на production не загружены; перечень режимов ждёт подтверждения; загрузка `admin load-references`, [references](../backend/internal/references/references.go), `TestReferenceLoading`), документы до 10 МБ с проверкой на сервере, согласия с версией в `user_consents` (тексты политики и соглашения не утверждены, ссылки — `frontend/src/lib/legal.ts`), документ руководителя обязателен в форме, сервер требует только справку (решение по ИП/ТОО не принято, `verification.requiredDocuments`): [00016](../backend/migrations/00016_company_registration.sql), [companies](../backend/internal/companies/service.go), [BusinessRegistration.tsx](../frontend/src/features/registration/BusinessRegistration.tsx); `TestBusinessRegistration`, `TestRegistrationCompatibility`, `TestNewKeyDetails` ([registration_integration_test.go](../backend/internal/router/registration_integration_test.go)), `TestBINChecksum`, [registration.test.ts](../frontend/src/lib/registration.test.ts); [company-registration.md](registration/company-registration.md) |
| Доп. (задача 12.12.2026) область, район и населённый пункт по КАТО в регистрации | §01, с. 3 | реализовано (выложено, образ 649a15d; справочник загружен на production 12.12.2026, 15 585 записей) | официальный КАТО НК РК 11-2025 (stat.gov.kz, 17.11.2026) в [deploy/references](../deploy/references/README.md), загрузка `admin load-references -list kato`; три связанных поля вместо текстового города, сервер проверяет связь кодов и пишет `city` из справочника; старые компании, Flutter и публичная карточка — с текстовым городом: [00017](../backend/migrations/00017_kato_locations.sql), [locations](../backend/internal/locations/repository.go); `TestLocationChoice`, `TestLocationCompatibility`, `TestParseOfficialKATO`; [locations.md](registration/locations.md) |
| Доп. (задача 12.12.2026) обязательное коммерческое наименование при регистрации | §01, с. 3 | реализовано (локально, стенд) | `*` в форме ru/kz, ошибка у поля на языке формы; сервер требует непустое значение после обрезки только в бизнес-регистрации (с `consents`), старые компании, заявки и Flutter не затронуты; значение видно в карточке заявки MRX: [companies/service.go](../backend/internal/companies/service.go), [registration.ts](../frontend/src/lib/registration.ts); `TestBusinessRegistration`, `TestRegistrationCompatibility`, [registration.test.ts](../frontend/src/lib/registration.test.ts); [company-registration.md](registration/company-registration.md) |
| Доп. (задача 12.12.2026) разрешённые бренды поставщика | — | реализовано (локально, стенд) | MRX в карточке заявки поставщика ищет бренды справочника и разрешает выбранные (`company_brands`, аудит `verification.brands_allowed`, без дублей), отдельно от решения по заявке; поставщик выбирает в заявке на карточку только разрешённые бренды (веб и Flutter), сервер проверяет и при прямом запросе (`brand_not_allowed`), старые заявки сохраняют бренд; видимость бренда в каталоге не меняется: [00018](../backend/migrations/00018_company_brands.sql), [verification](../backend/internal/verification/repository.go), [catalog](../backend/internal/catalog/repository.go); `TestCompanyBrandPermissions`; [company-brands.md](registration/company-brands.md) |
| Доп. (задача 12.12.2026) вход с кодом роли по образцу DIDAR | §03, с. 5 | реализовано (локально, стенд) | необязательное поле «Код роли / Рөл коды» на `/login`; код — `system_roles.code` (MP, SL, MRX), проверяется по уже назначенной роли и компании, прав не даёт, коды DIDAR не принимаются; сессия открывается в компании роли, кабинет по роли; коды видны в `/me` и на «Обзоре»; Flutter и вход без кода не изменились: [auth/service.go](../backend/internal/auth/service.go), [LoginForm.tsx](../frontend/src/features/auth/LoginForm.tsx); `TestLoginRoleCode`, `TestLoginRoleCodePicksRecentCompany` ([rolecode_integration_test.go](../backend/internal/router/rolecode_integration_test.go)); [didar-login.md](migration/didar-login.md) |
| Доп. (задача 28.11.2026) пользователи, сотрудники платформы и компаний в администрировании | §12, с. 14 | реализовано (локально) | список с фильтрами, карточка пользователя без секретов, состав компании без контактов: [admin](../backend/internal/admin/repository.go); `TestAdminUsersAndGrants`, `TestAdminCompanyStaff`, `TestAdminSectionsNeedTheirOwnPermission` |
| S3.6 централизованные наборы характеристик | MP-02 | не реализовано | характеристики — JSON карточки: [00004_products.sql](../backend/migrations/00004_products.sql) |
| S4, C3, R1 артикул каталога, `seller_sku`, подтверждённый GTIN, поиск | BR-10 | реализовано (выложено 30.11.2026, 3.4) | `TestSellerOfferDuplicates` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)), `TestCatalogNumbers` ([catalog_integration_test.go](../backend/internal/router/catalog_integration_test.go)); поиск, скрытый `seller_sku` не находится и не меняет `total`: `TestPublicOfferSearchSortAndAssortment`, `TestPublicOfferLeaks` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)) |
| S5, C6, C7, R8–R10, N4, N6 конечная цена, НДС, уровни, остаток, упаковка и кратность | SL-04; BR-06, BR-07, BR-12 | реализовано (выложено 27.11.2026; сравнение — выложено 30.11.2026, 3.4) | `TestSellerOfferValidation`, `TestMoneyRuleInSQL` ([selleroffers_integration_test.go](../backend/internal/router/selleroffers_integration_test.go)); сравнение на одном уровне за базовую единицу, упаковка отдельно: `TestPublicOfferFields`, [offers.test.ts](../frontend/src/lib/offers.test.ts); заказов нет |
| C4 старые карточки помечены, отчёт, настоящие предложения только с GTIN | BR-10 | реализовано (выложено 30.11.2026, 3.4) | `needs_review` и `admin catalog-report`: `TestCatalogReport` ([catalog_integration_test.go](../backend/internal/router/catalog_integration_test.go)); показ требует проверенной карточки с GTIN: `TestPublicOfferConditions` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)); GTIN старой карточки — только с источником: `TestLegacyCardGetsGTINOnlyFromASource` |
| C5, R7 демо вне реальных цен и заказов | — | реализовано (выложено 30.11.2026, 3.4) | смешать демо и настоящее нельзя: `TestSellerOfferDatabaseGuards`; цена «от», число и сортировка — только настоящие, демо — `demo_min_price` с подписью «Демонстрационная цена»: `TestMinPriceRule`, `TestSortByPrice` ([router_integration_test.go](../backend/internal/router/router_integration_test.go)); заказов нет |
| C9 доставка не входит в цену, это показано покупателю | §01 | реализовано (выложено 30.11.2026, 3.4) | продавцу: [OfferForm.tsx](../frontend/src/features/seller-offers/OfferForm.tsx); покупателю — на странице товара: [OffersList.tsx](../frontend/src/features/products/OffersList.tsx) |
| C10 снятие направления при наличии предложений | — | реализовано (выложено 30.11.2026, 3.4) | снятие разрешено, предложения сохраняются, опубликованные становятся скрытыми (журнал и триггер `companies_supplier_removed`); повторное включение и проверка не публикуют: `TestSupplierDirectionRemoved` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)) |
| N1, N7 опт проверенной компании-покупателю | MP-08, BR-02 | реализовано (выложено 30.11.2026, 3.4) | `GET /companies/:id/prices`: членство, выбранная компания, активна, «Покупатель», действующая проверка — на каждый запрос, `no-store`; в публичных ответах, HTML и SSR опта нет: `TestWholesaleAccess`, `TestPublicOfferLeaks` ([public_offers_integration_test.go](../backend/internal/router/public_offers_integration_test.go)) |
| N5 фото и документы товара | §06, поля 06 и 21 | не реализовано | решение не принято: [stage-3-product-files.md](plans/stage-3-product-files.md) |

При изменении поведения обновляйте строку, ссылку на код или тест и ревизию.
