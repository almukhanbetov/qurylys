# QURYLYS Catalog 2.0 — материалы на утверждение

25.12.2026. Материалы утверждены заказчиком предварительно; работа идёт поэтапно в ветке `feature/catalog-v2`, только локально (ход работ — ниже). Commit, push, deploy и изменения production — только по отдельному разрешению. Production и KASPIGOODS только читались. Товары DIDAR не используются.

## Ход работ

| Этап | Состояние |
|---|---|
| 1. Расширение PostgreSQL | локально (25.12.2026): миграция `00026_catalog_v2`, `templates.Checked.Save` пишет `value_base` и `product_attribute_options`, импорт ставит `unit_code` по тексту единицы; тесты `TestCatalogV2*` |
| 2. Преобразование 310 шаблонов | локально (25.12.2026): данные `schema: 2` (`attributes.json` с `unit`, `units.json`, `merges.json`, `bases/power-tools-power.json`); `templates.Parse` разворачивает базовые наборы, `Check` и `Show` знают `multi_enum`; импорт пишет `unit_code` и проверяет категорию набора; `make catalog-v2-convert`, `make catalog-v2-compare` → [compare.md](compare.md) |
| 3. Сохранение карточек и значений | локально (25.12.2026): значений характеристик нет ни на production, ни на одном локальном стенде (проверено только чтением; остановленные стенды — на копиях их томов во временных контейнерах, копии удалены) — переимпортировать нечего. Тесты: полный круг 00026 на карточках всех 8 пилотных шаблонов (по каждой карточке число значений до и после совпадает), отказ отката при `multi_enum`, отказ импорта новых файлов поверх старых списков без изменений данных |
| 4. Backend API | локально (26.12.2026): реестр типов `templates.Kind` (`kinds.go`: проверка, единица, число, значения, фильтр, вариант, условие, нужная клиенту возможность); `max_length` в файлах, импорте и проверке; в ответе шаблона `unit_code`, `quantity`, `max_length`; 409 `client_update_required` для `QURYLYS-Mobile/*` без `X-Qurylys-Features: multi_enum`; запросы `Checked.Save` берут списки типов из реестра (параметры `$n`) |
| 5. Next.js | принят 26.12.2026: поле `multi_enum` — флажки по одному на значение с подсказкой «Можно выбрать несколько» (`ProductFields.tsx`, `lib/characteristics.ts`: `chosen`, `toggle`, длина текста по `max_length`); `api.ts` — `unit_code`, `quantity`, `max_length`; сквозной сценарий формы отмечает флажки. Эталоны визуальных тестов не менялись |
| 6. Flutter | принят 26.12.2026 после ручной проверки на телефоне: поле `multi_enum` — флажки по одному на значение с подсказкой «Можно выбрать несколько» (`characteristic_fields.dart`); подсказки `characteristics.dart` повторяют сайт (`chosen`, `toggle`, `problems`, длина текста в символах по `max_length`, причины сервера `FieldProblem.reason`); `unit_code`, `quantity`, `max_length` в модели; заголовок `X-Qurylys-Features: multi_enum`, `User-Agent: QURYLYS-Mobile/1.1`, версия 1.1.0+2; сообщение на 409 `client_update_required`. `make templates-functional` сверяет подсказки Flutter с сервером на всех 310 шаблонах. APK стенда — `scripts/stand-apk.sh` |
| 7. Поиск и фильтры | локально (26.12.2026), вид каталога утверждён: API `f.`/`b.`/`min.`/`max.`/`u.` в `GET /products`, `GET /categories/<slug>/facets`, поиск по `searchable` (`products/filters.go`, [docs/catalog.md](../../catalog.md)); блок «Характеристики» на странице каталога (`CharacteristicFilters.tsx`, `lib/facets.ts`); Flutter — кнопка «Характеристики» в списке товаров и нижнее окно с пересчётом счётчиков (`characteristic_sheet.dart`, `catalog/data/facets.dart`, те же правила, что `lib/facets.ts`); нагрузочная проверка на 10 тыс. – 1 млн синтетических карточек ([performance.md](performance.md), `make perf-load perf-bench`): счётчики фасетов верны (324 проверки), регрессий нет; оптимизации внедрены (номера категорий массивом, фасеты сгруппированными запросами, поиск по индексам `pg_trgm` — миграция `00027_search_trgm`, внутри категории — гибридный поиск), ответы API те же; **принят 26.12.2026** (гибридный поиск и оптимизации утверждены; оставшиеся задачи PERF-1…4 — [performance.md](performance.md#технические-задачи-после-этапа-7)); инструменты — `make perf-load perf-bench perf-ab`, `scripts/perf.sh compare/same/table` |
| 8. Проверка 310 шаблонов | **закрыт 26.12.2026** ([stage-8.md](stage-8.md)): решения заказчика 1–11 ([stage-8-decisions.json](stage-8-decisions.json)); `make check-templates` (с `tools/audit.py`) — 0 ошибок, 0 содержательных замечаний ([templates-audit.md](templates-audit.md)); `make catalog-v2-compare` — отличий без утверждения нет; `make templates-functional` с шагом «Фильтры» — 310 из 310, все 1914 фильтров, 4052 случая Go = Next.js = Flutter, PostgreSQL 16 и 17 |
| 9. Регрессия бизнес-процессов | **закрыт 27.12.2026** ([stage-9.md](stage-9.md)): **57 сценариев из 57** [catalog-2.0-acceptance.md](../../testing/catalog-2.0-acceptance.md) — 48 проходом сайта (43 / 43, включая D7–D9 и C1, C2), 9 ручной приёмкой на Xiaomi (F1–F9 ✔); `make check-all` — 17 шагов без ошибок (backend 588 + 588 на PG16 и PG17, Next.js, Flutter, миграции 27 → 25 → 27, визуальные 66 + 66, сквозные 41); интеграционные тесты Flutter с backend 12 / 12; после исправлений `make test-flutter` 70 / 70; регрессий не найдено; стенд приёмки на постоянном томе, 310 шаблонов и 1497 характеристик; исправлены 9-6 («GTIN нет» в черновике, сайт), 9-7 (переход в категорию, Flutter), 9-9 (снимок после перезапуска, Flutter); мелкие замечания UI-1…UI-5 не исправлялись |
| 10. Репетиция на копии | **закрыт 27.12.2026** ([stage-10.md](stage-10.md)): копия production (схема 25, PostgreSQL 16.16), блокирующих замечаний 0; миграции 25 → 27 → 25 → 27 за доли секунды, 0 строк production изменено; импорт 310 шаблонов и 1497 характеристик, повторный — без изменений; старое приложение `eb3ea5d` на схеме 27 — 0 ошибок 5xx; откат 00026 с данными `multi_enum` отказывает; 0 соединений наружу; копия удалена. Заказчик утвердил 310 шаблонов, 1497 характеристик и 7 новых категорий; в файлах статус `approved` |
| 11. Развёртывание и откат | **11А** (локальная подготовка) — **закрыт 27.12.2026** ([stage-11.md](stage-11.md)); **11Б.1** (коммиты, push, PR, CI) — начат 27.12.2026; merge, deploy, Nginx, миграции и импорт на production, публикация APK — не начаты, каждый по отдельному разрешению |

Замечания:

- 26.12.2026, этап 5: на снимках формы в мобильной ширине закреплённая шапка сайта (`Header`) перекрывает верх раздела «Технические характеристики». Так было и до Catalog 2.0 (снимок «до» на коммите 1ba263f): шапка прилипает к верху экрана, а снимок части страницы делается после прокрутки. Работе с формой это не мешает: поля прокручиваются под шапку, как на других страницах. Шапка — общий компонент утверждённых страниц, менять её — отдельной задачей с согласованием.

Отличия от проекта на этапе 4:

- **Новой причины отказа `multi_enum_invalid` нет.** Причины переводят словари Next.js и Flutter; старые клиенты новую не поняли бы. Неизвестный или пустой код в значении `multi_enum` — прежняя `unknown_option`.
- **Код ответа** `client_update_required` — 409.
- **Реестр типов сохраняет прежние правила:** текст по-прежнему может быть вариантом (103 поля в шаблонах), фильтром — нет; условием показа — только список с одним значением.

Отличия от проекта на этапе 2:

- **Объединено 44 группы из 47** (140 кодов). В трёх группах значения те же, но идут в другом порядке: `instrument_power_supply` («Питание» измерительных инструментов), `adjustment_type` («Регулировка»), `drive_type` («Тип привода»). Объединение изменило бы порядок значений в части шаблонов; по решению заказчика они остаются раздельными (в `merges.tsv` — «не объединять»).
- **Базовый набор один:** `power-tools-power` (источник питания, мощность, напряжение аккумулятора) в 12 шаблонах электроинструмента, где эти поля стоят подряд. В 5 из них переопределены флаги и формулировка PDF поля «Питание». Другие кандидаты — 2–3 поля с разными флагами — выигрыша не дают.
- **Из этапа 4 перенесено:** проверка и показ `multi_enum` (`templates.Check`, `templates.Show`) — без неё данные этапа 2 нельзя проверить тестами. Защита старого Flutter (`client_update_required`) и новые поля API — по-прежнему этап 4.
- **Справочник единиц** хранится в `data/units.json` (для проверки без базы); тест `TestCatalogV2Units` сверяет его с `measure_units` строка в строку.
- Тесты, которые откатывают базу ниже 00026, загружают пилотные шаблоны со списками в одно значение (`singleLists`) — как до Catalog 2.0, на тех же 8 шаблонах, что и раньше; отказ отката при `multi_enum` проверяет `TestCatalogV2CardValues`.

Отличия от проекта, принятые на этапе 1: справочник единиц загружает миграция (без него нельзя заполнить `unit_code` и `value_base` у сохранённых строк), а не импорт шаблонов; у единиц только обозначения kk/ru, без полных названий (их пришлось бы придумывать без утверждения).

Решения заказчика по ходу работ:

- 26.12.2026, этап 8 закрыт: казахские названия «Өлшемдері, мм», «Жүйенің паспорт бойынша максималды биіктігі», «Паспорт бойынша конфигурациялар мен шектеулер» утверждены; текст «Конфигураций и ограничений по паспорту» — до 200 знаков (общий предел не меняется); паспортные данные лесов проверяет модератор при модерации карточки; разрешён этап 9.
- 26.12.2026, закрытие этапа 8 (отчёт принят, исправления первого круга утверждены; записаны в [stage-8-decisions.json](stage-8-decisions.json), пункты 8–10): «Размеры» разделены — `razmery_mm` «Размеры, мм / Өлшемдері, мм» в трёх шаблонах, где мм подтверждены PDF (капролон и фторопласт, цветной металлопрокат, комплектующие для плитки), `razmery` «Размеры / Өлшемдері» в остальных пяти, неподтверждённые единицы не назначаются; «Номинальное давление PN» — целое без единицы, с давлением в барах не приравнивается; «Строительные леса» — «Максимальная высота системы по паспорту» (число, м) и необязательное текстовое поле `konfiguratsii_i_ogranicheniya_po_pasportu` «Конфигурации и ограничения по паспорту»; 563 справочных замечания автоматически не исправляются.
- 26.12.2026, этап 8 (предварительная приёмка отчёта; [stage-8.md](stage-8.md), записаны в [stage-8-decisions.json](stage-8-decisions.json), их применяет `convert.py` и разрешает `compare.py`): в «Душевых поддонах и ограждениях» второе поле «Высота» — новая характеристика `enclosure_height_mm` «Высота ограждения / Қоршау биіктігі»; `ugol_gradusy` и `ugol` остаются раздельными, границы не расширяются; 16 текстовых полей с единицей только в одном языке приведены к PDF (вариант А); `shum_db_db` — «Уровень шума», единица дБ; «орбиталық»; «шыныпластик» и «тротуарлық» (коды и смысл значений прежние); «Высота системы по паспорту» остаётся числом в метрах.
- 25.12.2026, «Блоки питания и трансформаторы»: «Мощность, Вт/ВА» делится на `active_power_w` (Вт) и `apparent_power_va` (ВА), без пересчёта между ними; для типа «другое» обязательна только активная мощность, Вт.
- 25.12.2026: казахское название `apparent_power_va` — «Толық қуат»; единица ВА добавлена в справочник 53-й (величина `apparent_power`, базовая).
- 25.12.2026: шесть спорных списков (`tile_purpose`, `foam_purpose`, `asphalt_mixes_naznachenie`, `doorbells_closers_naznachenie`, `rebar_tools_naznachenie`, `engineering_polymers_naznachenie`) — `multi_enum`; значения не добавляются (в том числе «гибка»). Итого 81 `multi_enum`, 25 `enum`.
- 25.12.2026: `active_power_w` и `apparent_power_va` оба остаются вариантом товара, как прежнее `moschnost_vt_va`.
- 26.12.2026, этап 7: вид каталога утверждён (блок «Характеристики» под фильтрами, основные сразу, остальные по ссылке, на телефоне — кнопкой); фильтры по характеристикам делаются и во Flutter.
- 26.12.2026, приёмка этапа 6: поддержка множественного выбора во Flutter утверждена; единая проверка 310 шаблонов (сервер, Next.js, Flutter) и защита от старых версий приложения сохраняются; ручная проверка на телефоне пройдена; разрешён этап 7, фильтры — с учётом решений KASPIGOODS, вид каталога — после утверждения.
- 26.12.2026, приёмка этапа 5: множественный выбор — флажки с подсказкой на казахском и русском; дизайн сайта, порядок разделов и остальных полей не меняются; разрешён этап 6 (Flutter) с тестовым APK для телефона.
- 25.12.2026, приёмка этапа 2: преобразование 310 шаблонов, 44 объединения и 81 список `multi_enum` утверждены; группы `instrument_power_supply`, `adjustment_type`, `drive_type` остаются раздельными с прежним порядком значений; названия «Активті қуат» и «Толық қуат» утверждены; `merges.json` хранится для будущих синонимов; команды `catalog-v2-convert` и `catalog-v2-compare` сохраняются.

## Материалы

| Файл | Содержание |
|---|---|
| [audit.md](audit.md) | Аудит KASPIGOODS и QURYLYS и выбор решений (предварительно принят) |
| этот файл | План из 11 этапов, ER-диаграмма, правила, примеры, миграция и совместимость, проверка шаблонов |
| [merges.tsv](merges.tsv) | Объединения характеристик: 44 объединены, 6 не объединяются (с причинами) |
| [units.tsv](units.tsv) | Справочник единиц измерения: 53 единицы, 37 величин |
| [compare.md](compare.md) | Этап 2: сравнение 310 шаблонов формата 1 и 2 поле в поле (`make catalog-v2-compare`) |
| [tools/](tools/) | `convert.py` — преобразование формата 1 в 2, `compare.py` — сравнение, `decisions.py` — решения этапа 8, `audit.py` — проверка содержания (этап 8) |
| [stage-8.md](stage-8.md), [templates-audit.md](templates-audit.md), [stage-8-decisions.json](stage-8-decisions.json) | Этап 8: отчёт, замечания проверки содержания, решения заказчика |
| [multi-enum.tsv](multi-enum.tsv) | Списки значений: 81 → multi_enum (из них 6 по решению от 25.12.2026), 25 остаются enum (с причинами) |

Все списки построены автоматически из `backend/internal/templates/data` схемы 1 (310 шаблонов, 1595 характеристик), а затем проверены вручную. Теперь они — входные данные конвертера `tools/convert.py` (`make catalog-v2-convert`); результат сверяет `tools/compare.py` (`make catalog-v2-compare`).

## 1. Итог

| | Сейчас | После |
|---|---|---|
| Шаблоны | 310 (311 позиций PDF) | 310: те же поля, обязательность, условия и списки значений |
| Характеристики в словаре | 1595 | 1497 (−102 после объединения 44 групп, +1 после разделения «Вт/ВА», +3 на этапе 8: «Высота ограждения», «Размеры, мм», «Конфигурации и ограничения по паспорту») |
| Единицы | свободный текст, 52 варианта | справочник `measure_units`: 53 кода, 37 величин |
| Типы | text, integer, number, boolean, enum, groups | + multi_enum (81 характеристика) |
| Фильтры по характеристикам | нет | `filter = primary/secondary` из шаблонов, с пересчётом единиц |
| Базовые наборы | нет | подключаются явно: `include` с переопределением флагов |
| Таблицы | — | +2 (`measure_units`, `product_attribute_options`); изменяются `attributes`, `attribute_options`, `product_attribute_values` (только добавление) |

## 2. План из 11 этапов

Каждый этап — отдельный PR в `feature/catalog-v2`, с проверками, указанными в столбце «Готово, когда». Миграция, импорт шаблонов и deploy выполняются только по отдельному разрешению.

| № | Этап | Что делается | Готово, когда | Нужно ли |
|---|---|---|---|---|
| 1 | Расширение PostgreSQL | Миграция `00026_catalog_v2` (раздел 3.2): только добавление. Down удаляет только добавленное. Существующие данные не меняются, кроме новых колонок | `make test` на PG16 и PG17 (CI); проверка Up → Down → Up на копии с данными; отпечаток таблиц до/после совпадает, кроме новых колонок | обязательно |
| 2 | Преобразование 310 шаблонов | JSON `schema: 2`: `unit` вместо текста единицы, переименования из `merges.tsv` (файл `data/merges.json`, старый → новый код), `multi_enum` по `multi-enum.tsv`, базовые наборы `data/bases/*.json` с `include`. Подписи kk/ru, опции, `required`, `show_if`, `filter`, `variant` — без изменений | Отчёт «до/после» по каждому шаблону: различия только утверждённые (раздел 8) | обязательно |
| 3 | Сохранение карточек и значений | Пересчёт `value_base` и заполнение `product_attribute_options` для существующих значений — в миграции; переимпорт локальных стендов. На production значений 0 | Число значений до и после совпадает; ни одна карточка не потеряла значение | обязательно |
| 4 | Backend API | `templates.Check` и `CheckProduct`: multi_enum, `max_length`, `value_base`; `Checked.Save` пишет опции в той же транзакции; в ответе шаблона новые поля, старые остаются; реестр типов (раздел 10) | Go-тесты: все старые проходят без правок; новые — на multi_enum, единицы, совместимость | обязательно |
| 5 | Next.js | `features/product-form`: поле множественного выбора; `lib/characteristics.ts` повторяет Check; `api.ts` — новые поля. Вид формы — снимки «до/после» на согласование | `npm test`, `check-frontend`, `test:visual` (эталоны не перезаписываются) | обязательно |
| 6 | Flutter | `product_form`: множественный выбор, `characteristics.dart`, заголовок `X-Qurylys-Features: multi_enum`; новая версия приложения | `flutter test`, сборка APK, ручная проверка на телефоне | обязательно |
| 7 | Поиск и фильтры | `GET /products`: `f.<код>`, `min.<код>`, `max.<код>`, `u.<код>`, `b.<код>` (только `filter ≠ none`, только публичные карточки); `GET /categories/:slug/facets`; поиск `q` по searchable-значениям. Панель фильтров на странице каталога — отдельным согласованием дизайна | Интеграционные тесты фильтров и фасетов; `EXPLAIN` на копии; публичный показ — только через `public_offers` | полезно |
| 8 | Проверка 310 шаблонов | Новые проверки в `check-templates` и `templates-functional` (раздел 9) | `make templates-review check-templates templates-functional` — 0 замечаний | обязательно |
| 9 | Регрессия бизнес-процессов | Заявка поставщика → модерация MRX → карточка → предложение (`make flow`); SA; N3 и `products_details_guard`; T1; опт, упаковки, НДС; фото | `make check-all` и Flutter-тесты зелёные | обязательно |
| 10 | Репетиция на копии | `make prod-rehearsal`: копия production (PG16) → миграция → импорт шаблонов v2 → отпечатки → Down → сверка | Отпечатки таблиц до и после отката совпадают | обязательно |
| 11 | Развёртывание и откат | Раздел 7.4 | Чек-лист выполнен, откат отрепетирован на этапе 10 | обязательно |

Порядок 1 → 2 → 3 → 4 → 8 обязателен: без проверенных шаблонов нет смысла трогать клиенты. Этапы 5 и 6 идут параллельно. Этап 7 можно отложить, не ломая остального.

## 3. Целевая структура PostgreSQL

### 3.1 ER-диаграмма (каталог; таблицы вне каталога не показаны)

Колонки, отмеченные `NEW`, добавляются. Остальные — как в схеме 25.

```mermaid
erDiagram
  categories {
    bigint id PK
    bigint parent_id FK
    text slug UK
    text name_kk
    text name_ru
    int sort_order
    bool is_active
    int version
  }
  measure_units {
    text code PK "NEW table"
    text quantity "length, mass, power..."
    text name_kk
    text name_ru
    text symbol_kk
    text symbol_ru
    numeric to_base "> 0"
    bool is_base "one per quantity"
  }
  attributes {
    bigint id PK
    text code UK
    text name_kk
    text name_ru
    text value_type "+ multi_enum"
    text unit_kk "kept, filled from unit"
    text unit_ru "kept, filled from unit"
    text unit_code FK "NEW"
    int max_length "NEW, text only"
    numeric min_value
    numeric max_value
    text managed
  }
  attribute_options {
    bigint id PK
    bigint attribute_id FK
    text code
    text name_kk
    text name_ru
    int position
    bool is_active
  }
  attribute_templates {
    bigint id PK
    text code UK
    text name_kk
    text name_ru
    text managed
  }
  attribute_template_versions {
    bigint id PK
    bigint template_id FK
    int version
    text status "draft active archived"
    text_arr units
    text_arr packages
    bool gtin_optional
    timestamptz published_at
  }
  template_attributes {
    bigint version_id PK
    bigint attribute_id PK
    int position
    bool required
    text filter "none primary secondary"
    bool searchable
    bool variant
    bigint show_if_attribute_id FK
    text_arr show_if_options
  }
  category_templates {
    bigint category_id PK
    bigint template_id FK
  }
  products {
    bigint id PK
    bigint category_id FK
    bigint template_version_id FK
    bigint brand_id FK
    text name_kk
    text name_ru
    text unit "sale unit"
    text gtin UK
    bool needs_review
  }
  product_attribute_values {
    bigint product_id PK
    bigint attribute_id PK
    text value "canonical text, API format"
    numeric value_number "in attribute unit"
    numeric value_base "NEW, in base unit"
  }
  product_attribute_options {
    bigint product_id PK "NEW table"
    bigint attribute_id PK
    bigint option_id PK
  }
  catalog_requests {
    bigint id PK
    bigint category_id FK
    bigint template_version_id FK
    jsonb characteristics "code -> text, unchanged"
  }
  offers {
    bigint id PK
    bigint product_id FK
    bigint supplier_company_id FK
    bigint price_tiyn
  }

  categories ||--o{ categories : parent_id
  categories ||--o| category_templates : category_id
  attribute_templates ||--o{ category_templates : template_id
  attribute_templates ||--o{ attribute_template_versions : template_id
  attribute_template_versions ||--o{ template_attributes : version_id
  attributes ||--o{ template_attributes : attribute_id
  template_attributes |o--o{ template_attributes : show_if
  measure_units |o--o{ attributes : unit_code
  attributes ||--o{ attribute_options : attribute_id
  categories ||--o{ products : category_id
  attribute_template_versions |o--o{ products : template_version_id
  products ||--o{ product_attribute_values : product_id
  attributes ||--o{ product_attribute_values : attribute_id
  product_attribute_values ||--o{ product_attribute_options : "product_id, attribute_id"
  attribute_options ||--o{ product_attribute_options : "option_id, attribute_id"
  attribute_template_versions |o--o{ catalog_requests : template_version_id
  products ||--o{ offers : product_id
```

`brands`, `product_images`, `product_image_links`, `offer_price_tiers`, `catalog_request_offers`, `catalog_request_images` и `company_brands` не меняются (см. [audit.md](audit.md), 4.1).

### 3.2 Изменения схемы

| Объект | Изменение | Ограничения | Заполнение |
|---|---|---|---|
| `measure_units` | новая таблица | `code ~ '^[a-z0-9_]+$'`; `quantity ~ '^[a-z_]+$'`; `to_base > 0`; уникальный индекс `(quantity) WHERE is_base`; CHECK `NOT is_base OR to_base = 1`; подписи kk/ru не пустые | Данные из `units.tsv` загружает `admin import-templates` (как и словарь), не миграция |
| `attributes.unit_code` | + `text NULL REFERENCES measure_units ON DELETE RESTRICT` | CHECK: `unit_code` только у integer, number, groups | Импорт по `unit` из JSON. Для существующих строк — по тексту `unit_ru` в миграции |
| `attributes.max_length` | + `integer NULL` | CHECK: только у text, 1…200 | NULL — действует общий предел 200 |
| `attributes_type_valid` | + `'multi_enum'` | `attributes_range_valid` и `attributes_unit_valid` не меняются (multi_enum без единицы и диапазона) | — |
| `attribute_options` | + `UNIQUE (id, attribute_id)` | Нужен для составного FK | — |
| `product_attribute_values.value_base` | + `numeric NULL` | CHECK `value_base IS NULL OR value_number IS NOT NULL` | Миграция: `value_number × to_base` по единице характеристики |
| `product_attribute_options` | новая таблица | PK `(product_id, attribute_id, option_id)`; FK `(product_id, attribute_id)` → `product_attribute_values` ON DELETE CASCADE; FK `(option_id, attribute_id)` → `attribute_options (id, attribute_id)` ON DELETE RESTRICT; индекс `(attribute_id, option_id)` | Миграция: из `value` для enum (на production 0 строк) |
| Индексы фильтров | `product_attribute_values (attribute_id, value_base) WHERE value_base IS NOT NULL`; `(attribute_id, value_number)` | — | — |

Не меняются: `products`, `offers`, `catalog_requests`, `template_attributes`, `attribute_template_versions`, `category_templates`, `categories`, `brands`, все триггеры N3. Таблицы не удаляются, данные не удаляются.

Поля `unit_kk/unit_ru` остаются: их читают старые клиенты. При импорте они заполняются символом единицы из справочника. Расхождение текста и справочника отклоняет `check-templates`.

## 4. Объединение характеристик ([merges.tsv](merges.tsv))

Правило: совпадения названия недостаточно. Объединяются только характеристики, у которых совпадает **всё** перечисленное:

1. Название ru и kk (после приведения регистра и «ё»).
2. Тип.
3. Единица (ru и kk).
4. Min и max.
5. Список значений: коды и подписи kk/ru, в том же порядке смысла.
6. Объединяемые коды не встречаются вместе в одном шаблоне.
7. Источник в PDF (`source`) — тот же признак.
8. Решение подтверждено вручную. Утверждаете вы.

Итог:
- **47 групп предложено, 44 объединены на этапе 2** (140 кодов заменены, словарь меньше на 102), 3 оставлены раздельными по решению заказчика: порядок значений различается. Список: [merges.tsv](merges.tsv), результат — `data/merges.json`.
  - 9 числовых характеристик: длина, ширина, толщина, мощность, объём, рабочая длина. Пример: `dlina_mm` → `length_mm`, `tolschina_mm` → `thickness_mm`, `moschnost_vt` → `power_w`.
  - 38 списков, повторённых в шаблонах под кодом `<шаблон>_<поле>`. Пример: 7 кодов `*_stepen_bleska` → `gloss_level`; 18 кодов `*_pokrytie` → `metal_coating`.
  - У семи разных «Материалов» разные списки, поэтому они дают 7 отдельных характеристик, а не одну.
- **Новые коды** — английские, проверены на отсутствие в словаре. Для числовых сохраняется самый используемый существующий код.
- **Отклонено 3:**
  - `height_mm`/`vysota_mm` — в шаблоне `shower-trays-enclosures` это разные высоты (поддона и ограждения);
  - `drill_diameter_mm`/`diametr_mm` — разные допустимые значения (0,01–2000 и от 0,001 без верхней границы), объединение изменило бы проверку;
  - `razmer`/`razmer_2` — разные подписи kk («Өлшемі» и «Өлшемі, мм»).
- **Не объединяются, но становятся сравнимыми через единицу:** одна величина в разных единицах (`length_mm` и `dlina_m`, `power_w` и `moschnost_kvt`, `volume_ml` и `obem_l`). Код и подпись остаются, `value_base` приводит значения к метру, ватту, кубометру.
- **Похожие, но разные (решения не требуется):**
  - `interior_exterior_use` («Назначение»: внутр./наруж./оба/другое) и `work_location` («Место применения» без «другое»);
  - `sanitary_fitting_material` и `faucet_body_material` — одинаковые списки под разными названиями.

  Объединять их — значит менять подписи полей, поэтому без отдельного решения не объединяются.

Как объединение применяется: в `template_attributes` меняется только `attribute_id`. Позиция, `required`, `filter`, `searchable`, `variant` и `show_if` остаются у использования в шаблоне. Объединённые характеристики в условиях `show_if` не участвуют (проверено скриптом).

## 5. Справочник единиц ([units.tsv](units.tsv))

- **53 единицы, 37 величин.** У каждой величины одна базовая единица с множителем 1: длина — м, площадь — м², объём — м³, масса — кг, мощность — Вт, время — с, расход — м³/ч и т. д. Секунда и кубометр добавлены как базовые: в шаблонах их пока нет. ВА (полная мощность) — отдельная величина по решению от 25.12.2026, Вт и ВА не пересчитываются.
- **Пересчёт** только умножением на `to_base` (`NUMERIC`, без float). Сдвигов нет: °C хранится как есть, а К в шаблонах — это цветовая температура, отдельная величина.
- **Разные величины не смешиваются**, даже если единица выглядит похоже: об/мин, ход/мин, уд/мин, кол/мин; г/м² и л/м²; мес. — отдельно от времени (месяц нельзя точно перевести в секунды).
- **Нормализация текста:** «градусы» → «°» (1 характеристика, `ugol_gradusy`).
- **«Вт/ВА»** (`moschnost_vt_va`) разделено по решению от 25.12.2026 на `active_power_w` (Вт) и `apparent_power_va` (ВА), без пересчёта.
- **30 числовых характеристик без единицы** — счётчики и безразмерные величины (число зубьев, PN, модуль крупности). Им единица не нужна.
- **Единицы продажи** (`products.unit`: штука, мешок, м²…) — другое понятие и в справочник не входят. Списки `products_unit_valid` и `UNITS` не меняются.

## 6. multi_enum ([multi-enum.tsv](multi-enum.tsv))

Отбор: 106 списков, у которых по названию у товара может быть несколько значений одновременно (назначение, основание, материал обработки, применение…). Каждый просмотрен вручную. Остальные 776 списков — это тип, вид, класс или цвет, они остаются enum.

| Решение | Число | Примеры |
|---|---|---|
| multi_enum | 81 | `drill_purpose` (бетон, металл, дерево); `cutting_discs_naznachenie` (металл + нержавеющая сталь); `substrate` — общий для 6 шаблонов после объединения; `sealants_naznachenie`; `welding_consumables_tip_zaschitnoy_sredy` |
| оставить enum | 25 | Тип, класс, поверхность (`brick_purpose`, `klass_primeneniya`, `tile_surface`); списки, где сочетание уже есть отдельным значением («для внутренних и наружных работ», «ручной и машинный»); `welding_protection_tip_zaschity` — от него зависит `show_if` |

Правила multi_enum:

- **Значения не меняются.** Составные опции вроде «камень и бетон» или «универсальный» сохраняются. Отключить их можно только отдельным решением, флагом `is_active = false`: старые значения при этом остаются.
- **Формат значения** — коды через запятую, отсортированы по позиции опции, без повторов (`metall,nerzhaveyuschaya_stal`). Запятая в кодах невозможна по CHECK `attribute_options_code_valid`.
- **Обязательность:** поле `required` — выбрана хотя бы одна опция.
- **Ограничения:** multi_enum не может быть `variant` (у вариантов одно значение) и не может быть источником `show_if`. Для всех 81 это уже так — проверено.
- **Текстовые поля** «совместимость» и «комплектность» (35) остаются text: в PDF у них нет списков значений, придумывать значения не буду.

## 7. Миграция, сохранение данных и совместимость

### 7.1 Данные

- **Production сейчас:** 363 категории, 125 брендов, 9 компаний, 7 пользователей, 18 карточек (1 настоящая, 17 демо), 30 предложений; шаблонов и значений характеристик 0.
  - Миграция их не трогает: только новые колонки, таблицы и CHECK, ни одного `UPDATE` существующих колонок.
  - Проверка — отпечаток (число строк и md5 содержимого) всех таблиц до и после, в репетиции и на production.
- **Старые коды характеристик:** на production их нет. На локальных стендах, где шаблоны уже импортированы, старые характеристики остаются в базе (FK `RESTRICT`, ничего не удаляется) и продолжают обслуживать старые версии шаблонов. Новые версии ссылаются на объединённые коды.
- **Карточки и заявки по старой версии шаблона** читаются и проверяются по своей версии (`templates.AtVersion`), как сейчас. Опубликованные версии не меняются.

### 7.2 Backend API

| Что | Старый клиент | Новый клиент |
|---|---|---|
| `GET /categories/:id/template` | Те же поля (`unit_kk`, `unit_ru`, `type`, `options`…); новые поля игнорируются | `unit_code`, `quantity`, `max_length`, `type: multi_enum` |
| Значения характеристик в заявках и карточках | `map[string]string`, без изменений | То же; multi_enum — `"a,b"` |
| `GET /products` | Старые параметры без изменений | + `f.`, `min.`, `max.`, `u.`, `b.` |
| Новые маршруты | — | `GET /categories/:slug/facets` |
| Ошибки | Коды ошибок прежние | + `multi_enum_invalid`, `client_update_required` |

### 7.3 Next.js и Flutter

- **Next.js** разворачивается вместе с API (один SHA в `deploy.sh`), разрыв версий — секунды. Неизвестные поля ответа игнорируются (TypeScript-типы расширяются, а не меняются).
- **Flutter старой версии (1.0.0+1)** не знает multi_enum и показал бы вместо него текстовое поле. Защита:
  - новое приложение отправляет `X-Qurylys-Features: multi_enum`;
  - если клиент `QURYLYS-Mobile/*` не прислал этот заголовок, шаблон с multi_enum возвращается с ошибкой `client_update_required`, и старое приложение показывает «Ошибка, повторите»;
  - шаблоны без multi_enum старое приложение заполняет как раньше;
  - новую версию приложения выпускать до импорта шаблонов на production.
- **Проверки в трёх местах** (Go, TS, Dart): общий набор случаев `testdata/characteristics-cases.json` для всех трёх — как уже сделано для groups.

### 7.4 Развёртывание и откат (этап 11, каждый шаг — по разрешению)

1. Слить `feature/catalog-v2` в `main` → CI (PG16/PG17, `registry-preflight`) → образы GHCR.
2. `deploy.sh`: копия БД `pre-<sha>` → миграция 00026 → API → web. Отпечатки таблиц до и после.
3. Выпуск мобильного приложения с поддержкой multi_enum.
4. После утверждения шаблонов: `admin import-templates` (сначала пробный прогон с отчётом), затем публикация.
5. **Откат до шага 4:** образы предыдущего SHA + `goose down` 00026. Удаляются только новые колонки и таблицы, данных в них нет.
6. **Откат после шага 4:** снять шаблоны v2 с публикации (архив версии): [deploy/sql/catalog-v2-templates-off.sql](../../../deploy/sql/catalog-v2-templates-off.sql), проверка — `make prod-rollback-check` ([stage-11.md](stage-11.md), раздел 4). Карточки, заполненные по v2, сохраняются со своей версией. Down миграции — только после выгрузки `product_attribute_options` и пересчёта, по отдельному решению.

## 8. Примеры карточек до и после

Значения взяты из реальных шаблонов; товары условные. «До» — как сейчас хранит `product_attribute_values` (и `catalog_requests.characteristics`), «после» — то же плюс новые колонки и строки.

**1. Отрезной диск по металлу и нержавейке 125×22,23×1,0** (шаблон 004 `cutting-discs`)

| До: код = value | После: код = value | value_number | value_base | product_attribute_options |
|---|---|---|---|---|
| `cutting_discs_naznachenie` = `metall` — нержавейку указать нельзя, только одно значение | `cutting_discs_naznachenie` = `metall,nerzhaveyuschaya_stal` (multi_enum) | — | — | metall, nerzhaveyuschaya_stal |
| `naruzhnyy_diametr_mm` = `125` | без изменений | 125 | 0.125 (м) | — |
| `posadochnyy_diametr_mm` = `22.23` | без изменений | 22.23 | 0.02223 | — |
| `tolschina_mm` = `1` | `thickness_mm` = `1` (объединение) | 1 | 0.001 | — |
| `dopustimye_oboroty_ob_min` = `12200` | без изменений, единица `rpm` | 12200 | 12200 | — |
| `cutting_discs_material_diska` = `abraziv` | без изменений | — | — | abraziv |

**2. Грунтовка глубокого проникновения, канистра 10 л** (071 `primers`)

| До | После | value_base | options |
|---|---|---|---|
| `primers_tip` = `glubokogo_proniknoveniya` | без изменений | — | glubokogo_proniknoveniya |
| `primers_naznachenie` = `dlya_vnutrennikh_i_naruzhnykh_rabot` | `interior_exterior_use` = то же (объединение, enum) | — | dlya_vnutrennikh_i_naruzhnykh_rabot |
| `primers_osnovanie` = `beton` — одно основание | `substrate` = `beton,kirpich,gazobeton` (объединение + multi_enum) | — | beton, kirpich, gazobeton |
| `raskhod_l_m2` = `0.2` | без изменений, единица `l_m2` | 0.2 | — |
| `vremya_vysykhaniya_ch` = `2` | без изменений, единица `h` | 7200 (с) | — |

**3. Краска интерьерная акриловая матовая** (230 `interior-paints`)

| До | После | value_base |
|---|---|---|
| `interior_paints_osnova` = `akrilovaya` | `paint_base` = `akrilovaya` | — |
| `interior_paints_osnovanie` = `gipsokarton` | `substrate` = `beton,gipsokarton,kirpich` (multi_enum) | — |
| `interior_paints_stepen_bleska` = `matovaya` | `gloss_level` = `matovaya` | — |
| `raskhod_g_m2` = `150` | без изменений, единица `g_m2` | 0.15 (кг/м²) |
| `tsvet_ili_baza`, `obem_ili_massa_tary`, `stoykost_k_mytyu` (text) | без изменений | — |

Фильтр «основание: гипсокартон» в категориях красок и грунтовок работает по одному коду `substrate`. Раньше это было шесть разных характеристик.

**4. Керамогранит 600×600×10, для пола** (170 `ceramic-tiles`)

| До | После | value_base |
|---|---|---|
| `tile_type` = `porcelain` | без изменений | — |
| `length_mm` = `600`, `width_mm` = `600`, `thickness_mm` = `10` | без изменений | 0.6, 0.6, 0.01 (м) |
| `tile_purpose` = `floor` | multi_enum (решение от 25.12.2026): можно `floor,steps` | — |
| `pack_area_m2` = `1.44` | без изменений, единица `m2` | 1.44 |

Единица продажи `m2`, упаковка `box` и `pallet`, предложения поставщиков — без изменений.

**5. Шуруповёрт аккумуляторный 18 В** (060 `screwdrivers`; поля питания берутся из базового набора)

```json
// до: data/060-screwdrivers.json
{"attribute": "power_source", "required": true, "filter": "primary", ...},
{"attribute": "battery_voltage_v", "required": true, "filter": "primary", "variant": true,
 "show_if": {"attribute": "power_source", "in": ["battery"]}},
{"attribute": "power_w", "required": true, "filter": "primary", "variant": true,
 "show_if": {"attribute": "power_source", "in": ["mains"]}},
...
// после: data/bases/power-tools-power.json — набор категории power-tools
{"code": "power-tools-power", "category": "power-tools", "attributes": [
  {"attribute": "power_source", "required": true, "filter": "secondary", "variant": true},
  {"attribute": "battery_voltage_v", "required": true, "filter": "secondary", "variant": true,
   "show_if": {"attribute": "power_source", "in": ["battery"]}},
  {"attribute": "power_w", "required": true, "filter": "secondary", "variant": true,
   "show_if": {"attribute": "power_source", "in": ["mains"]}}]}
// после: 060-screwdrivers.json
{"include": "power-tools-power",
 "override": {"power_source": {"filter": "primary", "variant": false},
              "battery_voltage_v": {"filter": "primary"}, "power_w": {"filter": "primary"}}},
{"attribute": "torque_nm", ...}
```

Значения карточки те же: `power_source=battery`, `battery_voltage_v=18` (`value_base` 18 В), `torque_nm=60`, `chuck_type=keyless`, `battery_capacity_ah=4`. Развёрнутая версия шаблона совпадает с текущей поле в поле, флаги переопределены. Набор можно подключать только в шаблонах категорий-потомков `power-tools` (16–17 шаблонов из 25).

**6. Бур SDS-plus по бетону 10×160** (001 `drill-bits`)

| До | После | value_base |
|---|---|---|
| `drill_supply_form` = `single` | без изменений (enum; от него зависят `show_if` и `variant`) | — |
| `drill_purpose` = `concrete` | `drill_purpose` = `concrete` (multi_enum; можно `concrete,metal` для универсального) | — |
| `drill_diameter_mm` = `10` | без изменений (не объединяется с `diametr_mm`, раздел 4) | 0.01 (м) |
| `working_length_mm` = `100`, `total_length_mm` = `160` | без изменений | 0.1, 0.16 |
| `shank_type` = `sds_plus` | без изменений | — |

**7. Кабель ВВГнг(А)-LS 3×2,5, бухта 100 м** (191 `cables-wires`)

`core_groups` = `3×2.5` (groups, единица `mm2`) — формат и правила T10 без изменений. Без изменений также `conductor_material=copper`, `coil_length_m=100` (`value_base` 100 м). Единица продажи `m`, упаковка `coil`.

## 9. Автоматическая проверка всех 310 шаблонов

Добавляется к `make templates-review check-templates templates-functional`. Запускается в CI на каждом PR ветки.

| № | Проверка | Ошибка, если |
|---|---|---|
| 1 | Сохранность | Развёрнутый шаблон v2 отличается от текущего v1 чем-то кроме утверждённого: переименование из `merges.json`, тип из `multi-enum.tsv`, `unit_code`. Сравниваются позиция, `required`, `filter`, `searchable`, `variant`, `show_if`, опции (код, kk, ru, порядок), min/max, подписи, `units`, `packages`, `gtin_optional` |
| 2 | Количество | Шаблонов ≠ 310; позиций PDF ≠ 311; категория шаблона не найдена |
| 3 | Объединения | Объединяемые коды различаются по признакам раздела 4; два кода из одной группы в одном шаблоне; старый код остался в шаблоне |
| 4 | Единицы | `unit` не из справочника; `unit_ru/unit_kk` не совпадает с символом; величина без единственной базовой; `to_base ≤ 0` |
| 5 | multi_enum | Используется как `variant` или как источник `show_if`; нет опций; тип не из утверждённого списка |
| 6 | Базовые наборы | `include` в шаблоне категории, не являющейся потомком категории набора; `override` или `exclude` ссылается на поле не из набора; поле есть и в наборе, и в шаблоне; разворот недетерминирован (два прогона дают разный результат) |
| 7 | Условия | `show_if` ссылается на поле вне шаблона или на значение не из списка; поле зависит от скрытого поля по цепочке |
| 8 | Функциональная | Для каждого шаблона генерируются минимальная и полная корректные карточки и по одной некорректной на каждое правило. Go `Check`, TS и Dart дают одинаковый результат (общий файл случаев) |
| 9 | Импорт | Пробный импорт v2 в пустую базу и в базу с v1: отчёт без проблем; повторный импорт ничего не меняет |
| 10 | Фильтры | Для каждого поля с `filter ≠ none` строится запрос фильтра; числа с единицей дают одинаковый результат в единице поля и в базовой |

## 10. Расширяемость и будущие синонимы

- **Новый тип характеристики** добавляется без переработки архитектуры:
  - в Go — одна реализация интерфейса реестра типов `templates.Kind` (`Normalize`, `Number`, `Options`, `Filter`);
  - в БД — значение в CHECK `attributes_type_valid`;
  - в клиентах — виджет поля.
- **Хранение не меняется:** каноничный текст в `value` плюс производные колонки (`value_number`, `value_base`, `product_attribute_options`). Если новому типу понадобится своя производная (например, диапазон), это отдельная таблица по образцу `product_attribute_options`, а не новый механизм.
- **Синонимы** — позже, отдельной миграцией, без изменения уже созданных таблиц:
  - `attribute_synonyms (attribute_id, locale, text)` и `attribute_option_synonyms (option_id, locale, text)`, как в KASPIGOODS;
  - нужны для поиска («болгарка» → УШМ) и будущего импорта;
  - стабильные `id` и коды характеристик и опций — основа для этого, поэтому коды после утверждения не переименовываются;
  - `merges.json` (старый код → новый) станет первым источником синонимов кодов.

## 11. Что нужно утвердить

1. План из 11 этапов (раздел 2) и структуру базы (раздел 3).
2. 47 объединений из `merges.tsv` и отказ по 3.
3. Справочник единиц `units.tsv` и решение по «Вт/ВА».
4. 75 характеристик multi_enum и решения по 6 спорным из `multi-enum.tsv`.
5. Защиту старого мобильного приложения через `client_update_required`.
