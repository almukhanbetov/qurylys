# Текущая задача

Только текущее состояние. История — [task-history.md](task-history.md), порядок проверок — [development.md](development.md) (ветка `chore/dev-automation`).

- **Задача:** кабинет SA, этап 2 — управление пользователями и компаниями. План и решения — [plans/sa-user-company-management.md](plans/sa-user-company-management.md).
- **Ветка:** `feature/sa-user-company-management`, обновлена от `main` 7d1144e. Рядом:
  - `chore/dev-automation` — скрипты проверок, стоит поверх этой ветки;
  - `ci/local-images-ghcr` — ещё не создана.
- **Состояние на 21.12.2026.**
  - Этапы 1 и 2 сделаны, визуальная и функциональная приёмка пройдена.
  - Очередь MRX больше не падает с 500 на заявке без БИН, города или названия.
  - SA с ролью MRX видит предупреждение перед созданием и правкой компании.
  - Инструкция по второму MRX — [plans/sa-stage2-deploy.md](plans/sa-stage2-deploy.md), раздел 8.
- **Проверки:** `make check-all` на окончательном коммите — результат в отчёте заказчику и в `.work/reports/`.
- **Открытые вопросы:** если на production один MRX, заявки компаний, которые он создал или правил как SA, ждут второго MRX. Роли назначает заказчик.
- **Ждут разрешения заказчика:**
  - слияние PR;
  - деплой по [plans/sa-stage2-deploy.md](plans/sa-stage2-deploy.md);
  - миграции 00021 и 00022 на production.
- **Следующий шаг:**
  1. PR `feature/sa-user-company-management` → `main` (подготовлен, без слияния).
  2. Ветка `ci/local-images-ghcr`:
     - `rehearse-migration.sh` → PostgreSQL 16 из GHCR;
     - `compose.yml` → PostgreSQL 17 из GHCR;
     - Nginx в список зеркал.
  3. Отдельная ветка: загрузка документов SA по решениям D1–D6 ([plans/sa-verification-documents.md](plans/sa-verification-documents.md)).
- **Ограничения:**
  - рабочую базу и VPS не менять;
  - Merge и Deploy только с отдельного разрешения;
  - роли production-пользователей не менять.
