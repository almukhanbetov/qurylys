# QURYLYS Catalog 2.0 — архитектурный аудит и проект

Состояние на 25.12.2026. Только аудит и проектирование: миграций, изменений кода, commit и deploy нет. Источники — исходный код и базы данных:

- **QURYLYS:** `origin/main` eb3ea5d, production — схема 25, только чтение; JSON шаблонов — `backend/internal/templates/data`.
- **KASPIGOODS:** `~/my-projects/KASPIGOODS` 302ec54; локальная БД `kaspigoods` и production — схема 19, только чтение.

Товары DIDAR не используются, KASPIGOODS не меняется.

## 0. Главное

1. **Момент для изменения модели — лучший из возможных.** На production в QURYLYS 0 шаблонов, 0 значений характеристик, 1 настоящая карточка и 17 демо (ни одна не заполнена по шаблону). 310 шаблонов — черновики в JSON, ещё не утверждены. Модель характеристик можно усовершенствовать до первой загрузки: переносить на production нечего.
2. **Реальная проблема QURYLYS — не типы, а словарь.** В 310 шаблонах 2430 полей и 1595 характеристик, из них 1417 используются один раз. Найдено 108 названий, у которых несколько кодов, в том числе прямые дубли с одинаковой единицей: `length_mm`/`dlina_mm`, `width_mm`/`shirina_mm`, `height_mm`/`vysota_mm`, `thickness_mm`/`tolschina_mm`, `power_w`/`moschnost_vt`. Есть и одна величина в разных единицах: `power_w` (Вт) и `moschnost_kvt` (кВт), `length_mm` и `dlina_m`. Единица хранится свободным текстом (`unit_ru`, 52 варианта). Сравнивать и фильтровать по величине между категориями нельзя. Здесь решение KASPIGOODS (величина + единица + пересчёт в базовую) даёт наибольшую пользу.
3. **Наследование во время работы, как в KASPIGOODS, с версиями QURYLYS несовместимо.** Правка родителя молча меняла бы опубликованные версии всех потомков (нарушение T2). Предлагается наследование при составлении: базовый набор родительской категории разворачивается в каждую версию шаблона при публикации. Механизм в работе остаётся один — `template_attributes`.
4. **Поиск и фильтры по характеристикам в QURYLYS не реализованы:** флаги `filter` и `searchable` хранятся, но API их не использует. Это вторая по пользе доработка.
5. **Не переносить из KASPIGOODS:**
   - closure-таблицу (363 категории);
   - EAV с колонкой на каждый тип;
   - типы `date` (в шаблонах 0 полей; дата производства — у партии, T9) и `range` (30 пар «от/до» уже хранятся двумя числами и фильтруются);
   - переводы в отдельных таблицах и EN;
   - машинный перевод;
   - синонимы;
   - сущность вариантов;
   - денормализованный поисковый документ;
   - проверки бизнес-правил в plpgsql.

   Каждое из этих решений там оправдано импортом из внешних классификаторов. У QURYLYS такой задачи нет.

## 1. KASPIGOODS: что реализовано на самом деле

Проверено по коду (`internal/classifier`, `internal/catalog`, `internal/productimport`), миграциям 00001–00019 и тестам (`tests/*`, 4475 строк, интеграционные — на PostgreSQL 17).

