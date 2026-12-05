# Перенос из QURYLYS B2B PRO (DIDAR)

Состояние на 05.12.2026. Источник — копия проекта DIDAR (`~/my-projects/DIDAR/Muhtar ағаға/marketplace`, не git-репозиторий: целевого коммита нет, файлы только читались). Цель — QURYLYS, ветка `feature/didar-brands` поверх `main` `9e848ee`.

Рабочие данные DIDAR не использовались (разрешения нет). На стенде — синтетический набор, все названия с префиксом «ТЕСТ».

## 1. Аудит

| | DIDAR | QURYLYS |
|---|---|---|
| Код | Node.js/Express + JWT, `pg`; FastAPI `machine.py` (psycopg2); Capacitor Android | Go/Gin, Next.js, Flutter |
| БД | PostgreSQL 18; деньги `NUMERIC(18,2)` в тенге | PostgreSQL 17 локально, 16 на production; деньги — целые тиыны (`docs/money.md`) |
| Миграции | `migrations/001–019`; базовых таблиц (`auth_credentials`, `companies`, `products`, `orders`) в репозитории нет | Goose `00001–00014` |
| Тесты | `node --test`: 146, прошло 143, 1 упал, 1 отменён, 1 пропущен (без БД) | `go test ./...` на PG17 и PG16 — все пакеты прошли |
| Переменные окружения (только имена) | `PORT`, `NODE_ENV`, `JWT_SECRET`, `JWT_EXPIRES_IN`, `DATABASE_URL` (два значения), `DATABASE_SSL`, `MASTER_ADMIN_CODE`, `MASTER_ADMIN_PASS`, `BOOTSTRAP_ADMIN_CODE`, `BOOTSTRAP_ADMIN_PASSWORD`, `BOOTSTRAP_ADMIN_COMPANY`, `COMPANY_NAME`, `COMPANY_BIN`, `COMPANY_ADDRESS`, `TAX_VAT_PERCENT`, `MIGRATION_DATABASE_URL`, `MIGRATION_TARGET_DATABASE` | `internal/config`; для импорта — `LEGACY_IMPORT_ENABLED` |

Данные DIDAR: каталог `base/` (и `base.zip`) — горячая копия `data/` с Windows без `global/`, `pg_wal/`, `pg_xact/`. PostgreSQL 18 на ней не запускается. Оригинал не менялся (манифест SHA-256, 1582 файла), разбор шёл по копии через `pg_filedump`. Непустые таблицы: `geo_units` (376 страниц), `product_brands` (7 страниц, около 131 строки), `warehouse_cells` (1 страница); остальные 57 таблиц пусты. Без `pg_xact` нельзя надёжно отличить удалённые строки, поэтому эти цифры — оценка, а не выгрузка.

## 2. Модули DIDAR → QURYLYS

| Модуль | DIDAR (файлы, API, таблицы) | QURYLYS | Действие | Данные | Проверено | Зависимости и риски | Порядок |
|---|---|---|---|---|---|---|---|
| Бренды | `routes/adminBrands.js`, `moderation.js` (`/brands`); `product_brands` (009, 013, 015) | `internal/brands`, решение A3 | **пилот: перенос названий** | около 131 строки | импорт — запуском на стенде | логотипы, страна, дистрибьютор, сертификаты, псевдонимы — решения нет | 1 |
| Каталог, категории, единицы | `products.js`, 006, 009, 011; `categories`, `products` | `internal/products`, `cards`, `catalog`, `categories` | сопоставлять, не переносить автоматически | таблицы пусты | по коду | карточка создаётся только одобрением/модератором (R6, N3) | 2 |
| Поставщики, предложения | `suppliers.js`, `b2b.js`, 014, 016 | `internal/offers`, `selleroffers`, `suppliers` | только после решения по деньгам и проверке компаний | пусто | по коду | `NUMERIC` → тиыны; реквизиты оплаты — персональные данные | 3 |
| RFQ | `rfq.js`, 019 (файлы `bytea` ≤ 2 МБ) | нет | не переносить без решения | пусто | по коду | в ТЗ и решениях нет | — |
| Склад | `warehouse_inventory`, `warehouse_cells`, `accounting.js` | нет | требует решения | `warehouse_cells` — 1 страница | по коду | вне границ этапа 3 | — |
| Логистика | `orders.js` (рейсы, водители), `machine.py /api/dispatch` | нет; платформа не организует доставку (§01) | не переносить | пусто | по коду | противоречит §01 | — |
| CRM | `crm.js`, 018 | нет | требует решения | пусто | по коду | персональные данные | — |
| POS/касса | `pos.js`, 017, `daily_z_reports` | нет | не переносить | пусто | по коду | платформа не принимает оплату (§01) | — |
| Аналитика | `director.js /overview`, `machine.py /api/forecast`, `/api/audit` | нет | после заказов | пусто | по коду | FastAPI, psycopg2 | — |
| Прочее | `auth.js`, `companies.js`, `support.js`, `commands.js`, `geo_units` | `internal/auth`, `companies`, `verification` | учётки не переносить (пароли, токены, права) | `geo_units` — 376 страниц | по коду | справочник адресов — отдельное решение | — |

