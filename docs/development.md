# Рабочий процесс разработки: проверки, стенд, отчёты

Все повторяющиеся операции выполняются скриптами из `scripts/` через `make`. Скрипты:
- пишут журналы в `.work/logs/`;
- пишут результаты каждого шага (команда, время, код выхода, число тестов) в `.work/results/*.json`;
- сохраняют снимки и отчёты в `.work/` (каталог не в git).

Временные базы PostgreSQL поднимаются только из GHCR, с теми же образами и параметрами `initdb`, что в CI. Рабочая база и VPS скриптами не затрагиваются.

## Три уровня проверки

| Уровень | Когда | Команда | Время (21.12.2026) |
|---|---|---|---|
| Быстрый | после каждой небольшой правки | `make check-fast` | ~15 с |
| Модульный | после изменения модуля | `make test-backend PKG=… RUN=…`, `make test-frontend`, `make test-sa`, `make test-visual`, `make test-flow`, `make test-migrations` | от 10 с до 2 мин |
| Полный | один раз на окончательном коммите перед приёмкой | `make check-all` | см. последний отчёт |

**Быстрый уровень.** Проверяется только то, что изменено относительно `origin/main` (коммиты ветки, рабочая копия, новые файлы):
- **Go:** gofmt, vet и build изменённых пакетов; unit-тесты пакетов, которым не нужна база. Пакеты с интеграционными тестами (`internal/router`) скрипт называет — их проверяет `make test-backend`.
- **Frontend:** eslint изменённых файлов, typecheck, unit-тесты.
- **Flutter:** analyze, если менялся `flutter/`.
- **Миграции и данные стенда:** напоминание о модульной проверке, если они изменились.

**Полный уровень** (`scripts/check-all.sh`):
1. gofmt, vet, build.
2. Параллельно:
   - backend на PostgreSQL 16 (libc C.UTF-8) и 17 (builtin);
   - frontend: lint, typecheck, unit-тесты;
   - Flutter, если менялся `flutter/` или задано `FLUTTER=1`; иначе шаг записывается как пропущенный.
3. Стенд с нуля: `next build` здесь же служит проверкой сборки. Затем визуальные тесты два раза подряд и функциональный сценарий SA.
4. Репетиция миграций, если менялся `backend/migrations`.
5. Отчёт.

Повторно на неизменённом коде полную проверку не запускать: результат уже есть в отчёте. Если после неё менялся код, повторяется полная проверка нового окончательного коммита.

## Команды