| Возможность | Реализация | Тесты | Оценка |
|---|---|---|---|
| Дерево категорий | `parent_id` + `category_closure` (триггеры, advisory lock), `level`, `is_leaf`, `placement_status` | `TestTree_*` (цикл, конкурентный цикл, сверка closure со случайным деревом через recursive CTE) | Реализовано и проверено |
| Наследование характеристик | `category_attributes.applies_to_descendants`, `is_excluded`, представление `category_effective_attributes` (ближайший предок переопределяет флаги) | `TestAttributes_Inheritance`, `TestAttrClassifier_AdoptBindInheritance` | Реализовано. Версий наборов нет: правка предка сразу действует на всех потомков |
| Типизированный EAV | `product_attribute_values`: колонки `value_string/integer/decimal/boolean/date/range` + `option_id`; составные FK (`attribute_id, data_type`) и (`option_id, attribute_id`); CHECK «значение соответствует типу» | `TestAttributes_ValueTypeAndOwnership`, `TestAttributes_SingleAndMultipleValues`, `TestAttributes_BatchInsertIsSetBased` | Реализовано, целостность на уровне БД |
| Типы string…range | CHECK `attributes_data_type_check`; multi_enum — несколько строк с разными `option_id` и `position` | Те же | Реализовано. В production-данных KASPIGOODS значений 0 (только демо) |
| Справочники значений | `attribute_options` (можно ограничить категорией `category_id`), `options_policy` closed/recommended/open, переводы опций | `TestAttributes_OptionScopeAndLocalization` | Реализовано |
| Синонимы и нормализация | `attribute_synonyms`, `attribute_option_synonyms`, `category_synonyms`, `catalog_stem_title`, `catalog_match_*` — для сопоставления внешних классификаторов | `TestAttrClassifier_MatchSynonymsUnitsValues`, `…CategorySynonymsMatchAndSearch` | Реализовано, но служит импорту Kaspi/Google. В production 0 синонимов |
| Единицы и пересчёт | `units` (`quantity`, одна базовая на величину), `unit_conversions` (factor, offset), `unit_convert()`; триггер пишет `value_numeric` в единице характеристики | `TestAttributes_UnitsNormalization`, `TestSeeds_UnitConversions` | Реализовано в БД. Go-код `unit_conversions` не читает (0 файлов), пересчёт только в SQL |
| Обязательность | `category_attributes.is_required` + `validate_product()` + отложенный триггер `products_publish_validate` | `TestProducts_PublishValidation`, `…DeferredPublishInTransaction` | Реализовано, проверка при публикации. Условного показа полей нет |
| Правила значений | `validation_rules` jsonb: min/max/step, min/max_length, pattern, date_min/max; проверяется в plpgsql | `TestAttributes_ValidationRules` | Реализовано |
| Переводы RU/KZ/EN | Таблицы `*_translations` с `translation_method` source/manual/machine и `review_status`; Google Translate v2 (выключен, `TRANSLATE_PROVIDER=none`) | `TestProducts_TranslationStatus`, `TestAttrClassifier_MachineTranslationAndReview`, `TestGoogleV2` | Реализовано. kk фактически только машинный (47 строк, не проверены) |
| Варианты | `product_variants` (вариант по умолчанию), `variant_attribute_values`, `variant_key`, флаг `is_variant` | `TestProducts_VariantsAndAxes` | Реализовано |
| Идентификаторы | `product_barcodes` (типы EAN13/8, UPC, GTIN14, ISBN, OTHER; вычисляемый `gtin14`, уникальный), `product_identifiers` (mpn, supplier_sku, kaspi_product_code…) | `TestProducts_BarcodesAndIdentifiers`, `TestParseBarcode` | Реализовано. Подтверждения источника GTIN нет |
| Фильтры и поиск | `product_search_documents` (`category_ids` с предками, `option_ids`, `tsvector` ru/kk/en), GIN; параметры `f.`/`b.`/`min.`/`max.`/`u.`/`s.`, фасеты | `TestAttrClassifier_ProductFiltersAndFacets`, `TestSeeds_SearchDocumentFilters` | Реализовано. Документ пересобирается вызовом из Go после правки карточки. Флаг `is_comparable` в коде не используется, тестов на него нет |
| Есть только в структуре | `offer_delivery`, `product_relations`, `unit_conversions` (из Go), `is_comparable`, `price_history` (только запись), `manufacturers` (в production 0) | — | Таблицы без использования или без данных |
| Описано в ARCHITECTURE.md, кода нет | Пакеты `internal/importer`, `internal/repository`, `internal/service` пусты; «11 стадий импорта» как отдельного движка нет — логика в `classifier` и `productimport` | — | Документация опережает код |

## 2. QURYLYS: что есть сейчас