Почему бренды: данные есть, сущность в QURYLYS уже есть и правила для неё приняты (A3), зависимостей нет. RFQ отклонён: нет в ТЗ и решениях, данных ноль, открыты вопросы денег и файлов.

## 3. Соответствие полей (бренды)

| DIDAR `product_brands` | QURYLYS `brands` | Правило |
|---|---|---|
| `id SERIAL` | `id BIGINT` (новый) | старый → новый в `import_id_map` (`source=didar, entity=brands`) |
| `name VARCHAR(150)`, уникален `lower(name)` | `name`, ≤ 100 символов, уникален `lower(name)` | `brands.Normalize` (сжатие пробелов); пусто, > 100 символов, управляющие символы — отклоняется |
| `is_active` (по умолчанию `false`) | — | неактивные пропускаются; `-include-inactive` — только по решению |
| `country`, `official_distributor`, `certificate_types`, `category`, `aliases`, `logo_url`, `logo_data`, `logo_mime_type` | — | не переносятся (A3, логотипы — после N5) |
| `created_at`, `updated_at` (`timestamptz`) | `created_at` | не переносится: время импорта |

Совпадения: только точное совпадение после нормализации и `lower()` (тот же ключ, что у уникального индекса). Похожие тексты не объединяются. Одно имя дважды во входе, изменённое в источнике имя, удалённая цель — в список спорных, не применяются.

## 4. Импорт

Модуль `internal/legacyimport`, команда `admin` (без HTTP-маршрутов), журнал — миграция `00014` (только новые таблицы; приложение их не читает).

```bash
# выгрузка из DIDAR (именно SELECT: COPY в текстовом формате удваивает «\» и портит JSON)
psql -XAt -c "SELECT json_build_object('id', id, 'name', name, 'is_active', is_active) FROM product_brands ORDER BY id" > brands.jsonl

admin import-brands -file brands.jsonl                        # пробный прогон: решения в откатываемой транзакции, в журнал — только итоги
LEGACY_IMPORT_ENABLED=true admin import-brands -file brands.jsonl -apply
admin import-report -batch N
admin import-rollback -batch N                                # пробный откат
LEGACY_IMPORT_ENABLED=true admin import-rollback -batch N -apply
```

Каждый запуск — строка в `import_batches` (режим, SHA-256 входа, счётчики), исход каждой строки — `import_row_results`. В `audit_events` — только счётчики, без названий. Пароли, токены, роли и права не переносятся: импортируются только названия брендов.

## 5. Пилот на стенде (05.12.2026)

Стенд: `didar-src-pg18` (PostgreSQL 18, 127.0.0.1:55480) — схема `product_brands` из 009/013/015 и 10 синтетических строк; `qurylys-didar-pg16` (PostgreSQL 16.16, 127.0.0.1:55442, база `qurylys_stand`, libc `C.UTF-8`, как на production). Старый образ — production `8e7e5b2` (`13e4d51a0561`, метка схемы 13); новый — сборка `def347b` (метка схемы 14).

Входной набор (SHA-256 `bda2c709…`): 10 строк, 9 активных; в QURYLYS заранее «ТЕСТ Бета» и «ТЕСТ Цель».

| Запуск | Прочитано | Добавлено | Обновлено | Сопоставлено | Пропущено | Отклонено | Спорно |
|---|---|---|---|---|---|---|---|
| `-apply` при выключенном модуле | отказ, записей нет | | | | | | |
| пробный (batch 4) | 10 | 4 | 0 | 1 | 1 | 3 | 1 |
| применение (5) | 10 | 4 | 0 | 1 | 1 | 3 | 1 |
| повтор (6) | 10 | 0 | 0 | 0 | 6 | 3 | 1 |

Причины: отклонены `5` — `name_too_long`, `8` — `name_empty`, `10` — `name_invalid` (управляющий символ); пропущен `4` — `inactive_in_source`; спорный `3` — `duplicate_name_in_input:line:2` («тест бета» и «ТЕСТ  Бета »); сопоставлен `2` → существующий «ТЕСТ Бета». После повтора: 6 брендов, 6 уникальных имён, 5 связей в карте.

Номера партий и брендов идут с пропусками: пробный прогон вставляет строки в откатываемой транзакции, а значения identity при откате не возвращаются. Это ожидаемо.

## 6. Отключение, откат, повторное включение