| Команда | Что делает |
|---|---|
| `make pg-up` / `make pg-down` | временные PostgreSQL 16 и 17 из GHCR на 127.0.0.1:55416 и :55417 (tmpfs); `pg-down` останавливает и визуальный стенд, стенд ручной приёмки не трогает |
| `make test-backend PG=16\|17\|both PKG=./internal/router RUN=TestSA` | gofmt/vet/build и `go test` на свежей `qurylys_test`; `both` — параллельно |
| `make test-frontend [BUILD=1]` | eslint, tsc, unit-тесты; `BUILD=1` — ещё `next build` |
| `make test-flutter` | как в CI: format, gen-l10n без расхождений, analyze, тесты без тега integration |
| `make test-flutter-integration` | интеграционные тесты Flutter с настоящим backend, как задача CI `flutter-integration`: новая база `qurylys_e2e` во временном PostgreSQL 16, миграции, демо-данные, SA, API на 127.0.0.1:8381, почта в локальный ящик; после — API остановлен, база удалена |
| `make test-sa` | интеграционные тесты SA и функциональный сценарий SA |
| `make stand-up [FRESH=1]` / `stand-down` / `stand-status` | автоматический визуальный стенд: база `qurylys_visual` во временном PostgreSQL 17, API :8293, сайт :3293; см. [testing/visual.md](testing/visual.md) |
| `make test-visual [TIMES=2]` | визуальные тесты на стенде |
| `make visual-compare` | свежие снимки против эталонов: «до / после / разница» в `.work/visual/compare`, эталоны не меняются |
| `make test-flow` | функциональный сценарий SA (`frontend/e2e-flow`); меняет данные стенда, после него `make stand-up FRESH=1` |
| `make acceptance-up` / `acceptance-down` / `acceptance-status` / `acceptance-backup` / `acceptance-templates` | постоянный стенд ручной приёмки (`scripts/acceptance.sh`, сайт :3193, API :8193): при первом запуске — аккаунты поставщика и покупателя, справочники, шаблоны и новые категории, дальше только запуск; копия базы, загрузка новых шаблонов. Проход сценариев ручной приёмки в браузере — `acceptance.sh walk` (сначала копия базы, итог в `.work/accept/walk/<время>`). Пересборка — `acceptance.sh rebuild` (подтверждение вводом `rebuild`, сначала копия), восстановление — `acceptance.sh restore FILE`, общий пароль тестовых аккаунтов — `acceptance.sh set-password` (ввод скрыт). См. «Контейнеры и стенды» |
| `make stand-phone [APK=…]` | установить «QURYLYS Стенд» на телефон, подключённый кабелем (не эмулятор): проверка `.sha256`, `adb install -r`, `adb reverse` порта API из `BUILD-INFO.txt`, проверка API с телефона, запуск; `scripts/stand-phone.sh reverse` — только `adb reverse` после переподключения |
| `make prod-diagnose` / `prod-rehearsal` / `prod-rehearsal-selftest` / `prod-rollback-check` | production только чтением: версии, контейнеры, счётчики, резервные копии, категории шаблонов (`scripts/prod-diagnose.sh`). Репетиция выпуска на копии production только на этой машине (`scripts/prod-rehearsal.sh`): дамп — только с разрешением заказчика (`PROD_DUMP_ALLOWED=yes`); затем PostgreSQL той же версии из GHCR на 127.0.0.1, миграции туда и обратно, импорт шаблонов, старое и новое приложение, доступ, откат, сайт; все соединения программ — под `strace`; копия удаляется. Отчёт без персональных данных — `.work/prod-rehearsal/`. Самопроверка — на копии резервной копии стенда приёмки. `prod-rollback-check` — откат после импорта шаблонов (`deploy/sql/catalog-v2-templates-off.sql`) со старым приложением на копии резервной копии стенда приёмки, затем повторный импорт; копия удаляется |
| `make stand-apk [PORT=8193]` | Android-приложение «QURYLYS Стенд» для стенда в `flutter/release/stand/<дата-время>-<коммит>/` (вне git) с `.sha256` и `BUILD-INFO.txt`; установка — `flutter/README.md` |
| `scripts/smtp-check.sh [--send EMAIL]` | почта production, только чтение: DNS (SPF, DKIM, DMARC, MX, PTR), сертификат и STARTTLS, порт 587 из контейнера API, настройки `api.env` без пароля; `--send` — одно тестовое письмо. Переключение и откат — `scripts/smtp-switch.sh` владельцем, [email.md](email.md) |
| `make test-migrations` | копия базы стенда на PostgreSQL 16 и 17: откат до версии `origin/main`, снова вверх, сравнение данных |
| `make shots PAGES='/,/catalog' [AS=sa]` | снимки страниц: ru/kk × компьютер/телефон, в `.work/shots/<время>` |
| `make report` | отчёт в `.work/reports/` из записанных результатов |
| `make clean-work [ALL=1]` | остановить визуальный стенд и временные контейнеры, удалить секреты визуального стенда; `ALL=1` — весь `.work`, кроме `.work/accept` |

Прежние цели (`make check-backend`, `make test`, `make check-frontend`, `make check`) работают как раньше, на базе из `.env`.

## Стенд

`make stand-up` выполняет следующие шаги:
1. Поднимает PostgreSQL 17 из GHCR.
2. Создаёт `qurylys_visual` в порядке, в котором сняты эталоны: миграции и демо-данные → `visual-stand.sql` → пользователи кабинета → SA → `visual-cabinet.sql` → роль очистки.
3. Собирает `next build`. Если код frontend не менялся, используется готовая сборка.
4. Запускает API и сайт.