| Возможность | Реализация | Тесты |
|---|---|---|
| Категории | `categories` (`parent_id`, kk/ru, slug, `version`), триггер против циклов; 363 категории: 21 корневая, 306 конечных | Интеграционные `categories`, `catalog` |
| Шаблоны | Общий словарь `attributes` (text, integer, number, boolean, enum, groups; min/max; единица текстом kk/ru) + `attribute_options`; `attribute_templates` → `attribute_template_versions` (draft/active/archived, units, packages, gtin_optional) → `template_attributes` (required, filter, searchable, variant, `show_if`); `category_templates` | `templates_test.go`, `make check-templates templates-functional` (все 310) |
| Проверка значений | `templates.Check` / `CheckProduct` в Go (Values `map[string]string` → каноничный текст); подсказки во frontend (`lib/characteristics.ts`) и Flutter (`product_form/data/characteristics.dart`) повторяют правила | Go, Vitest, Flutter |
| Значения | `product_attribute_values` (`product_id`, `attribute_id`, `value` text, `value_number`); заявка — `catalog_requests.characteristics` jsonb + `template_version_id` | Интеграционные `catalog`, `cards` |
| Карточка / предложение | `products` (kk/ru, GTIN с подтверждением, T1, `details`, фото до 5) ↔ `offers` (тиыны, НДС, упаковка, `offer_price_tiers`, `public_offers`) | Полный набор |
| Поиск | trigram по `name_kk`/`name_ru`/`brand`/`mpn`; фильтры: категория, бренд, поставщик, GTIN, цена, наличие. **По характеристикам — нет** | `products` |

## 3. Сравнение и целевое решение

Решения: **О** — оставить QURYLYS, **А** — адаптировать KASPIGOODS, **С** — объединить, **Н** — новое решение.

