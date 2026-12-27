# QURYLYS — мобильное приложение (Flutter)

Клиент Android и iOS для QURYLYS B2B. Работает только через существующий Go API (`/api/v1`): своего backend, своих ролей и прямого доступа к PostgreSQL нет. Что работает и что ждёт backend — [docs/implementation-plan.md](docs/implementation-plan.md).

## Стек

Flutter 3.44 (Dart 3.12), Material 3 с собственной темой, Riverpod 3, go_router 18, Dio 5, flutter_secure_storage 11, shared_preferences, intl, gen-l10n (казахский — эталон, русский).

## Структура

```
lib/
  main.dart, app.dart          запуск, тема, языки
  core/                        конфигурация, сеть, деньги и количества, тема, общие виджеты, маршруты
  features/<раздел>/data       модели и репозитории API
  features/<раздел>/ui         экраны
  l10n/app_kk.arb, app_ru.arb  тексты интерфейса
test/                          unit и widget-тесты; integration/ — проверка на настоящем API
```

## Адрес API

Адрес задаётся при сборке: `--dart-define=API_BASE_URL=...` или файлом `--dart-define-from-file=config/dev.json` (образец — `config/dev.example.json`, файлы `config/*.json` не коммитятся). Адрес заканчивается на `/api/v1`.

`localhost` на телефоне и в эмуляторе — это сам телефон, а не компьютер:

| Где запускается | Адрес API на компьютере | `API_BASE_URL` |
|---|---|---|
| Android-эмулятор | `make up` (Nginx, порт 8088) | `http://10.0.2.2:8088/api/v1` — по умолчанию в debug |
| Android-эмулятор | `make api` (порт 8081) | `http://10.0.2.2:8081/api/v1` |
| iOS-симулятор | `make up` | `http://127.0.0.1:8088/api/v1` — по умолчанию в debug |
| Телефон по USB (Android) | `make up` | `http://127.0.0.1:8088/api/v1` + `adb reverse tcp:8088 tcp:8088` |
| Телефон в той же Wi-Fi | `make up` с `HTTP_BIND=0.0.0.0` в `.env` | `http://<IP компьютера>:8088/api/v1` |
| Сборка для production | публичный домен | `https://qurylys-b2b.kz/api/v1` — файл `config/prod.json` (образец `config/prod.example.json`), обязателен для release |

HTTP без шифрования разрешён только в debug и profile сборках Android (`src/debug`, `src/profile`) и только для локальной сети на iOS (`NSAllowsLocalNetworking`). Release-сборка ходит только по HTTPS; без `API_BASE_URL` она не запустится.

## Запуск

Один раз:

```bash
cd flutter
flutter pub get
```

Backend с демо-данными (из корня репозитория, см. корневой README):

```bash
make up            # API за Nginx на http://127.0.0.1:8088
make seed-docker   # демо-данные (по желанию)
```

Коды подтверждения при `CONTACT_DELIVERY=local` смотреть командой `make outbox` (при API на хосте) или в файле outbox контейнера.

### Android-эмулятор

```bash
flutter emulators                       # список
flutter emulators --launch <имя>        # запустить
flutter run -d emulator-5554            # API по умолчанию: http://10.0.2.2:8088/api/v1
# API на хосте через make api:
flutter run -d emulator-5554 --dart-define=API_BASE_URL=http://10.0.2.2:8081/api/v1
```

### Физический Android-телефон

Включите «Отладку по USB», подключите телефон, проверьте `flutter devices`.

```bash
adb -s <id> reverse tcp:8088 tcp:8088
flutter run -d <id> --dart-define=API_BASE_URL=http://127.0.0.1:8088/api/v1
```

Без кабеля: в корневом `.env` поставьте `HTTP_BIND=0.0.0.0`, перезапустите `make up` и укажите IP компьютера в той же сети: `--dart-define=API_BASE_URL=http://192.168.1.10:8088/api/v1`. Не открывайте этот порт в интернет.

### Production API на телефоне

Release-сборка ходит только по HTTPS и не требует `adb reverse`: телефон работает через Wi-Fi или мобильный интернет.

```bash
cp config/prod.example.json config/prod.json   # один раз
flutter build apk --release --dart-define-from-file=config/prod.json
adb -s <id> install -r build/app/outputs/flutter-apk/app-release.apk
# или сразу: flutter run -d <id> --release --dart-define-from-file=config/prod.json
```

Release подписывается upload-ключом из `android/key.properties` (вне git); без него release-сборка останавливается. Сборка AAB, ключ и материалы для Google Play — [docs/google-play.md](docs/google-play.md).

### Тестовое приложение для стенда

Отдельное приложение «QURYLYS Стенд» (`kz.qurylys.qurylys_mobile.stand`) ставится рядом с обычным и не трогает его данные и сессию. Свойство Gradle `qurylysStand` задаётся переменной окружения: `flutter build` не передаёт `-P`.

```bash
cp config/stand.example.json config/stand.json   # адрес стенда, по умолчанию localhost:8096
adb -s <id> reverse tcp:8096 tcp:8096
ORG_GRADLE_PROJECT_qurylysStand=true flutter build apk --release --dart-define-from-file=config/stand.json
adb -s <id> install -r build/app/outputs/flutter-apk/app-release.apk
```

Без переменной собирается обычное приложение `kz.qurylys.qurylys_mobile`. Не собирайте стендовое приложение с `config/prod.json`. На MIUI первая установка нового пакета требует «Установка через USB» в настройках разработчика.

**Установка на телефон по шагам** (сборка для стенда приёмки — `make stand-apk` в `chore/dev-automation`, файл в `flutter/release/stand/<дата-время>-<коммит>/`, вне git):

