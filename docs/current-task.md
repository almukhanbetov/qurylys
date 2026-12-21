# Текущая задача

Только текущее состояние. История — [task-history.md](task-history.md).

- **Задача:** развитие товарного каталога, этап 1 — шаблоны характеристик. Решения и этапы — [decisions/catalog-templates.md](decisions/catalog-templates.md), аудит — [plans/product-templates/audit.md](plans/product-templates/audit.md).
- **Ветка:** `feature/catalog-templates` от `main` 2d12af8. Кабинет SA в ней не меняется.
- **Состояние на 21.12.2026.**
  - Сделано локально: миграция 00023, модуль `internal/templates`, семь пилотных шаблонов, импорт, `GET /categories/:id/template`, тесты. Описание — [catalog.md](catalog.md), «Шаблоны характеристик».
  - Production: релиз `2d12af8`, схема 22. Миграция 00023 и шаблоны туда не загружались.
- **Ждёт заказчика:**
  - утвердить казахские названия и списки значений — [templates-review.md](plans/product-templates/templates-review.md); до этого шаблоны имеют статус `draft` и на production не загружаются;
  - разрешить слияние PR, затем отдельно миграцию 00023 и деплой.
- **Следующий шаг:** этап 2 — динамическая форма, проверка на сервере и модерация. До него нужно решить, в каких категориях разрешён товар без GTIN и кто в компании создаёт товар ([открытые вопросы](decisions/catalog-templates.md)).
- **Рядом, не слито:**
  - `chore/dev-automation` — скрипты проверок и `docs/development.md`;
  - `ci/local-images-ghcr` — локальные образы из GHCR;
  - загрузка документов SA по D1–D6 — [plans/sa-verification-documents.md](plans/sa-verification-documents.md), не начата.
- **Ограничения:**
  - существующие товары, предложения, категории и данные сохранять; дублирующие категории не создавать;
  - слияние, деплой и миграции на production — только с отдельного разрешения;
  - роли production-пользователей не менять.