| Функциональность | Текущий QURYLYS | KASPIGOODS | Целевой QURYLYS | Реш. | Причина | Риски |
|---|---|---|---|---|---|---|
| Иерархия категорий | `parent_id` + триггер цикла | + closure, level, is_leaf | Без изменений | О | 363 строки, recursive CTE мгновенный; closure — лишние триггеры | — |
| Наследование характеристик | Нет: каждый шаблон полный | Во время работы через представление | **Базовые наборы при составлении:** набор у родительской категории; шаблон `extends`, может добавить, переопределить флаги и исключить поле; при публикации набор разворачивается в `template_attributes` версии | Н | Сохраняет неизменность версий (T2) и один механизм в работе; общие поля (цвет, габариты, питание электроинструмента — 17 шаблонов) задаются один раз | Изменение базы должно порождать новые черновые версии потомков — нужен отчёт «что изменится»; польза умеренная: только 22 характеристики встречаются в ≥10 шаблонах |
| Словарь характеристик | Общий, «один код — один смысл», но 1595 кодов и дубли | Общий + привязка к категории | Общий словарь, **чистка дублей до первой загрузки** (`dlina_mm` → `length_mm` и т. п.), файл соответствия старых кодов | С | Одинаковые величины должны фильтроваться и сравниваться одинаково | Нужна ручная сверка: «Материал» у разных категорий — разные списки, это не дубли |
| Единицы измерения | Текст `unit_kk/unit_ru` у характеристики | `units` (величина, базовая единица), `unit_conversions` | Справочник `measure_units` (код, величина, kk/ru, множитель к базовой); у характеристики — `unit_code`; текстовые поля заполняются из справочника и остаются для совместимости | А | 52 текстовых варианта → один справочник; пересчёт Вт↔кВт, мм↔м для фильтров | Единицы продажи (`products.unit`: piece, bag, m2…) — другое понятие, **не объединять** |
| Нормализованное число | `value_number` в единице характеристики | `value_numeric` в единице характеристики (триггер) | `value_number` без изменений + `value_base` в базовой единице величины, записывает Go (`templates.Checked.Save`) | А | Фильтр «длина 1–2 м» работает и по `length_mm`, и по `dlina_m` | Округление: `NUMERIC` без float |
| Типы | text, integer, number, boolean, enum, groups | string, integer, decimal, boolean, enum, multi_enum, date, range | + **multi_enum**; date, range, localizable не добавлять | С | 96 списков «назначение / применение / основание» и 35 текстовых «совместимость / комплектность» — кандидаты (сверло по бетону и камню). date: 0 полей. range: 30 пар «от/до» уже работают | Старое мобильное приложение не знает multi_enum (покажет текстовое поле) — выпуск приложения до включения таких шаблонов |
| Хранение выбора из списка | Код опции в тексте `value`, проверка только в Go | FK на `option_id` | `value` без изменений + таблица `product_attribute_options` (FK на опцию той же характеристики) для enum и multi_enum | А | Целостность в БД и индекс для фильтров; формат API не меняется (`"a,b"` — коды отсортированы, запятых в кодах нет по CHECK) | Две записи одного факта — синхронизирует только `Checked.Save` в одной транзакции; проверка при сохранении |
| Условное отображение | `show_if` (одно условие «в списке одно из») | Нет | Без изменений; для multi_enum условие «выбрано хотя бы одно из» | О | Достоинство QURYLYS | — |
| Обязательность | `required` + `show_if`, Go при сохранении заявки, одобрении и правке | `is_required` + plpgsql при публикации | Без изменений | О | Проверка уже в транзакции действия; копия в plpgsql — второй механизм | — |
| Правила значений | min/max у характеристики | min/max/step/length/pattern у привязки | + `max_length` для text (сейчас 200 жёстко в клиентах); step и pattern — не нужны | С | Длина маркировки кабеля и т. п. | Синхронизация трёх проверок (Go, TS, Dart) — как сейчас |
| Справочники значений | `attribute_options` (код, kk, ru, `is_active`) | + переводы, синонимы, политика open | Без изменений | О | Своё решение: другой список — другая характеристика | — |
| Синонимы | Нет | Для сопоставления импорта | Не добавлять; синонимы для поиска («болгарка» → УШМ) — отдельная задача при необходимости | — | Нет внешнего импорта карточек | — |
| Переводы RU/KZ | Колонки kk/ru, обязательны; проверка — при утверждении шаблонов | Таблицы, EN, машинный перевод, статус проверки | Без изменений | О | kk — основной язык, требуется ручной текст; статус проверки заменяет утверждение `templates-review.md` | — |
| Версии шаблонов | Есть, опубликованная неизменна | Нет | Без изменений; базовые наборы тоже версионируются через версии шаблонов | О | Достоинство QURYLYS | — |
| Варианты | Флаг `variant`; каждый вариант — своя карточка со своим GTIN | `product_variants` | Без изменений; «семейство» карточек («другие размеры») — отложить | О | Предложения и GTIN привязаны к карточке; варианты усложнили бы `offers` и N3 | — |
| GTIN / EAN / MPN | Один `gtin` (GTIN-14) с подтверждённым источником, T1, `mpn`, `offers.pack_gtin`, `seller_sku` | Несколько штрихкодов, типы, идентификаторы | Без изменений; дополнительные GTIN — по отдельному решению | О | Строже и соответствует ТЗ | — |
| Фильтры | Флаги хранятся, API нет | search document + GIN + фасеты | **Фильтры прямо по значениям:** `GET /products?category=…&f.<код>=a,b&min.<код>=&max.<код>=&b.<код>=` (синтаксис KASPIGOODS), только характеристики с `filter ≠ none`, только публичные карточки; фасеты — счётчики по категории | А | Нет денормализованной копии, которая отстаёт; объём данных небольшой | Страница каталога утверждена — панель фильтров требует согласования дизайна и визуальных тестов |
| Поиск по тексту | trigram по названиям, бренду, MPN | tsvector ru/kk/en | + поиск по значениям `searchable`-характеристик (подписи опций kk/ru, text) | С | Флаг `searchable` уже есть в шаблонах | Время запроса — проверить `EXPLAIN` на копии |
| Ограничения БД | CHECK, FK, триггеры N3, `products_linked_guard` | Значения и правила в plpgsql | + структурные FK и CHECK (опция той же характеристики, `value_base` только у чисел, `unit_code` из справочника); бизнес-правила — в Go | С | Целостность — в БД, правила — один раз | — |
| Происхождение данных | `catalog_events`, журнал импорта 00014 | `data_source_id` везде | Без изменений | О | — | — |

## 4. ER-диаграммы

### 4.1 QURYLYS сейчас (каталог, схема 25)

