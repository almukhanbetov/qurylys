# Выпуск шага 3.4 «Публичный показ предложений» на production

Подготовлено 30.11.2026. **Production не изменялся, деплой не запускался.** Порядок и правила деплоя — [deployment.md](deployment.md).

## Что ставится

| | Сейчас на production (по истории Actions) | Новый выпуск |
|---|---|---|
| Ревизия | `3fd849d` | `8e7e5b2` (merge PR #3) |
| Схема БД | 12 | 13 (миграция `00013_public_offers.sql`) |
| backend | `ghcr.io/almukhanbetov/qurylys-backend:3fd849d87022e9a5544a8b2e029a25269575c826` | `ghcr.io/almukhanbetov/qurylys-backend:8e7e5b2f693ad6b909f612dd570230e37a26c8b2@sha256:13e4d51a05611759f7349b7605262b089338a66cb2b07fc7fa1521e4588d47ef` |
| frontend | `ghcr.io/almukhanbetov/qurylys-frontend:3fd849d87022e9a5544a8b2e029a25269575c826` | `ghcr.io/almukhanbetov/qurylys-frontend:8e7e5b2f693ad6b909f612dd570230e37a26c8b2@sha256:3423510b8e6ba8a64fe25d64354e45521ab040b76fee03ddb231edfa9f7779e8` |

Образы `8e7e5b2` опубликованы запуском CI [46319753972](https://github.com/almukhanbetov/qurylys/actions/runs/46319753972) (push в `main`; все проверки зелёные, `deploy` пропущен — он только ручной). Метки: `org.opencontainers.image.revision = 8e7e5b2f…`, `kz.qurylys.schema-version = 13`. Именно эти дайджесты проверены на репетиции ниже. Точные дайджесты текущего production покажет `deploy.sh status` (`state/current.env`): доступа к серверу при подготовке не было.

**Важно о способе запуска.** Кнопка «Run workflow» (`workflow_dispatch`, `deploy=true`) заново собирает и публикует образы того же коммита и деплоит дайджесты **этого** запуска (тег `:8e7e5b2…` перезапишется). Содержимое — тот же коммит, но дайджест может отличаться от проверенного. Поставить ровно проверенные образы можно командой на сервере (администратор):

```bash
/opt/qurylys/bin/deploy.sh deploy \
  ghcr.io/almukhanbetov/qurylys-backend:8e7e5b2f693ad6b909f612dd570230e37a26c8b2@sha256:13e4d51a05611759f7349b7605262b089338a66cb2b07fc7fa1521e4588d47ef \
  ghcr.io/almukhanbetov/qurylys-frontend:8e7e5b2f693ad6b909f612dd570230e37a26c8b2@sha256:3423510b8e6ba8a64fe25d64354e45521ab040b76fee03ddb231edfa9f7779e8
```

## Что меняет миграция 00013

Только добавляет: представление `public_offers`, функцию и триггер `companies_supplier_removed` (`AFTER UPDATE OF is_supplier ON companies`), расширяет CHECK `offer_events_action_valid` значением `hidden_supplier_removed`. Строки не изменяются и не удаляются, столбцов не добавляется. Блокировки: короткая `ACCESS EXCLUSIVE` на `offer_events` (пересоздание CHECK с проверкой строк) и `SHARE ROW EXCLUSIVE` на `companies` (создание триггера). Выполняется одной транзакцией Goose.

## Репетиция (30.11.2026, локально, без доступа к production)

Копию production-базы снять было нельзя: на машине подготовки нет доступа к серверу, кроме ключа деплоя. Вместо неё — база в **той же конфигурации и том же состоянии схемы**:

- PostgreSQL 16, libc, `C.UTF-8` (как production), без демо-данных (в production их нет);
- миграции 1–12 — бинарником `migrate` из **текущего production-образа** `3fd849d`;
- данные созданы **через API `3fd849d`**: администратор и разрешения, категории, бренд, 6 компаний (проверенные поставщики, непроверенный, потерявший проверку после публикации, проверенный и непроверенный покупатели, сотрудник), 4 карточки модератора с GTIN (одна заблокирована после публикации на ней), старая карточка без GTIN (`needs_review`), 7 предложений (4 опубликованы, 1 скрыто, 2 черновика), 2 уровня опта, заявка на товар.

| Проверка | Результат |
|---|---|
| `pg_dump -Fc` и `pg_restore --list` (как в `deploy.sh`) | архив читается, 23 записи данных |
| Полное восстановление дампа в отдельную базу | все 22 таблицы совпадают с исходной по контрольным суммам строк |
| `migrate up` из образа `8e7e5b2@sha256:13e4…` | `00013` применена за 8 мс; повторный запуск — «no pending migrations» |
| Данные после миграции | контрольные суммы всех 22 таблиц **не изменились** (кроме `goose_db_version`) |
| `public_offers` | ровно 2 ожидаемых предложения; не показаны: скрытое, черновики, на заблокированной карточке, непроверенного поставщика, поставщика без проверки |
| Новый API `8e7e5b2` | `ready`; каталог: цена «от» 1 450 ₸ и 2 предложения только у пены; заблокированная карточка — 404; поиск находит только публичный `seller_sku`; опт видят владелец и сотрудник проверенного покупателя, непроверенный и поставщик — 403, гость — 401; в публичных ответах опта нет |
| Новый frontend `8e7e5b2@sha256:3423…` + новый API | `/`, `/catalog`, `/products/1`, `/suppliers/*` — 200, заблокированный товар — 404, опта в HTML нет |
| Откат: прежний API `3fd849d` на схеме 13 | `ready`, каталог, кабинет поставщика, публикация и скрытие — работают, ошибок в журнале нет; настоящие предложения публично, как и до выпуска, не видны |

Тестовый контур удалён после проверки.

## Проверка на копии production (администратор, 30.11.2026)

Выполняет администратор на сервере. Production **не меняется**: статус и подсчёт только читают (подсчёт — в транзакции `READ ONLY`), резервная копия — обычный `pg_dump`, репетиция — во временном контейнере PostgreSQL 16 во внутренней сети Docker без Интернета и без API (писем и кодов не будет). Выводятся только адреса образов, размеры, числа и хеши; персональных данных и паролей в выводе нет. Скрипт и SQL проверены локально на дампе схемы 12.

**0. Скопировать на сервер скрипт и SQL** (со своей машины, своим админ-ключом; `<порт>`, `<админ>`, `<сервер>` — ваши):

```bash
scp -P <порт> deploy/bin/rehearse-migration.sh deploy/sql/stage-3.4-precheck.sql <админ>@<сервер>:/tmp/
# на сервере:
sudo install -o root -g root -m 0755 /tmp/rehearse-migration.sh /opt/qurylys/bin/
sudo install -o root -g root -m 0644 /tmp/stage-3.4-precheck.sql /opt/qurylys/stage-3.4-precheck.sql
```

**1. Статус и место:**

```bash
sudo -iu qurylys bash -c '/opt/qurylys/bin/deploy.sh status; echo; df -h /opt/qurylys/backups /var/lib/docker; du -sh /opt/qurylys/backups'
```

Ожидается: `current:` с `BACKEND_IMAGE=ghcr.io/almukhanbetov/qurylys-backend:3fd849d…@sha256:…` и `FRONTEND_IMAGE=…frontend:3fd849d…`; `api` и `web` — `Up … (healthy)`; последняя строка `history:` — `OK … 3fd849d…`. Свободно: в каталоге копий — не меньше 3 размеров базы (размер — в шаге 3), в `/var/lib/docker` — не меньше 2 размеров базы плюс ~1 ГБ на образы.

**2. Резервная копия** (тем же способом, что `deploy.sh`):

```bash
sudo -iu qurylys bash -c 'set -euo pipefail; set -a; . /opt/qurylys/env/backup.env; set +a; umask 077
f=/opt/qurylys/backups/qurylys_b2b-$(date -u +%Y%m%dT%H%M%SZ)-manual-pre-8e7e5b2.dump
pg_dump --no-password --format=custom --file="$f"
pg_restore --list "$f" >/dev/null && sha256sum "$f" > "$f.sha256"
ls -l "$f" "$f.sha256"'
```

Ожидается: два файла с правами `-rw-------` владельца `qurylys`; ошибок нет. Запомните путь к `.dump` для шага 4.

**3. Подсчёт (только чтение, только числа):**

```bash
sudo -iu qurylys bash -c 'set -a; . /opt/qurylys/env/backup.env; set +a; psql --no-password -XAt -F" | " -v ON_ERROR_STOP=1 -f /opt/qurylys/stage-3.4-precheck.sql'
```

Ожидается: `schema version | 12`, размер базы, число настоящих предложений по состояниям, строка **`WILL BE PUBLIC right after the deploy | N`** — столько предложений появится в каталоге сразу после деплоя, и причины, почему остальные опубликованные не появятся. Вывод начинается с `BEGIN` и заканчивается `ROLLBACK`.

**4. Репетиция миграции на изолированной копии:**

```bash
sudo -iu qurylys /opt/qurylys/bin/rehearse-migration.sh /opt/qurylys/backups/<файл из шага 2>.dump \
  ghcr.io/almukhanbetov/qurylys-backend:8e7e5b2f693ad6b909f612dd570230e37a26c8b2@sha256:13e4d51a05611759f7349b7605262b089338a66cb2b07fc7fa1521e4588d47ef
```

Ожидается (как на локальной проверке): `backend revision: 8e7e5b2…`, `schema-version label: 13`; `restored; schema version: 12`; `OK up 00013_public_offers.sql`; `schema version: 13`; `second run: no pending migrations`; **`OK: all N tables have the same rows (count and hash) as before`**; `public offers (public_offers) | N` — то же число, что `WILL BE PUBLIC` из шага 3; `trigger companies_supplier_removed | 1`. В конце временная база удаляется. Любая строка `CHANGED tables` или ошибка `pg_restore` / `migrate` — деплой не запускать, прислать вывод.

Пришлите вывод шагов 1, 3 и 4 (в нём нет персональных данных); по нему — решение о деплое.

## Инцидент первого запуска (30.11.2026) и исправление

**Что произошло.** `deploy.sh deploy 8e7e5b2…` сделал резервную копию и запустил миграцию. Миграция в базе выполнилась (схема 13), но Docker CLI `docker compose run` остановился в состоянии `Tl` (`do_signal_stop`, PGID ≠ TPGID): под `timeout` команда работает в фоновой группе процессов, а `compose run` по умолчанию держит stdin и выделяет TTY, и обращение к терминалу останавливает её сигналом `SIGTTOU`. `SIGCONT` не помогает. CLI завершили принудительно — в истории `FAILED migrate`; откат не выполнялся (тайм-аут `flock`, пока висел первый процесс).

**Состояние production после инцидента:** работают `api` и `web` `3fd849d` (healthy), схема БД **13**, `state/current.env` — `3fd849d`. Прежний код на схеме 13 проверен на репетиции, публично ничего не изменилось: настоящих публичных предложений 0, демо — как раньше.

**Исправление `deploy/bin/deploy.sh`:**

- миграция: `docker compose --ansi never --progress plain … run --rm --no-deps -T --interactive=false --name qurylys-migrate-<sha12>-<pid> migrate </dev/null` под `timeout --kill-after=30 900`; при ошибке или тайм-ауте контейнер миграции удаляется (`timeout` останавливает только CLI);
- все вызовы `compose` — без stdin и без ANSI-вывода;
- `preflight` проверяет, что установленная Compose поддерживает `-T/--no-tty`, `--interactive`, `--name`, `--ansi`, `--progress` (без учёта регистра: Compose v5.8.0 на сервере пишет `--no-tty`, другие версии — `--no-TTY`), а `timeout` — `--kill-after`;
- сверка схемы до резервной копии: база новее релиза — отказ; равна — `migrate up` ничего не применит (повторный запуск при уже применённой 13);
- резервная копия, `flock`, проверки ошибок и порядок шагов не изменились.

**Проверено локально** в песочнице, повторяющей сервер (копия скрипта отличается только корневым каталогом и портами; база в схеме 13, работает `3fd849d`, запуск из настоящего терминала через `script`): прежний скрипт воспроизвёл зависание (`Tl`, `do_signal_stop`, PGID ≠ TPGID); исправленный — за 20 с: копия, `database=13, release=13`, `no pending migrations`, `api`/`web` healthy, `OK deploy`. Также: деплой `3fd849d` на схему 13 отклонён до копии; `rollback` без флага отклонён, с `--force-schema` выполнен; миграция 12 → 13 тем же скриптом — `OK up 00013_public_offers.sql`.

### Установка исправленного скрипта (администратор)

1. Проверить флаги установленной Compose (только чтение):

   ```bash
   docker compose version
   docker compose run --help | grep -iE -- '--no-tty|--interactive|--name '
   docker compose --help | grep -- '--progress'
   timeout --help | grep -- '--kill-after'
   ```

   Ожидается: версия Compose v2 или новее и по строке на каждый флаг. Если какой-то строки нет — не устанавливать, сообщить.

2. Скопировать скрипт со своей машины и установить с сохранением прежнего:

   ```bash
   scp -P <порт> deploy/bin/deploy.sh <админ>@<сервер>:/tmp/deploy.sh
   # на сервере:
   echo "58acccf639a10f45895387cd77e17b755a11a63a7cdced78fafb143a4bc10edf  /tmp/deploy.sh" | sha256sum -c -
   sudo cp -p /opt/qurylys/bin/deploy.sh /opt/qurylys/bin/deploy.sh.bak-20261130
   sudo install -o root -g root -m 0755 /tmp/deploy.sh /opt/qurylys/bin/deploy.sh
   bash -n /opt/qurylys/bin/deploy.sh && echo syntax-ok
   sudo -iu qurylys /opt/qurylys/bin/deploy.sh status
   ```

   Ожидается: `/tmp/deploy.sh: OK`, `syntax-ok`, в `status` — `current: … 3fd849d…`, контейнеры healthy. `ssh-entry.sh` и `compose.prod.yml` не меняются.

3. Повторный деплой — **только по отдельному решению**, той же командой, что раньше (проверенные образы `8e7e5b2`). Ожидается: `schema before migrate: database=13, release=13`, свежая копия, `no pending migrations`, `api`/`web` healthy, `OK deploy 8e7e5b2…`.

## Перед деплоем (администратор, только чтение)

1. `/opt/qurylys/bin/deploy.sh status` — текущий релиз и `history.log`; записать дайджесты `current.env`.
2. Место на диске для дампа и новых образов: `df -h /opt/qurylys/backups /var/lib/docker`.
3. **Что станет публичным сразу после деплоя** — предложения, которые владельцы уже опубликовали с 27.11.2026:

   ```sql
   SELECT count(*) FROM offers o
   JOIN companies c ON c.id = o.supplier_company_id
   JOIN products p ON p.id = o.product_id
   JOIN categories cat ON cat.id = p.category_id
   WHERE NOT o.is_demo AND o.owner_state = 'published'
     AND c.status = 'active' AND c.is_supplier AND c.verified_request_id IS NOT NULL AND NOT c.is_demo
     AND p.is_active AND p.blocked_at IS NULL AND NOT p.is_demo AND NOT p.needs_review AND p.gtin IS NOT NULL
     AND cat.is_active;
   ```

   Это то же условие, что у `public_offers`. Если число неожиданно, разобраться до деплоя.
4. Отчёт без персональных данных: `docker compose … run --rm migrate admin catalog-report` (как в выпуске 3.1).

## Деплой

Командой на сервере выше (ровно проверенные образы) или «Run workflow» на `main` с `deploy=true` (пересобранные образы того же коммита). `deploy.sh` сам делает: `docker pull` и сверку ревизии → `pg_dump -Fc` в `backups/qurylys_b2b-<UTC>-pre-8e7e5b2f693a.dump` и `pg_restore --list` → `migrate up` → `up -d --wait api web` → проверки `/api/v1/ready` и `/`.

## После деплоя

- `deploy.sh status`: `current.env` — `8e7e5b2`, `previous.env` — `3fd849d`.
- `SELECT max(version_id) FROM goose_db_version` — 13; `SELECT count(*) FROM public_offers` — равно числу из шага 3 подготовки.
- Сайт: каталог открывается, у демо нет «настоящей» цены (в production демо нет), страница товара с предложениями, поставщик с ассортиментом; под проверенным покупателем на товаре есть «Опт».
- Резервная копия: перенести `backups/…-pre-8e7e5b2f693a.dump` и `.sha256` за пределы сервера; по возможности восстановить в изолированную базу (раздел 8 deployment.md).

## Откат

| Ситуация | Что произойдёт | Действие |
|---|---|---|
| Ошибка `migrate up` | деплой останавливается до замены контейнеров; транзакция миграции откатывается, схема остаётся 12 | ничего; разобрать журнал |
| Новые контейнеры не прошли проверки | автоматический возврат прошлого релиза **не сработает**: схема 13 больше метки `3fd849d` (12); деплой завершится ошибкой | `/opt/qurylys/bin/deploy.sh rollback --force-schema` — прежний код на схеме 13 проверен на репетиции |
| Проблема после успешного деплоя | — | то же: `rollback --force-schema`. Схема 13 остаётся: представление и триггер прежнему коду не мешают. Предложения снова не видны публично, выбор владельцев сохраняется |
| Нужен откат схемы (не ожидается) | — | только вручную, с остановленным `api`: восстановление из `…-pre-8e7e5b2f693a.dump` (данные после деплоя теряются). Миграции вниз на production не выполнять |

## Мобильное приложение

Сервер `8e7e5b2` отдаёт и старые поля предложения: установленное приложение продолжит работать. Новую версию приложения (с уровнями цен) выпускать **после** деплоя: с текущим сервером `3fd849d` она не покажет предложения. Публикация в Google Play — отдельно, см. [flutter/docs/google-play.md](../flutter/docs/google-play.md).

## Итог

**Выложено 30.11.2026** повторным запуском исправленного `deploy.sh` (PR #4, #5): образы `8e7e5b2` выше, схема 13, `api`/`web` healthy, readiness и frontend OK, свежая резервная копия проверена. Проверка гостем после деплоя — [current-task.md](current-task.md#проверка-production-после-деплоя-30112026-гостем-только-get).

## Итог готовности (до деплоя)

Готово к деплою: образы проверены, миграция и откат отрепетированы, резервное копирование встроено в `deploy.sh`. Перед запуском нужно (администратор с доступом к серверу): `status`, место на диске, запрос шага 3 (сколько предложений станет публичным) и решение, каким способом ставить образы. Миграция не проверялась на настоящей копии production-данных — только на репетиционной базе той же схемы и конфигурации.