Пароли стенда генерируются при первом запуске. Они хранятся в `.work/stand/env` (права 600) и в отчёты не попадают.

Стенд с изменёнными данными (после `make test-flow`) помечается грязным, и визуальные тесты на нём не запускаются.

## Контейнеры и стенды

| Контейнер | Порт (только 127.0.0.1) | Данные | Назначение | Кто создаёт и удаляет |
|---|---|---|---|---|
| `qurylys-test-pg16` | 55416 | tmpfs, пропадают с контейнером | тесты backend на PostgreSQL 16 (`qurylys_test`) | `scripts/pg.sh up/down`, `test-backend`, `check-all`, `clean.sh` |
| `qurylys-test-pg17` | 55417 | tmpfs, пропадают с контейнером | тесты backend на PostgreSQL 17; база автоматического визуального стенда `qurylys_visual` (визуальные тесты, сценарии, репетиция миграций) | то же; `check-all` и `stand.sh up --fresh` пересобирают стенд |
| `qurylys-accept-pg17` | 55517 | том `qurylys-accept-pg17-data`, сохраняется после остановки, перезапуска Docker и компьютера | стенд ручной приёмки `qurylys_visual`: сайт :3193, API :8193, приложение «QURYLYS Стенд» | только `scripts/acceptance.sh` |
| `qurylys-perf-pg16` | 55516 | том `qurylys-perf-pg16` | нагрузочная проверка (`qurylys_perf`, синтетические карточки «ПЕРФ») | `scripts/perf.sh up/load/down` |

Защита стенда ручной приёмки:
- Контейнер с меткой `qurylys.purpose=manual-acceptance`. `scripts/pg.sh` удаляет только свои контейнеры `qurylys-test-pg16/17` и отказывается удалять контейнер с другой меткой. `stand.sh`, `visual.sh`, `flow.sh`, `migrations.sh`, `check-all` и `clean.sh` (в том числе `ALL=1`) работают только с визуальным стендом и `.work/stand`.
- У базы свой пароль суперпользователя (`.work/accept/pg-password`, права 600), не общий пароль тестовых контейнеров. Без этого файла базу на томе не открыть: его не удалять.
- `acceptance.sh up` на существующем стенде только запускает его. Пересборка (`acceptance.sh rebuild`) требует ввода `rebuild` или `ACCEPT_REBUILD=yes` и перед этим сохраняет базу в `.work/accept/backups/`. Копия по запросу — `make acceptance-backup`, восстановление — `acceptance.sh restore FILE` (текущая база тоже сохраняется заранее).
- Метка базы (`COMMENT ON DATABASE`) — `qurylys-acceptance-stand`: очистка лимитов визуальных тестов (`globalSetup`) на ней не работает.
- Сайт приёмки — своя копия сервера Next.js (`.work/accept/web`): сборка визуального стенда с другим адресом API его не меняет.
- Удалить стенд целиком можно только вручную: `docker rm -f qurylys-accept-pg17 && docker volume rm qurylys-accept-pg17-data`. Скрипты этого не делают.

## Отчёт

`make report` (его вызывает и `check-all`) пишет `.work/reports/<дата>-<ветка>-<коммит>.md`. В отчёте:
- коммит;
- время по часам и сумма шагов;
- таблица проверок: результат, прошло/упало, время, журнал;
- артефакты;
- хвосты журналов упавших шагов;
- изменённые файлы и коммиты ветки.

Это основа отчёта заказчику: из него берутся фактическое время, результаты тестов и список изменений.

## Правила

- Эталоны снимков не перезаписываются. Новые — только `--update-snapshots=missing`. Изменение утверждённых — только после согласования и `make visual-compare`.
- Проверки и тесты не отключаются ради прохождения. Если упал шаг, искать причину в его журнале.
- Миграции проверяются только на копиях в контейнерах. На VPS и в рабочую базу ничего не применяется.