```mermaid
erDiagram
  categories ||--o{ categories : parent_id
  categories ||--o| category_templates : category_id
  attribute_templates ||--o{ category_templates : template_id
  attribute_templates ||--o{ attribute_template_versions : template_id
  attribute_template_versions ||--o{ template_attributes : version_id
  attributes ||--o{ template_attributes : attribute_id
  template_attributes |o--o{ template_attributes : show_if_attribute_id
  attributes ||--o{ attribute_options : attribute_id
  categories ||--o{ products : category_id
  attribute_template_versions |o--o{ products : template_version_id
  brands |o--o{ products : brand_id
  products ||--o{ product_attribute_values : product_id
  attributes ||--o{ product_attribute_values : attribute_id
  products ||--o{ product_image_links : product_id
  product_images ||--o{ product_image_links : image_id
  products ||--o{ offers : product_id
  companies ||--o{ offers : supplier_company_id
  offers ||--o{ offer_price_tiers : offer_id
  companies ||--o{ catalog_requests : company_id
  catalog_requests |o--o| products : product_id
  attribute_template_versions |o--o{ catalog_requests : template_version_id
  catalog_requests ||--o| catalog_request_offers : request_id
  catalog_requests ||--o{ catalog_request_images : request_id
  companies ||--o{ company_brands : company_id
  brands ||--o{ company_brands : brand_id
```

### 4.2 KASPIGOODS (ядро характеристик)

```mermaid
erDiagram
  categories ||--o{ categories : parent_id
  categories ||--o{ category_closure : ancestor_descendant
  categories ||--o{ category_translations : category_id
  categories ||--o{ category_attributes : category_id
  attributes ||--o{ category_attributes : attribute_id
  attribute_groups |o--o{ category_attributes : group_id
  units |o--o{ attributes : unit_id
  units ||--o{ unit_conversions : from_to
  attributes ||--o{ attribute_options : attribute_id
  categories |o--o{ attribute_options : category_id
  attributes ||--o{ attribute_translations : attribute_id
  attribute_options ||--o{ attribute_option_translations : option_id
  attributes ||--o{ attribute_synonyms : attribute_id
  attribute_options ||--o{ attribute_option_synonyms : option_id
  categories ||--o{ products : primary_category_id
  products ||--o{ product_categories : product_id
  products ||--o{ product_translations : product_id
  products ||--o{ product_attribute_values : product_id
  attribute_options |o--o{ product_attribute_values : option_id
  products ||--o{ product_variants : product_id
  product_variants ||--o{ variant_attribute_values : variant_id
  products ||--o{ product_barcodes : product_id
  products ||--o{ product_identifiers : product_id
  products ||--o{ product_media : product_id
  products ||--o| product_search_documents : product_id
  product_variants ||--o{ seller_products : variant_id
  seller_products ||--o{ offers : seller_product_id
  offers ||--o{ offer_prices : offer_id
```

### 4.3 QURYLYS Catalog 2.0 (новое отмечено `NEW`; остальное — как в 4.1)

```mermaid
erDiagram
  measure_units_NEW ||--o{ attributes : unit_code_NEW
  attributes ||--o{ attribute_options : attribute_id
  attributes ||--o{ template_attributes : attribute_id
  attribute_template_versions ||--o{ template_attributes : version_id
  attribute_templates ||--o{ attribute_template_versions : template_id
  attribute_templates ||--o{ category_templates : template_id
  categories ||--o| category_templates : category_id
  categories ||--o{ categories : parent_id
  products ||--o{ product_attribute_values : product_id
  attributes ||--o{ product_attribute_values : attribute_id
  product_attribute_values ||--o{ product_attribute_options_NEW : product_attribute
  attribute_options ||--o{ product_attribute_options_NEW : option_attribute
  attribute_template_versions |o--o{ products : template_version_id
  products ||--o{ offers : product_id
```

Базовые наборы на этапе 2 хранятся только в JSON (`data/bases/*.json`, поле `extends` в шаблоне) и разворачиваются командой импорта. Таблицы для них (`attribute_bases`, `attribute_base_fields`, `category_bases`) нужны только вместе с интерфейсом управления шаблонами (T2) — отдельным решением.

### 4.4 Новые и изменяемые поля (одна миграция, только добавление)