Опорная точка: коммит `9e848ee` (`main`), образы production `ghcr.io/…/qurylys-backend` `13e4d51a0561` и `qurylys-frontend` `3423510b8e6b` (`8e7e5b2`), схема 13. Бэкап `pg_dump -Fc` стенда на схеме 13 восстановлен в отдельную базу: версия схемы, число брендов, карточек, предложений, компаний, категорий и контрольная сумма брендов совпали.

| Сценарий | Результат на стенде |
|---|---|
| Выключение модуля (`LEGACY_IMPORT_ENABLED` не задан) | импорт и откат отказывают, API работает: `health`, `brands`, `products` — 200, ошибок в журнале нет |
| Старая версия `8e7e5b2` на схеме 14 с импортированными данными | `health`, `brands`, `products` — 200; старый `migrate up` — «no pending migrations» |
| Изменения после импорта | бренд «ТЕСТ Альфа» привязан к тестовой карточке; «ТЕСТ Дельта» переименован |
| Откат партии 5 по журналу (пробный, затем применение) | прочитано 5: удалено 2, сохранено 2 (`linked_to_1_cards`, `changed_after_import`), отвязано 1 (`matched_existing_brand` — существовавший бренд не удаляется) |
| Повторное включение, `migrate up`, импорт | «no pending migrations»; добавлено 2, сопоставлено 1, пропущено 3 (`already_imported` у сохранённых); повтор — 0 добавлено; дублей нет |
| Откат кода | `git revert --no-commit def347b 5dbfedb` во временной рабочей копии: дерево совпадает с `9e848ee`, сборка проходит; история не переписывается |
| Полное восстановление бэкапа схемы 13 | теряются бренды импорта **и** всё, что сделано после: тестовая карточка, переименование бренда, журнал. Поэтому откат данных — через журнал, а полное восстановление — только если после импорта на production ничего не менялось или эти изменения сохранены отдельно |

Таблицы журнала после отката кода остаются (миграция только добавляет таблицы, старое приложение их не читает). `migrate down` до 13 удаляет журнал — выполнять только после отката партий, иначе пропадёт карта старых id.

## 7. Отчёты

| Отчёт DIDAR | Формула и источник | Роль | QURYLYS | Сверка |
|---|---|---|---|---|
| `GET /api/moderation/brands` | бренды `LEFT JOIN products`: `product_count`, `published_product_count` (`moderation_status = 'APPROVED'`), `ORDER BY is_active, name LIMIT 500` | `ADMIN` | `GET /admin/brands` (все бренды, число карточек), `GET /brands` (только бренды публичных карточек) | только по данным: 10 строк источника = 4 + 1 + 1 + 1 + 3; число карточек не сравнимо — товары не переносились. Сам маршрут DIDAR не запускается (нет таблицы `products`): **паритет не подтверждён** |
| `GET /api/moderation/summary` | число товаров по `moderation_status` | `ADMIN` | нет (заявки — `internal/catalog`) | не запускался |
| `GET /api/director/overview` | заказы без `CANCELLED`: количество и `SUM(total_amount)`; остаток к оплате; оплаты `BANK_CONFIRMED`/`CASH_REPORTED`; период по `created_at` `[от, до + 1 день)` без явного часового пояса | `DIRECTOR` | нет: заказов и оплат в QURYLYS нет | невозможна |
| `GET /api/accounting/inventory-movements` | движения склада | `DBMS_MGMT` | нет | невозможна |
| POS, `daily_z_reports` | смены, Z-отчёты | `POS` | нет (§01) | невозможна |
| CRM (`/api/crm`) | рабочее место продавца | `ADMIN`, `DIRECTOR`, `DA_SELLER` | нет | невозможна |
| `machine.py`: `/api/forecast`, `/api/audit`, `/api/pricing/anti-dumping`, `/api/dispatch` | Python/FastAPI, psycopg2 | — | нет | невозможна |

Отчёты DIDAR по заказам считают суммы в `NUMERIC(18,2)` тенге, QURYLYS хранит тиыны; при будущем переносе — умножение на 100 без округления, иначе строка отклоняется. Границы периода DIDAR берёт по серверному часовому поясу — для сверки нужен явный `Asia/Almaty`.

## 8. Что нужно для следующих шагов

1. Полный остановленный каталог `data/` PostgreSQL 18 с Windows или `pg_dump` из PostgreSQL 18 — сейчас реальные данные не читаются.
2. Базовая схема DIDAR (`auth_credentials`, `companies`, `products`, `orders`) — в репозитории её нет.
3. Разрешение на использование рабочих данных на стенде.
4. Решения: неактивные бренды; поля бренда сверх названия (страна, дистрибьютор, сертификаты, псевдонимы, логотипы); спорные строки; `geo_units`, склад, RFQ.
5. Какой домен считать целевым: в задаче `qurylys.kz` (195.210.46.115), production QURYLYS — `qurylys-b2b.kz` (83.141.104.203).
