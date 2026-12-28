# Полный сравнительный аудит KASPIGOODS и QURYLYS Catalog 2.0

27.12.2026. Только анализ и план: код, базы данных, production, VPS и DIDAR не менялись; commit, push, merge и deploy не выполнялись. KASPIGOODS изучен только чтением.

- **KASPIGOODS:** `~/my-projects/KASPIGOODS`, ветка `stage06-admin-authentication`, коммит 5f77d0f; production-образ 302ec54 — merge того же коммита (merge PR #2). Рабочая копия чистая (`git status` — 0 изменений). Прочитано: 19 миграций, `internal/*` (catalog, classifier, productimport, handler, adminauth, translate), админка `frontend/src/app/admin/**` и `components/*`, документация `docs/*`, 101 тест.
- **QURYLYS:** worktree `QURYLYS-catalog-v2`, ветка `feature/catalog-v2` c21a0c6 (PR #50), схема 27.
- **Основа:** предыдущий аудит [audit.md](audit.md) от 25.12.2026. Он сравнивал ядро характеристик и предварительно принят. По нему выполнены этапы 1–10 Catalog 2.0. Этот документ его не повторяет: он охватывает всё управление товарами и импорт и показывает, что осталось после Catalog 2.0.

## 0. Главное

1. **Ядро характеристик KASPIGOODS уже перенесено в QURYLYS в адаптированном виде.** Справочник единиц с пересчётом в базовую (`measure_units`, `value_base`), `multi_enum`, связь значения с опцией на уровне БД (`product_attribute_options`), `max_length`, фильтры `f.`/`b.`/`min.`/`max.`/`u.` и фасеты, поиск по `searchable`, наследование при составлении шаблона (`bases/`). В QURYLYS есть и то, чего нет в KASPIGOODS: версии шаблонов, условный показ полей (`show_if`), единицы продажи и виды упаковки по категории, подтверждённый GTIN и исключения T1, модерация заявок, защита карточек с предложениями (N3).
2. **Главное, чего в QURYLYS нет, — массовая загрузка товаров.** В KASPIGOODS есть импорт Excel: разбор файла, сопоставление столбцов, dry-run, подтверждение, отчёт, очередь ручной проверки, защита правок редактора. Есть и сопоставление групп поставщика с категориями. В QURYLYS импортируются только бренды DIDAR (`legacyimport`), а «Excel / CSV импорт» в кабинете поставщика помечен «Скоро». Именно поэтому на production 1 настоящая карточка, а в KASPIGOODS — 253 загруженных товара.
3. **Второй пробел — управление справочником характеристик из интерфейса.** В KASPIGOODS характеристики, значения, группы, единицы и привязки к категориям редактируются в админке. В QURYLYS это JSON-файлы и команда `admin import-templates`. Интерфейс шаблонов (T2) и разрешение `catalog.templates` (T3) запланированы в [catalog-templates.md](../../decisions/catalog-templates.md), этап 3, но не сделаны.
4. **Импорт KASPIGOODS не заполняет характеристики.** Он переносит название, описание, коды, штрихкоды, цену и ссылку на фото. Товары, загруженные так в QURYLYS, не пройдут обязательные поля шаблона и проверку GTIN. В QURYLYS их нужно загружать как черновики заявок, а не как готовые карточки (раздел 5).
5. **Использование товаров DIDAR сейчас запрещено** («Не использовать DIDAR», «Товары DIDAR не используются»). Перенос 253 товаров из KASPIGOODS возможен только по вашему отдельному решению. Сам механизм импорта от этого не зависит.

## 1. KASPIGOODS: управление товарами по исходному коду

### 1.1 Таблицы каталога (миграции 00003–00018)

| Область | Таблицы | Важное |
|---|---|---|
| Категории | `categories`, `category_translations`, `category_closure`, `category_external_mappings` | `level`, `is_leaf`, `is_system`, `placement_status` (unplaced/proposed/confirmed); closure ведут триггеры; класс данных — представление `category_data_classes` (real/unconfirmed/demo/system) |
| Характеристики | `attributes`, `attribute_translations`, `attribute_groups`, `attribute_group_translations`, `category_attributes`, `attribute_options`, `attribute_option_translations` | типы string/integer/decimal/boolean/enum/multi_enum/date/range; `options_policy` (closed/recommended/open) хранится, при сохранении значений не применяется; флаги привязки: required, filterable, searchable, comparable, variant, multiple, `validation_rules`, `applies_to_descendants`, `is_excluded`; опция может принадлежать категории |
| Наследование | представления `category_effective_attributes`, `product_effective_attributes` | действует во время работы: правка предка сразу меняет всех потомков |
| Единицы | `units` (величина, базовая), `unit_conversions` (factor, offset), функция `unit_convert()` | 35 единиц в `seeds/reference/01_units.sql` |
| Бренды и производители | `brands`, `brand_translations`, `brand_categories`, `manufacturers`, `countries` | производитель — отдельный справочник (на production 0 строк) |
| Товар | `products` (draft/pending_review/published/archived/blocked, `version` для оптимистической блокировки, `extra_attributes`), `product_translations` (ru/kk/en, метод и статус проверки перевода), `product_categories` (дополнительные категории) | публикацию проверяет БД: `validate_product()` + отложенный триггер `products_publish_validate` |
| Варианты | `product_variants` (вариант по умолчанию обязателен), `variant_attribute_values`, `variant_key` | оси вариантов — характеристики с `is_variant` |
| Значения | `product_attribute_values` (колонка на каждый тип, составные FK, CHECK соответствия типу) | правила категории, типа, единицы, опции, кратности проверяют триггеры на уровне оператора |
| Идентификаторы | `product_barcodes` (EAN13/8, UPC-A/E, GTIN14, ISBN13, OTHER; вычисляемые `gtin14` и `check_digit_valid`, GTIN уникален), `product_identifiers` (mpn, supplier_sku, kaspi_product_code, external_code, isbn, other; с областью `scope`) | подтверждения источника GTIN нет |
| Медиа и прочее | `product_media` (ссылка или ключ хранилища, лицензия, `rights_confirmed`), `product_documents`, `product_relations` | документы и связи — только структура, интерфейса нет |
| Поиск | `product_search_documents` + `refresh_product_search_document()` | пересобирается вызовом из Go |
| Внешние классификаторы | `external_categories`, `external_attributes`, `external_attribute_bindings`, `external_attribute_values`, `attribute_external_mappings`, синонимы (`category_synonyms`, `attribute_synonyms`, `attribute_option_synonyms`) | сопоставление: точный код, название, нормализация, основы слов, триграммы; предложение → подтверждение оператором |
| Импорт | `import_jobs`, `import_batches`, `raw_import_records`, `import_errors`, `sync_checkpoints`, `external_identifiers`, `source_volume_snapshots`, `product_source_records`, `supplier_purchase_terms`, `product_import_reviews`, `catalog_audit_logs` | ключ повторного импорта — источник + внешний ID; сырой payload с sha256 |
| Торговля | `sellers`, `seller_products` (сопоставление SKU продавца с товаром: gtin / brand_mpn / source_code / manual), `offers`, `offer_prices` (по городам), `price_history`, `warehouses`, `stock_items`, `offer_delivery` | деньги — `NUMERIC(14,2)` |

Всего 66 объявлений `CREATE TABLE` (из них 2 — партиции по умолчанию) и 3 таблицы синонимов, которые создаются в цикле.

### 1.2 Форма товара в админке (`frontend/src/components/product-editor.tsx`)

| Вкладка | Когда видна | Что можно делать |
|---|---|---|
| Общая информация | всегда | название ru (обязательно), kk, en; основная категория; бренд, производитель, страна; модель, MPN, SKU, slug; статус; источник; краткое описание и описание ru |
| Категории | всегда | основная и дополнительные категории; набор характеристик — объединение их наборов с наследованием |
| Характеристики (N) | всегда, после выбора категории | динамическая форма `attribute-values.tsx`: группы, обязательные сверху, счётчик «заполнено / обязательных», единица с выбором другой единицы той же величины, подсказка правил, предупреждение о значениях, которые пропадут при смене категории |
| Изображения | после первого сохранения | **только просмотр**: медиа приходят импортом |
| Варианты | после первого сохранения | **только просмотр** осей и ключей |
| Идентификаторы | после первого сохранения | **только просмотр** штрихкодов и кодов, с проверкой контрольной цифры |
| Продавцы и цены | после первого сохранения | **только просмотр** предложений и цен |
| Источники данных | после первого сохранения | **только просмотр**: что получено из каких источников, записи источника (`source-records.tsx`), закупочные цены — с правом `purchase:read` |

Сохранение — одна транзакция: категории, общие данные, характеристики, затем статус. Публикацию проверяет БД при фиксации. Конфликт версий — «карточку изменил кто-то другой». Новый товар создаётся только черновиком с вариантом по умолчанию (`internal/catalog/products.go`: `CreateProduct`, `UpdateProduct`, `SaveValues`).

### 1.3 Остальная админка

`/admin/categories` (дерево, создание, правка, привязка характеристик с флагами, подтверждение и отзыв размещения, включение), `/admin/attributes` и `/admin/attributes/[id]` (словарь, статус, сопоставления), `/admin/options`, `/admin/attribute-groups`, `/admin/units` (с пересчётом), `/admin/brands`, `/admin/manufacturers`, `/admin/sellers`, `/admin/sources`, `/admin/mappings` (очередь сопоставлений категорий и характеристик), `/admin/import` (категории, характеристики, товары Excel), очередь «Ручная проверка товаров» (`product-reviews.tsx`), `/admin/settings` (пароль, сессии).

Права: роли `admin`, `operator`, `viewer` (00019) и разрешения `catalog:read/write`, `product:write`, `import:read/run/cancel`, `mapping:read/confirm`, `translation:review`, `purchase:read`, `audit:read`.

### 1.4 API (`internal/handler/router.go`)

- **Чтение:** `GET /categories`, `/categories/tree`, `/categories/:ref`, `…/children`, `…/attributes`, `…/filters`, `/attributes`, `/attributes/:ref/options`, `/attribute-groups`, `/units`, `/units/convert`, `/products`, `/products/:ref`, `/brands`, `/manufacturers`, `/sellers`, `/countries`, `/data-sources`.
- **Управление** (`/admin`): `POST/PUT /products`, `PUT /products/:id/attributes`, `POST/PATCH /categories`, `POST/DELETE /categories/:id/attributes`, `POST/PATCH /attributes`, `POST /attributes/:id/options`, `PATCH /attribute-options/:id`, `POST /attribute-groups`.
- **Классификаторы:** `/mappings…`, `/attribute-mappings…`, `/external-categories`, `/external-attributes`, `/external-values`, `/sources/:code/match|adopt`, `/synonyms…`, `/translations…`.
- **Импорт товаров:** `POST /imports/products/analyze`, `POST /imports/products` (`dry_run`, `confirm_token`), `GET /imports/products/template.xlsx`, `GET /import-jobs/:id/report.csv`, `GET /product-reviews`, `POST /product-reviews/:id/resolve`, `POST /external-categories/map`, `POST /sources/:code/products/classify`, `GET /products/:id/source-records`.

### 1.5 Импорт товаров Excel (`internal/productimport`, [PRODUCT_EXCEL_IMPORT.md] в KASPIGOODS)

1. **Разбор.** Лист, строка заголовков и столбцы определяются сами (`xlsx.go`). Столбцы сопоставляются по алиасам ru/kk/en (`fields.go`: 28 полей, обязательны UUID и наименование). Есть защита от ZIP-бомб, лимиты: 20 МиБ, 5000 строк, 300 столбцов.
2. **Проверка значений** (`parse.go`). Числа с запятой и точкой; валюта не угадывается. GTIN проверяется по контрольной цифре. Внутренние штрихкоды (02, 04, 20–29, Code128) никогда не считаются GTIN. Повторы внутри файла отмечаются.
3. **Dry-run.** Тот же код в транзакции с откатом. Кнопка «Импортировать» доступна только по `confirm_token` — он привязан к sha256 файла и к настройкам.
4. **Запись** (`store.go`). Ключ — источник + UUID. Новый товар создаётся черновиком. Без подтверждённой категории товар кладётся в служебную неактивную категорию, из которой нельзя опубликовать. Коды поставщика пишутся в `product_identifiers`, настоящие GTIN — в `product_barcodes`, цена — в предложение выбранного продавца, закупочная и минимальная цена — в `supplier_purchase_terms`, ссылка на фото — в `product_media` без скачивания, остальное — в `product_source_records`.
5. **Защита правок редактора.** Сравниваются три значения: текущее, записанное прошлым импортом и из файла. Если редактор менял поле, оно не перезаписывается, а создаётся замечание `EDITOR_CONFLICT`. Товары не объединяются по названию или артикулу.
6. **Группы поставщика.** Группы файла попадают в `external_categories`. Оператор сопоставляет их с категориями (`/external-categories/map`), затем «Применить категории к товарам» (`Classify`).
7. **Очередь проверки** `product_import_reviews` с причинами: неизвестная страна или единица, повтор кода, занятый штрихкод, конфликт правки и т. п. Отчёт CSV локализован и защищён от формул.

Характеристики товаров этот импорт **не заполняет**.

### 1.6 Тесты KASPIGOODS

101 тест-функция. Интеграционные `tests/*` работают на PostgreSQL 17: дерево и циклы, наследование, типы и правила значений, единицы, публикация, варианты, штрихкоды, импорт (повтор, правки редактора, дубли, откат и блокировки, API), классификаторы, авторизация, миграции вверх и вниз. Unit-тесты — разбор файлов, штрихкоды, валюта, фильтры, перевод.

### 1.7 Что в KASPIGOODS есть только на бумаге

`ARCHITECTURE.md` описывает пакеты `internal/importer`, `internal/repository`, `internal/service` и «11 стадий импорта» — этих пакетов в коде нет. `product_documents`, `product_relations`, `offer_delivery`, `is_comparable` и `options_policy` при сохранении значений не используются. Google Product Taxonomy загружена без подтверждённой лицензии. Kaspi API без токена не подключён. Машинный перевод — платный Google Cloud Translation, выключен.

## 2. Сравнение с QURYLYS Catalog 2.0

**Состояние:** ✅ реализовано, ◐ частично, ✗ нет, ⊘ сознательно не переносится (решение [audit.md](audit.md), раздел 0 п. 5, или решение заказчика).

| Функция | KASPIGOODS | QURYLYS (файлы, таблицы, API) | Сост. | Рекомендация |
|---|---|---|---|---|
| Дерево категорий | `parent_id` + closure | `categories` + триггер цикла; `/account/admin/categories`, `GET/POST/PUT/DELETE /admin/categories`, `GET /categories/tree` (`internal/categories`) | ✅ | без изменений; closure ⊘ |
| Перевод категорий kk/ru | таблицы переводов, en | колонки `name_kk`/`name_ru`, обязательны | ✅ | en ⊘ |
| Словарь характеристик | `attributes` + переводы | `attributes` (00023, 00026: `unit_code`, `max_length`), 1497 кодов | ✅ | — |
| Типы значений | 8 типов | text, integer, number, boolean, enum, multi_enum, groups (`templates/kinds.go`) | ✅ | date, range ⊘ |
| Значения из списка | `attribute_options`, политика open/recommended | `attribute_options` + `product_attribute_options` (FK) | ✅ | открытые списки не нужны: «другой список — другая характеристика» |
| Набор характеристик категории | `category_attributes` + наследование во время работы | `attribute_templates` → `attribute_template_versions` → `template_attributes` → `category_templates`; базовые наборы `bases/` при составлении | ✅ | наследование во время работы ⊘ (нарушает неизменность версий T2) |
| Флаги обязательности, фильтра, поиска, варианта | required, filterable, searchable, comparable, variant | required, filter none/primary/secondary, searchable, variant, `show_if` | ✅ | comparable не нужен до функции сравнения |
| **Группы характеристик (разделы)** | `attribute_groups` + `category_attributes.group_id`; форма и карточка — по группам | нет: в разделе «Технические характеристики» плоский список, основные и дополнительные | ✗ | **перенести** (этап K2) |
| Единицы и пересчёт | `units`, `unit_conversions` | `measure_units` (53 единицы, `to_base`), `value_base` | ✅ | — |
| Единицы продажи и упаковки | нет | `products.unit`, `template.units`, `packages`, `offers.pack_*` | ✅ (лучше) | — |
| Проверка значений | триггеры plpgsql | `templates.Check`/`CheckProduct` (Go) + `lib/characteristics.ts` + Flutter | ✅ | бизнес-правила в plpgsql ⊘ |
| **Интерфейс словаря и шаблонов** | админка характеристик, значений, групп, единиц, привязок | только JSON и `admin import-templates`; чтение — `GET /categories/:id/template` | ✗ | **перенести** с версиями QURYLYS (этап K3) |
| Карточка товара | `products`, статусы, версия | `products` (kk/ru, GTIN, T1, details, фото), `is_active`, `blocked_at`; `/account/admin/products[/new,/id]`, `/admin/products` (`internal/cards`) | ✅ | черновик карточки = заявка `catalog_requests`; статусы KASPIGOODS ⊘ |
| Модерация | нет (публикует оператор) | заявки поставщика → MRX (`internal/catalog`, `catalog_events`) | ✅ (лучше) | — |
| Оптимистическая блокировка | `products.version` | `version` у категорий; у карточки — проверить при этапе K3 | ◐ | проверить и при необходимости добавить |
| Производитель | справочник `manufacturers` | текст `products.manufacturer` (`internal/details`) | ◐ | справочник — только если появятся производители без бренда; сейчас не нужен |
| Страна происхождения | `countries` | `details/countries.json`, `country_code` | ✅ | — |
| Бренды | `brands`, `brand_categories` | `brands` (алиасы, сертификаты, логотип), `company_brands` | ✅ (лучше) | — |
| GTIN | несколько штрихкодов, без подтверждения | один GTIN-14 с подтверждённым источником, T1, `offers.pack_gtin` | ✅ (строже) | дополнительные GTIN — только по отдельному решению |
| **Коды поставщика** (код, артикул, внешний код, внутренний штрихкод) | `product_identifiers` со `scope` | только `offers.seller_sku` | ◐ | **перенести** для импорта (этап K4) |
| **Происхождение данных** | `data_source_id`, `external_identifiers`, `product_source_records` | `import_batches`, `import_id_map`, `import_row_results` (00014) — только для брендов | ◐ | **расширить** на товары (этап K4) |
| Фото | ссылки, права не подтверждены | свой JPEG на сервере, до 5, без EXIF (`internal/images`) | ✅ (лучше) | ссылки из файла не скачивать автоматически |
| Варианты | `product_variants` | флаг `variant`; вариант — отдельная карточка | ◐ | сущность ⊘; «семейство карточек» — этап 5 (отложено) |
| Дополнительные категории | `product_categories` | нет | ✗ | не переносить: усложняет шаблон (одна категория — один шаблон) |
| Документы, сертификаты | только таблица | нет | ✗ | отложено заказчиком (после антивируса) |
| Связанные товары | только таблица | нет | ✗ | отложить, отдельная задача |
| Фильтры и фасеты | search document + GIN | `GET /products?f.…`, `GET /categories/:id/facets` (`products/filters.go`) | ✅ | денормализованный документ ⊘ |
| Поиск | tsvector ru/kk/en | trigram (00027) + searchable-значения | ✅ | — |
| Синонимы | для сопоставления | нет | ⊘ | понадобятся для сопоставления групп (этап K6) — только нормализация и триграммы, без таблиц синонимов |
| Перевод и его статус | метод, статус, машинный перевод | ручной kk/ru, утверждение шаблонов | ⊘ | машинный перевод — платный сервис, не подключать |
| **Импорт товаров Excel** | полный (раздел 1.5) | нет; в кабинете «Скоро» | ✗ | **перенести** (этап K5) |
| **Сопоставление групп поставщика с категориями** | `external_categories` + подтверждение | нет | ✗ | **перенести** в упрощённом виде (этап K6) |
| Очередь ручной проверки импорта | `product_import_reviews` | нет (есть очередь заявок MRX) | ✗ | сделать вместе с K5 |
| Защита правок редактора при повторном импорте | трёхстороннее сравнение | нет | ✗ | вместе с K5 |
| Откат импорта | только восстановление из копии БД | журнал и `import-rollback` (брендов) | ✅ (лучше) | сохранить для товаров |
| Внешние классификаторы (Kaspi, Google) | загрузка и сопоставление | нет | ⊘ | нет токена Kaspi, у Google не указана лицензия; не переносить |
| Закупочные цены поставщика | `supplier_purchase_terms` | нет | ✗ | не переносить: это коммерческая тайна поставщика, ТЗ её не требует |
| Предложения и цены | `seller_products`, цены по городам | `offers` (тиыны, НДС, опт `offer_price_tiers`, `public_offers`) | ✅ (лучше) | — |
| Журнал изменений | `catalog_audit_logs` (триггеры) | `audit.Write` + `catalog_events` | ✅ | — |
| Роли и права | admin / operator / viewer + разрешения | `sa`, `mrx`, `catalog.moderate/categories/brands` | ✅ | новое право `catalog.templates` (T3) и, возможно, `catalog.import` — на согласование |

**Итог:** из 40 строк ✅ — 22, ◐ — 5, ✗ — 10 (из них к переносу 6: группы, интерфейс шаблонов, импорт, сопоставление групп, очередь проверки, защита правок), ⊘ — 3. Неперенесённое ядро KASPIGOODS (closure, EAV по типам, date и range, переводы в таблицах, машинный перевод, синонимы, сущность вариантов, поисковый документ, правила в plpgsql) остаётся вне QURYLYS по решению 25.12.2026. Пересматривать его я не рекомендую: каждое из этих решений обосновано в [audit.md](audit.md).

## 3. Поэтапный план переноса

Каждый этап — отдельное согласование, отдельная ветка и приёмка. Миграции — только добавление, с Down; проверка на PostgreSQL 16 и 17. Утверждённые страницы меняются только после снимков «до/после». 310 шаблонов, 1497 характеристик и выполненные этапы 1–11А не затрагиваются.

| Этап | Что | Таблицы и миграция | Backend | Интерфейс | Зависит от |
|---|---|---|---|---|---|
| **K1. Решения** | Ответы на вопросы раздела 6. Список групп характеристик на утверждение | — | — | — | — |
| **K2. Группы характеристик** | Разделы внутри «Технических характеристик»: «Основные», «Размеры и вес», «Питание»… как `attribute_groups` в KASPIGOODS | `00028`: `attribute_groups` (code, name_kk, name_ru, position) + `template_attributes.group_code`. В JSON шаблона — поле `group` (схема 3); список групп для 310 шаблонов — на утверждение | `templates/files.go`, `import.go`, `model.go` (`group` в ответе `GET /categories/:id/template`), `check-templates` | `features/product-form/ProductFields.tsx` (`AttributeFields`), характеристики на странице товара, Flutter `characteristic_fields.dart`. **Меняет утверждённый вид формы и карточки** | K1 |
| **K3. Интерфейс справочника и шаблонов (T2, T3)** | MRX и SA видят словарь, значения, единицы, шаблон категории и его версии. Правка создаёт черновую версию, публикация — явная, с отчётом «что изменится». Шаблоны из JSON (`managed = import`) правятся только файлами; в интерфейсе — только `managed = manual` | новых таблиц нет; разрешение `catalog.templates` в `platform_permissions_valid` и `auth.GrantablePermissions` | `internal/templates`: `GET/POST/PUT /admin/templates…`, `/admin/attributes…`; проверка — тот же `templates.Check` | **новые маршруты** `/account/admin/templates/**` — на согласование | K1, K2 |
| **K4. Коды и происхождение товара** | Коды поставщика, артикул, внешний код и внутренний штрихкод в области источника; связь карточки или заявки с записью источника | `00029`: `product_identifiers` (product_id или request_id, kind, scope, value; уникальность в области); `import_id_map` и `import_row_results` — для сущности `product`/`catalog_request` (CHECK `entity` уже допускает) | `internal/legacyimport` → общий журнал; новый `internal/productimport` (по образцу KASPIGOODS, на `database/sql`) | вкладка «Источники» не нужна: коды — в карточке MRX, только чтение | K1 |
| **K5. Импорт товаров Excel (MRX)** | Разбор `.xlsx`, сопоставление столбцов kk/ru, dry-run тем же кодом, `confirm_token`, отчёт CSV, очередь замечаний, защита правок, **откат по журналу**. Результат — **черновики заявок** `catalog_requests` выбранной компании и черновики предложений `catalog_request_offers` (раздел 5) | `00030`: `import_reviews` (batch, row, reason, field, status) | `internal/productimport`: `analyze`, `import`, `report`, `reviews`; деньги — через `internal/quantity` (тиыны); GTIN — `internal/gtin`; страна и вес — `internal/details` | страница импорта в `/account/admin/**` — **новый маршрут**, на согласование | K4 (K6 — для категорий) |
| **K6. Группы поставщика → категории** | Группы файла сохраняются как внешние; система предлагает категорию (нормализованное название, триграммы `pg_trgm` из 00027); MRX подтверждает; подтверждённое сопоставление ставит категорию черновикам | `00031`: `external_categories` (source, code, path, names), `category_mappings` (status proposed/confirmed/rejected, confirmed_by, confirmed_at) | `internal/productimport` или `internal/categories` | очередь сопоставлений — новый экран | K5 |
| **K7. Импорт в кабинете поставщика** | Снять «Скоро» с «Excel / CSV импорт»: тот же механизм в границах своей компании (`companies.Authorize`), только свои заявки и предложения | без новых таблиц | `catalog` + `productimport` | **меняет утверждённый кабинет поставщика**; то же во Flutter или явно «только на сайте» | K5, K6 |
| **K8. Перенос 253 товаров DIDAR** (если разрешите) | Исходный Excel (или выгрузка KASPIGOODS только чтением) → K5 dry-run на копии → отчёт → применение на production по отдельному разрешению | — | — | — | K5, K6, ваше решение по DIDAR |

**Отложено** (не делать без отдельной задачи): семейства карточек, документы и сертификаты, связанные товары, справочник производителей, дополнительные категории, дополнительные GTIN, сравнение товаров, синонимы для поиска.

Проверки каждого этапа: `make check-backend test check-frontend`, `npm test`, Flutter-тесты, `make check-templates templates-functional` (310 шаблонов без изменений, кроме утверждённых), `make check-all`. При изменении интерфейса — `npm run test:visual`, эталоны не перезаписываются. Миграции и импорт на production — только репетицией на копии (`make prod-rehearsal`) и по отдельному разрешению.

## 4. Что не ломается

- **Правило карточки** (CLAUDE.md): карточка создаётся только одобрением заявки, модератором или seed. Импорт K5 создаёт заявки, а не карточки.
- **GTIN:** настоящий GTIN из файла попадает в заявку как неподтверждённый. Подтверждает его MRX (`POST /catalog/moderation/requests/:id/gtin`). Внутренние штрихкоды GTIN не становятся. Без GTIN — только в категориях с `gtin_optional`, с причиной и подтверждением (T1).
- **N3:** повторный импорт не меняет карточку с настоящими предложениями. Изменения в файле попадают в очередь замечаний.
- **Деньги:** цена переводится в тиыны через `internal/quantity`, без float. Опт и закупочные цены не импортируются.
- **Фото:** ссылка из файла сохраняется как замечание, файл не скачивается. Фото загружает человек через `internal/images`.
- **Шаблоны:** импорт не меняет шаблоны. Характеристики из файла не угадываются: поле можно сопоставить со столбцом только явно, и значение проходит `templates.Check`.

## 5. Как товары KASPIGOODS лягут в QURYLYS (для K5 и K8)

| Поле KASPIGOODS / файла | QURYLYS | Проблема |
|---|---|---|
| UUID | `import_id_map.source_id` (ключ повтора) | — |
| Группа | внешняя категория → подтверждённое сопоставление → `category_id` (только конечная категория с шаблоном) | 253 товара KASPIGOODS без категории; группы DIDAR нужно сопоставить вручную |
| Наименование | `name_ru` | **`name_kk` обязателен** для отправки заявки и для карточки; в KASPIGOODS kk нет. Заявка остаётся черновиком до ручного перевода |
| Описание | `description_ru` | — |
| Код, артикул, внешний код | `product_identifiers` (K4) | — |
| EAN/UPC/GTIN с верной контрольной цифрой | `catalog_requests.gtin` (неподтверждённый) | источник подтверждает MRX |
| Штрихкоды 02, 04, 20–29, Code128 | `product_identifiers`, вид «внутренний» | 230 внутренних штрихкодов не станут GTIN; без GTIN товар можно оформить только в категориях T1 |
| Единица | `unit` по карте (шт → piece, кг → kg, м² → m2…) из списка категории | единица вне списка шаблона → замечание |
| Цена продажи | черновик предложения `catalog_request_offers`, тиыны | только для выбранной компании-поставщика; публикуется после одобрения |
| НДС | НДС предложения | — |
| Закупочная и минимальная цена | **не импортируются** | — |
| Страна | `country_code` (`details/countries.json`) | — |
| Вес, объём | `net_weight_g` (если единица известна) / замечание | объём в QURYLYS не хранится (есть габариты упаковки) |
| ТН ВЭД | не хранится | отдельное решение, если нужен |
| Изображение | замечание со ссылкой | права не подтверждены |
| Характеристики | не заполняются | обязательные поля шаблона заполняет человек |

**Вывод:** даже после переноса товары будут черновиками заявок. Чтобы они появились в каталоге, человек должен заполнить у каждого казахское название и обязательные характеристики, проверить или подтвердить GTIN, а MRX — одобрить. Импорт экономит ввод кодов, названий, цен и категорий, но готовых карточек не даст.

## 6. Вопросы на утверждение

1. Подтверждаете ли вы прежнее решение не переносить ядро KASPIGOODS (closure, EAV по типам, date и range, переводы в таблицах, машинный перевод, синонимы, сущность вариантов, поисковый документ, правила в plpgsql)? Рекомендую подтвердить.
2. Импорт создаёт черновики заявок от имени выбранной компании-поставщика (рекомендую) или сразу карточки от имени MRX, по тем же правилам GTIN?
3. Нужны ли группы характеристик (K2)? Они меняют утверждённый вид формы и карточки товара.
4. Порядок этапов: K2 → K3 → K4 → K5 → K6 → K7, или сначала импорт (K4 → K5 → K6), а K2 и K3 потом? Для наполнения каталога быстрее второй вариант.
5. Разрешаете ли вы использовать товары DIDAR (K8)? Сейчас это запрещено.
6. Новые права: `catalog.templates` (T3) и отдельное `catalog.import` — или импорт по праву `catalog.moderate`?