| Объект | Изменение | Значение по умолчанию / заполнение |
|---|---|---|
| `measure_units` (новая) | `code` PK (`^[a-z0-9_]+$`), `quantity` (length, mass, power, voltage, area, volume, flow…), `name_kk`, `name_ru`, `symbol_kk`, `symbol_ru`, `to_base` NUMERIC > 0, `is_base`; одна базовая на величину | Справочник загружается командой вместе с шаблонами |
| `attributes` | `+ unit_code` → `measure_units` (NULL — без единицы); CHECK: `unit_code` только у integer/number/groups; `+ max_length` (только text); тип `+ 'multi_enum'` в `attributes_type_valid` | Существующие строки: `unit_code` по тексту `unit_ru`; `unit_kk/unit_ru` остаются (API и старые клиенты) |
| `product_attribute_values` | `+ value_base` NUMERIC (только у чисел с единицей) | Пересчёт из `value_number` в той же миграции; на production 0 строк |
| `product_attribute_options` (новая) | `product_id`, `attribute_id`, `option_id`; PK (product, attribute, option); FK (`product_id, attribute_id`) → `product_attribute_values` ON DELETE CASCADE; FK (`option_id, attribute_id`) → `attribute_options` (нужен UNIQUE (id, attribute_id)); индекс (`attribute_id, option_id`) | Заполняется из `value` для enum |
| `template_attributes` | Без изменений | Базовый набор разворачивается в обычные строки |
| Индексы для фильтров | `product_attribute_values (attribute_id, value_base)`, trigram по `value` для searchable text | — |

Не меняется: `products`, `offers`, `catalog_requests` (characteristics остаётся `map[string]string`), формат `Values` и все API-маршруты.

## 5. Примеры хранения (реальные шаблоны)

**Бур SDS-plus 12×210 по бетону и камню** (шаблон 001 `drill-bits`, после перевода `drill_purpose` в multi_enum и добавления опции `stone` — оба изменения на утверждение):

| attribute | value | value_number | value_base | options |
|---|---|---|---|---|
| `drill_supply_form` (enum) | `single` | — | — | single |
| `drill_purpose` (multi_enum) | `concrete,stone` | — | — | concrete, stone |
| `drill_diameter_mm` (number, `mm`, length) | `12` | 12 | 0.012 (м) | — |
| `working_length_mm` (number, `mm`) | `150` | 150 | 0.15 | — |
| `total_length_mm` (number, `mm`) | `210` | 210 | 0.21 | — |
| `shank_type` (enum) | `sds_plus` | — | — | sds_plus |

Фильтр `GET /products?category=drill-bits&f.drill_purpose=stone&min.drill_diameter_mm=10&max.drill_diameter_mm=14` найдёт бур по `product_attribute_options` и `value_number`.

**Шуруповёрт аккумуляторный** (060; общие поля электроинструмента — кандидат в базовый набор родительской категории):

| attribute | value | value_base | Откуда в 2.0 |
|---|---|---|---|
| `power_source` | `battery` | — | базовый набор «Электроинструмент» |
| `battery_voltage_v` (show_if battery) | `18` | 18 (В) | базовый набор |
| `battery_capacity_ah` (show_if battery) | `4` | 4 (А·ч) | базовый набор |
| `torque_nm` | `60` | 60 | шаблон 060 |
| `chuck_type` | `keyless` | — | шаблон 060 |

**Цемент ЦЕМ I 42,5 в мешках по 50 кг** (096; единицы продажи bag/kg/tonne, упаковка pallet — без изменений): `cement_type=cem_i`, `cement_strength=class_42_5`, `bulk_supply_form=bagged`, `bag_weight_kg=50` (`value_base` 50 кг). Условие T8 сохраняется.

**Кабель ВВГнг-LS 3×2,5** (191): `core_groups=3×2.5` (groups, `mm2`, хранение как сейчас), `conductor_material=copper`, `coil_length_m=100` (`value_base` 100 м). Тип groups и правила T10 не меняются.

## 6. План безопасной модернизации

Оценка: **обязательно** — без этого цель не достигается; **полезно** — заметная выгода; **отложить** — сейчас не нужно.

