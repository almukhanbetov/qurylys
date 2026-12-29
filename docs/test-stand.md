# Закрытый тестовый стенд test.qurylys-b2b.kz

Отдельный стенд на VPS для ручной проверки этапов заказчиками. Утверждён 29.12.2026 (план — [plans/test-stand-vps.md](plans/test-stand-vps.md)). **Фактическое развёртывание — только по отдельному разрешению.** Production, KASPIGOODS и DIDAR стенд не затрагивает.

## Что подготовлено

| Файл | Назначение |
|---|---|
| [deploy/test-stand/compose.test.yml](../deploy/test-stand/compose.test.yml) | Compose-проект `qurylys-test`: PostgreSQL 16, API, web, разовый `tool` |
| [deploy/test-stand/bin/test-stand.sh](../deploy/test-stand/bin/test-stand.sh) | Управление стендом на VPS: deploy, rollback, status, start/stop, memory, backup, load-data, create-account, grant |
| [deploy/test-stand/bin/ssh-entry.sh](../deploy/test-stand/bin/ssh-entry.sh) | Принудительная команда ключа test-deploy: только `deploy` и `status` |
| [deploy/test-stand/env/*.example](../deploy/test-stand/env/) | Образцы env-файлов, без значений |
| [deploy/test-stand/nginx/](../deploy/test-stand/nginx/) | `qurylys-test.http.conf` — для выпуска сертификата, `qurylys-test.conf` — рабочий сайт |
| [.github/workflows/test-stand.yml](../.github/workflows/test-stand.yml) | Сборка образов в GitHub Actions → GHCR → развёртывание на стенд, только ручной запуск |
| [scripts/categories-sql.sh](../scripts/categories-sql.sh) | SQL дерева категорий, общий для стендов приёмки и тестового стенда |

### Устройство

| Часть | Решение |
|---|---|
| Проект | `qurylys-test` в `/opt/qurylys-test`. Production — `qurylys` в `/opt/qurylys` |
| База | Свой контейнер PostgreSQL 16 (копия официального образа из GHCR, как в CI), локаль C.UTF-8, том `qurylys-test-pgdata`. Порт не публикуется; сеть базы `internal`, без выхода наружу. Системный PostgreSQL production не используется |
| Порты | web `127.0.0.1:13200`, API `127.0.0.1:18200` — только localhost |
| Лимиты | API 128 МиБ и 0,4 CPU; web 320 МиБ и 0,7 CPU; PostgreSQL 256 МиБ и 0,4 CPU (вместе не больше 1,5 из 2 ядер). Swap контейнерам не даётся |
| Образы | Только `ghcr.io/almukhanbetov/qurylys-test-backend` и `qurylys-test-frontend` по полному digest; собирает только GitHub Actions |
| Вход | Basic Auth в Nginx на всё, включая API; затем обычный вход QURYLYS: сессия `__Host-`, Secure, HttpOnly, CSRF, роли и разрешения как на production (`APP_ENV=production`) |
| Почта | `CONTACT_DELIVERY=disabled`: ни писем, ни SMS. Скрипт отказывается работать, если в env-файле есть `CONTACT_DELIVERY` или `SMTP_*` |
| Индексация | `X-Robots-Tag: noindex, nofollow, noarchive` на всех ответах, включая 401; `robots.txt` — `Disallow: /` |
| Данные | Только тестовые: миграции, дерево категорий, 310 шаблонов (с черновыми), демо-карточки seed с пометкой «демо», тестовые учётные записи. Данных production нет. Фикстуры визуального стенда на VPS не загружаются (CLAUDE.md) |
| Перезапуск | `restart: unless-stopped` и healthcheck у каждого сервиса. После перезагрузки VPS стенд поднимается сам, если не был остановлен командой `stop` |
| Память | `memory --watch` раз в 5 минут (cron): журнал `state/memory.log` (память, OOM, перезапуски). Если у VPS остаётся меньше 250 МиБ, стенд сам останавливается, и память достаётся production |

### Проверено 29.12.2026 (локальная репетиция)

- **Сборка и запуск.** Образы собраны из рабочей ветки. PostgreSQL 16 скачан из GHCR. Миграции 00001–00029 прошли, все три сервиса healthy.
- **`load-data`.**
  - Загружено: 370 категорий, 310 шаблонов, 17 демо-карточек, 0 замечаний.
  - Пустой ввод, посторонний SQL и повторная загрузка отклоняются.
- **Учётные записи и права.**
  - `grant` выдаёт `mrx` и `catalog.moderate`; `sa` и неизвестный адрес отклоняются.
  - `/me` показывает выданные права.
  - Регистрация отвечает `delivery_unavailable`, писем нет.
- **Nginx 1.24** (как на VPS), с самоподписанным сертификатом.
  - `nginx -t` проходит.
  - Без пароля — 401, в том числе API. `robots.txt` открыт и запрещает индексацию. `X-Robots-Tag` стоит на всех ответах, HTTP → HTTPS.
  - Настоящий Chrome через Nginx: вход MRX с клавиатуры, ввод в редактор, выбор категории, черновик создан. Cookie `__Host-…; Secure; HttpOnly`, ошибок в консоли нет.
- **Память в контейнерах под нагрузкой** (560 запросов): API 47 МиБ, web 99 МиБ, PostgreSQL 166 МиБ. OOM и перезапусков нет.
  - Отдельно Next.js в cgroup 320 МиБ: пик 170 МиБ RSS на 320 запросах.
  - API с PostgreSQL 16 на 256 МиБ: пик API 58 МиБ.
- **Команды** `backup` (с проверкой `pg_restore --list`), `stop` (контейнеры и том остаются), `start`, `status`, `memory` работают.
- **Не проверялось локально:** настоящие DNS, сертификат Let's Encrypt, GitHub Actions и SSH-ключ — это шаги ниже.

## Порядок настройки (выполняете вы)

Команды с `sudo` — от пользователя с правом `sudo` на VPS (у моего доступа пароля `sudo` нет). Пароли вводятся в терминал и нигде не печатаются.

### 0. Предварительно

1. **Workflow в `main`.** GitHub запускает `workflow_dispatch` только для workflow, который есть в основной ветке. Поэтому `.github/workflows/test-stand.yml` нужно влить в `main` отдельным PR — по вашему разрешению. Сам файл ничего не запускает без кнопки Run workflow.
2. **Ветка с кодом стенда** (например, `feature/catalog-admin`) должна быть запушена: commit и push — по вашему разрешению.

### 1. DNS

У регистратора домена `qurylys-b2b.kz` добавить запись:

```
test.qurylys-b2b.kz.   A   83.141.104.203   (TTL 300)
```

AAAA не нужна: у `qurylys-b2b.kz` её тоже нет. Проверка, когда запись разойдётся:

```bash
dig +short test.qurylys-b2b.kz        # 83.141.104.203
```

### 2. Файлы на VPS

С этой машины, из worktree:

```bash
cd ~/my-projects/QURYLYS-catalog-admin
scp -P 22122 -r deploy/test-stand qurylys@83.141.104.203:~/qurylys-test-files
```

На VPS (`ssh -p 22122 qurylys@83.141.104.203`):

```bash
F=~/qurylys-test-files
# Каталог и программы — root (как /opt/qurylys): их не может изменить ни CI, ни стенд.
sudo install -d -o root -g root -m 755 /opt/qurylys-test /opt/qurylys-test/bin
sudo install -o root -g root -m 755 $F/bin/test-stand.sh $F/bin/ssh-entry.sh /opt/qurylys-test/bin/
sudo install -o root -g root -m 644 $F/compose.test.yml /opt/qurylys-test/
# Данные стенда — пользователь qurylys, закрыто от остальных.
sudo install -d -o qurylys -g qurylys -m 700 /opt/qurylys-test/env /opt/qurylys-test/state /opt/qurylys-test/backups
```

### 3. Env-файлы (пароль базы генерируется на VPS)

```bash
cd /opt/qurylys-test
umask 077
PW=$(openssl rand -hex 24)
printf 'POSTGRES_USER=qurylys_test\nPOSTGRES_PASSWORD=%s\n' "$PW" > env/postgres.env
printf 'DATABASE_URL=postgres://qurylys_test:%s@postgres:5432/qurylys_test?sslmode=disable\nPUBLIC_SITE_URL=https://test.qurylys-b2b.kz\n' "$PW" > env/api.env
unset PW
chmod 600 env/*.env
```

### 4. Nginx и HTTPS

```bash
F=~/qurylys-test-files/nginx
# 4.1 Временный HTTP-сайт для выпуска сертификата
sudo install -m 644 $F/qurylys-test.http.conf /etc/nginx/sites-available/qurylys-test.conf
sudo ln -s ../sites-available/qurylys-test.conf /etc/nginx/sites-enabled/qurylys-test.conf
sudo nginx -t && sudo systemctl reload nginx

# 4.2 Сертификат (отдельный, только для test.qurylys-b2b.kz)
sudo certbot certonly --webroot -w /var/www/letsencrypt -d test.qurylys-b2b.kz

# 4.3 Пароли Basic Auth: по строке на тестировщика. Логин — латиницей.
#     openssl спросит пароль дважды и не покажет его.
sudo touch /etc/nginx/qurylys-test.htpasswd
printf 'tester1:%s\n' "$(openssl passwd -6)" | sudo tee -a /etc/nginx/qurylys-test.htpasswd >/dev/null
sudo chown root:www-data /etc/nginx/qurylys-test.htpasswd && sudo chmod 640 /etc/nginx/qurylys-test.htpasswd

# 4.4 Рабочий сайт
sudo install -m 644 $F/qurylys-test.conf /etc/nginx/sites-available/qurylys-test.conf
sudo nginx -t && sudo systemctl reload nginx
```

Продление сертификата — тем же таймером certbot, что у production. После продления Nginx перечитывается уже существующим хуком `renewal-hooks/deploy/reload-nginx`.

Пока стенд не запущен, Nginx на `test.qurylys-b2b.kz` после пароля отвечает 502. Это ожидаемо, production при этом не затронут.

### 5. Отдельный SSH-ключ для test-deploy

На своей машине (не на VPS):

```bash
ssh-keygen -t ed25519 -N '' -C qurylys-test-deploy -f ~/.ssh/qurylys-test-deploy
cat ~/.ssh/qurylys-test-deploy.pub
```

На VPS добавить **одну строку** в `~qurylys/.ssh/authorized_keys`. Вместо `ssh-ed25519 AAAA…` вставить содержимое `.pub`:

```
restrict,command="/opt/qurylys-test/bin/ssh-entry.sh" ssh-ed25519 AAAA… qurylys-test-deploy
```

- `restrict` запрещает терминал, проброс портов и агента.
- `command=` разрешает только `deploy` и `status` тестового стенда.
- Ключ production остаётся как есть, у него своя команда.

Проверка с вашей машины — ответ должен быть статусом стенда (или ошибкой «deploy first»), а не shell:

```bash
ssh -i ~/.ssh/qurylys-test-deploy -p 22122 qurylys@83.141.104.203 status
ssh -i ~/.ssh/qurylys-test-deploy -p 22122 qurylys@83.141.104.203 'ls /'   # отказ: allowed commands: …
```

### 6. GitHub: environment и секреты

В веб-интерфейсе репозитория: Settings → Environments → New environment → `test-stand`.

1. **Deployment branches and tags** → Selected branches: `main`, `feature/*`. Required reviewers — по желанию: вы сами.
2. **Environment secrets:**
   - `TEST_DEPLOY_SSH_KEY` — содержимое `~/.ssh/qurylys-test-deploy` (закрытый ключ целиком);
   - `TEST_DEPLOY_KNOWN_HOSTS` — вывод `ssh-keyscan -p 22122 83.141.104.203`. Сверить отпечаток с выводом `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` на VPS; можно взять то же значение, что в `DEPLOY_KNOWN_HOSTS` у production.
3. **Environment variables:** `TEST_DEPLOY_HOST=83.141.104.203`, `TEST_DEPLOY_PORT=22122`, `TEST_DEPLOY_USER=qurylys`.

Секреты production (environment `production`) не меняются и workflow стенда недоступны. Закрытый ключ после копирования можно удалить с вашей машины.

### 7. Первый запуск

1. Actions → **test-stand** → Run workflow → ветка (например, `feature/catalog-admin`), `deploy` включён.
2. **Пакеты GHCR.** При первом запуске появятся пакеты `qurylys-test-backend` и `qurylys-test-frontend`. Если VPS не может их скачать (`pull failed`), нужно одно из двух:
   - Package settings → Change visibility → Public, как у образов production;
   - или Manage access → дать чтение машинной учётной записи, под которой выполнен `docker login` на VPS.

   После этого перезапустить workflow.
3. Тестовые данные, один раз. Команда — с этой машины, из worktree. Отправляется только SQL дерева категорий, скрипт стенда проверяет его перед выполнением:

   ```bash
   scripts/categories-sql.sh all | ssh -p 22122 qurylys@83.141.104.203 /opt/qurylys-test/bin/test-stand.sh load-data
   ```

4. Учётные записи для ручной проверки. Команды выполняются на VPS, пароль спрашивается и не показывается. Адреса — на домене стенда: писем всё равно нет.

   ```bash
   B=/opt/qurylys-test/bin/test-stand.sh
   $B create-account mrx-1@test.qurylys-b2b.kz "ТЕСТ Модератор 1"
   $B grant mrx-1@test.qurylys-b2b.kz mrx catalog.moderate
   $B create-account supplier-1@test.qurylys-b2b.kz "ТЕСТ Поставщик 1"
   $B create-account buyer-1@test.qurylys-b2b.kz "ТЕСТ Покупатель 1"
   ```

   Доступно для выдачи: `mrx`, `catalog.moderate`, `catalog.categories`, `catalog.brands`. SA на стенде не выдаётся.

5. Наблюдение за памятью — crontab пользователя `qurylys`, `crontab -e`:

   ```
   */5 * * * * /opt/qurylys-test/bin/test-stand.sh memory --watch >/dev/null 2>&1
   ```

### 8. Проверка после запуска

```bash
curl -sI https://test.qurylys-b2b.kz/ | head -1                      # 401: без пароля закрыто
curl -s https://test.qurylys-b2b.kz/robots.txt                       # Disallow: /
curl -sI -u tester1 https://test.qurylys-b2b.kz/ | grep -i robots    # noindex…
/opt/qurylys-test/bin/test-stand.sh status                           # на VPS: всё healthy, память
curl -s https://qurylys-b2b.kz/api/v1/ready                          # production как прежде
docker ps --format '{{.Names}} {{.Status}}'                          # qurylys-*, kaspigoods-* без перезапусков
```

## Работа со стендом

| Задача | Команда на VPS |
|---|---|
| Обновить | Actions → test-stand → Run workflow на нужной ветке |
| Состояние и память | `/opt/qurylys-test/bin/test-stand.sh status` |
| Остановить (данные остаются) | `… stop`; запустить — `… start` |
| Вернуть прошлые образы | `… rollback` (схема базы не откатывается) |
| Резервная копия | `… backup` → `/opt/qurylys-test/backups` (хранится 14) |
| Журналы | `… logs api` / `web` / `postgres` |
| Журнал памяти | `tail /opt/qurylys-test/state/memory.log` |

**Полное удаление стенда** — только вручную, по отдельному решению:
1. `docker compose -p qurylys-test … down`;
2. `docker volume rm qurylys-test-pgdata`;
3. удалить сайт Nginx и перезагрузить Nginx;
4. `sudo rm -r /opt/qurylys-test`;
5. убрать строку ключа из `authorized_keys` и строку из crontab.

Production не затрагивается ни одним из этих шагов.

## Ограничения стенда

- Писем нет. Поэтому через сайт **не работают**:
  - регистрация нового аккаунта;
  - восстановление пароля;
  - вход SA по одноразовому коду.

  Учётные записи создаёт `create-account`, права выдаёт `grant`. Если понадобится проверять эти сценарии, нужна отдельная доставка кодов на стенде (например, разрешить `local` для стенда). Это изменение правил, только по согласованию.
- Шаблоны загружаются вместе с черновыми, как на стендах приёмки. На production — только утверждённые.
- Откат образов не откатывает миграции.

## Разделение с production: проверка

| Риск | Защита |
|---|---|
| Тестовый образ попадёт на production | Отдельные пакеты `qurylys-test-*`. `deploy.sh` production принимает только `qurylys-backend` и `qurylys-frontend` по digest, `test-stand.sh` — только `qurylys-test-*`. Workflow стенда не пишет в пакеты production |
| CI стенда получит доступ к production | Отдельный environment `test-stand` со своими секретами. Секреты production — в environment `production`, только для `main` и только для `ci.yml`. У ключа стенда принудительная команда, которая вызывает только `test-stand.sh deploy\|status` |
| Команда стенда затронет чужие контейнеры | Все вызовы — `docker compose -p qurylys-test` с файлом стенда. Нет `down -v`, `prune` и `rm` чужих проектов. Остановка при нехватке памяти — только `compose stop` своего проекта |
| Данные смешаются | Своя база в своём контейнере и томе, проверка `current_database() = qurylys_test` перед каждой записью. `DATABASE_URL` обязан указывать на `postgres:5432/qurylys_test`. Системный PostgreSQL production стенду недоступен: сокет не смонтирован, сеть базы `internal` |
| Реальные письма | `CONTACT_DELIVERY=disabled` в compose; env-файл с `CONTACT_DELIVERY`/`SMTP_*` отклоняется |
| Нехватка памяти или CPU у production | Лимиты контейнеров, без swap; CPU стенда — не больше 1,5 из 2 ядер, у production всегда остаётся половина ядра (в покое стенд почти не нагружает процессор). Самоостановка при MemAvailable < 250 МиБ. Журнал памяти |
| Nginx | Отдельный файл сайта, сертификат и пароли. Перед перезагрузкой — `nginx -t`. Перезагрузка (`reload`) не обрывает соединения production |
| Индексация и случайные посетители | Basic Auth на всё; `noindex` и `robots.txt` |
| Изменение программ стенда | `bin/` и compose — root:root, CI и пользователь стенда их не меняют |

**Остаточные риски:**
- **Общий демон Docker.** Группа `docker` по сути равна root. Граница здесь — принудительная команда ключа и фиксированное имя проекта в скрипте.
- **Общие ядро, диск и Nginx.** Перезагрузка Nginx перечитывает все сайты. Ошибку в файле стенда ловит `nginx -t`.