Короткий путь: телефон подключён кабелем (шаги 2–3), затем `make stand-phone` — шаги 4–6 и запуск приложения одной командой; после переподключения кабеля — `scripts/stand-phone.sh reverse`. Интеграционные тесты приложения с настоящим backend локально — `make test-flutter-integration`.

1. На компьютере запущен стенд (`scripts/acceptance.sh up`), API отвечает на `http://localhost:8193/api/v1/health`.
2. На телефоне: «Настройки → О телефоне» — семь нажатий на «Номер сборки»; затем «Для разработчиков → Отладка по USB» (на MIUI ещё «Установка через USB»).
3. Подключить кабелем, подтвердить на телефоне доступ компьютера; `adb devices` показывает телефон как `device`.
4. Сверить файл: `sha256sum -c qurylys-stand-8193.apk.sha256`.
5. `adb -s <id> install -r qurylys-stand-8193.apk` — ставится «QURYLYS Стенд» рядом с обычным приложением. Ошибка `INSTALL_FAILED_UPDATE_INCOMPATIBLE` значит, что стоит такой же пакет с другой подписью: удалить «QURYLYS Стенд» (`adb uninstall kz.qurylys.qurylys_mobile.stand`) и поставить снова.
6. `adb -s <id> reverse tcp:8193 tcp:8193` — после каждого переподключения кабеля и перезапуска adb.
7. Открыть «QURYLYS Стенд», войти тестовым поставщиком стенда; код входа приходит в почтовый ящик стенда (`scripts/acceptance.sh code <email>`).
8. Проверка заявки: «Заявки на новые товары → Новая заявка» → конечная категория → характеристики (отмеченные «*» обязательны) → описание RU/KK → «Добавить фотографии» → «Снять камерой» или «Выбрать из галереи» (до 5, первая — главная) → «Отправить на модерацию». Заявка видна MRX на сайте стенда, фото — в карточке заявки.
9. Камера: отмена съёмки ничего не добавляет; запрет доступа к камере (iOS, или камера отключена на Android) — сообщение с подсказкой открыть настройки. Восстановление: «Для разработчиков → Не сохранять действия» (Don't keep activities) включить, снять фото, вернуться — приложение перезапустится, при следующем открытии формы снимок добавится с сообщением «Снимок, сделанный до перезапуска приложения, добавлен». После проверки настройку выключить.

### iOS

Нужен macOS с Xcode и CocoaPods.

```bash
flutter run -d <симулятор>                                   # API по умолчанию: http://127.0.0.1:8088/api/v1
flutter build ios --no-codesign --dart-define=API_BASE_URL=https://<домен>/api/v1
```

### Сборка

```bash
flutter build apk --debug
flutter build apk --release --dart-define=API_BASE_URL=https://<домен>/api/v1
flutter build appbundle --release --dart-define=API_BASE_URL=https://<домен>/api/v1
```

Release подписывается upload-ключом (`android/key.properties`, вне git); AAB для Google Play — [docs/google-play.md](docs/google-play.md).

## Проверки

```bash
flutter analyze
flutter test                                  # unit и widget; интеграционные пропускаются
```

Интеграционный тест создаёт пользователей и компании. Запускайте его только на локальном или тестовом backend, никогда на production:

```bash
QURYLYS_API_BASE_URL=http://127.0.0.1:8081/api/v1 \
QURYLYS_OUTBOX=<CONTACT_LOCAL_DIR> \
QURYLYS_ADMIN_CONTACT=<email администратора> \
QURYLYS_ADMIN_PASSWORD_FILE=<файл с паролем, chmod 600> \
flutter test test/integration/api_smoke_test.dart
```

В GitHub Actions (`.github/workflows/ci.yml`) задача `flutter` ставит Flutter 3.44.0 из официального архива с проверкой SHA-256 и выполняет `pub get --enforce-lockfile`, `dart format`, проверку `gen-l10n`, `flutter analyze` и `flutter test` без интеграционных тестов. Задача `flutter-integration` запускает этот тест на временном backend той же ревизии: пустой PostgreSQL, миграции, демо-seed, сгенерированный администратор, `CONTACT_DELIVERY=local`. Production не используется.

Администратор создаётся командой `make admin-create`. Тест выдаёт ему разрешения каталога, чтобы создать категорию, бренд и карточку, и создаёт отдельного пользователя MRX для одобрения компании.

## Безопасность

- Сессия — cookie API (`qurylys_session`, в production `__Host-qurylys_session`). Приложение хранит только её значение во `flutter_secure_storage` (Keystore / Keychain), удаляет при выходе и при ответе `401 unauthorized`. Резервное копирование Android выключено (`allowBackup="false"`), чтобы зашифрованная запись не попала на другое устройство.
- Изменяющие запросы несут `X-Qurylys-Csrf: 1`, как требует API.
- Каждый запрос несёт `X-Qurylys-Features` (`clientFeatures` в `api_client.dart`: типы характеристик, которые приложение умеет заполнять, сейчас `multi_enum`). Приложению без нужной возможности сервер отдаёт шаблон категории с 409 `client_update_required`, и оно просит обновиться ([docs/catalog.md](../docs/catalog.md)).
- Пароли, коды и cookie не пишутся в журнал. Логирующего перехватчика Dio нет.
- Диагностика входа включается только при сборке с `--dart-define=AUTH_TRACE=true`: в журнал (`adb logcat -s flutter`, тег `QURYLYS-AUTH`) попадают шаги входа, HTTP-статусы `/auth` и `/me`, имя cookie и результат записи в хранилище — без паролей, контактов, тел запросов и значений cookie. Обычные сборки этих строк не содержат.
- Роли и права проверяет сервер; приложение только скрывает недоступные разделы.
- Деньги — целые тиыны (`int`), количества — десятичные строки; `double` для сумм не используется.