| № | Этап | Содержание | Оценка |
|---|---|---|---|
| 1 | Расширение PostgreSQL | Одна миграция 00026 из раздела 4.4, только добавление, Down удаляет только новое; на PG16 и PG17 (CI) | обязательно |
| 2 | Преобразование 310 шаблонов | В JSON: справочник единиц и `unit` у характеристик; список слияния дублей (старый → новый код) с ручной сверкой; список кандидатов в multi_enum — **на утверждение**, автоматически не менять; базовые наборы для групп категорий (электроинструмент, габариты, цвет) — `extends`/`exclude`/переопределение; проверка, что развёрнутый шаблон совпадает с исходным полем за полем, кроме утверждённых изменений | обязательно (единицы, дубли); полезно (базовые наборы, multi_enum) |
| 3 | Существующие карточки | На production значений 0; локальные стенды и `visual-*.sql` — переимпорт; `products.attributes` (старый jsonb) не трогать; при наличии значений — пересчёт `value_base` и строк опций в миграции с проверкой количества | обязательно |
| 4 | Backend API | `templates.Check` — multi_enum (коды через запятую, сортировка, без повторов), `max_length`, `value_base`; `Checked.Save` пишет `product_attribute_options` в той же транзакции; ответы шаблона — `+unit_code`, `+quantity`, тип `multi_enum`; старые поля сохраняются | обязательно |
| 5 | Frontend Next.js | `features/product-form`: поле множественного выбора (kk/ru), `lib/characteristics.ts` повторяет Check; внешний вид формы — по согласованию; `npm test`, `test:visual` | обязательно при multi_enum |
| 6 | Flutter | `product_form`: multi_enum, `characteristics.dart`; выпуск приложения **до** публикации шаблонов с multi_enum (старая версия показала бы текстовое поле) | обязательно при multi_enum |
| 7 | Поиск и фильтры | Параметры `f.`/`min.`/`max.`/`b.` в `GET /products` (только `filter ≠ none`, только публичные карточки), фасеты по категории, поиск по searchable-значениям; панель фильтров на странице каталога — **отдельное согласование дизайна** | полезно |
| 8 | Проверка 310 шаблонов | Расширить `check-templates` и `templates-functional`: единицы из справочника, нет дублей величины с одинаковым смыслом, разворот базовых наборов детерминирован, multi_enum в show_if; прогон всех 310 | обязательно |
| 9 | Регрессия | `make check-backend test check-frontend`, `npm test`, Flutter-тесты, `make check-all` / `flow` (заявка → модерация MRX → карточка → предложение), SA, N3, T1, опт и упаковки | обязательно |
| 10 | Репетиция | `make prod-rehearsal` на копии production (PG16): миграция вверх/вниз, импорт шаблонов, отпечатки таблиц до и после | обязательно |
| 11 | Развёртывание и откат | Порядок: миграция (`deploy.sh` делает копию БД) → API → web → импорт шаблонов (отдельное разрешение, после утверждения T-списка) → мобильное приложение. Откат: образы предыдущего SHA + Down миграции (новые таблицы и колонки); до импорта шаблонов откат не затрагивает данные | обязательно |

Отложено (не делать без отдельной задачи): таблицы базовых наборов и UI (вместе с T2/T3), семейства карточек, дополнительные GTIN, синонимы для поиска, EN, машинный перевод.

## 7. Риски и как их снять

| Риск | Мера |
|---|---|
| Два механизма характеристик | В работе только `template_attributes`; базовые наборы существуют лишь при составлении и в БД не читаются приложением |
| Скрытое изменение опубликованных версий | Базовый набор меняет только черновики; публикация — явная, с отчётом |
| Ошибочное слияние кодов | Только по утверждённому списку; «материал» разных категорий не сливать |
| Расхождение проверок Go / TS / Dart | Общий набор тестовых случаев для трёх реализаций (как сейчас для groups) |
| Старое мобильное приложение | multi_enum в шаблонах — только после выпуска новой версии |
| Производительность фильтров | `EXPLAIN` на копии с синтетическим объёмом; при необходимости — материализованное представление, не раньше |
| Утверждённые страницы | Форма и каталог меняются только после показа снимков «до/после» и согласия |

## 8. Что нужно утвердить

1. Целевую архитектуру из раздела 3: справочник единиц и `value_base`, multi_enum, таблицу `product_attribute_options`, фильтры по характеристикам; без closure, date, range, вариантов и денормализованного индекса.
2. Наследование через базовые наборы при составлении шаблона, без наследования во время работы.
3. Чистку дублей словаря до первой загрузки шаблонов на production. Список слияний будет подготовлен на утверждение.
4. Перечень multi_enum — отдельным списком на утверждение.
5. Порядок этапов 1–11. Миграция, deploy и импорт — каждый по отдельному разрешению.
