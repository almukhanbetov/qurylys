# Дизайн-система и утверждённые страницы

Состояние на 18.12.2026. Документ фиксирует то, что уже есть в коде. Перед изменением страницы, макета или общего компонента прочитайте разделы 7–9.

## 1. Палитра

Источник — `@theme` в [globals.css](../frontend/src/app/globals.css). Другие цвета не вводить; в компонентах — только классы Tailwind из этих токенов (`bg-brand-900`, `text-ink-500`, …).

| Токен | HEX | Где используется |
|---|---|---|
| `brand-50` | `#f2f8f5` | светлый фон кнопок «secondary», полей входа |
| `brand-100` | `#e5f1eb` | выделение, бейджи, начало градиента левой колонки входа |
| `brand-200` | `#c8e0d4` | рамки «secondary», рамки номеров 01–03 на входе |
| `brand-300` | `#9bc6b2` | полоса прокрутки, разделитель на входе |
| `brand-400` | `#64a287` | |
| `brand-500` | `#3c8469` | |
| `brand-600` | `#2b7760` | обводка фокуса |
| `brand-700` | `#216b54` | основные кнопки, ссылки |
| `brand-800` | `#1a5442` | наведение на основную кнопку |
| `brand-900` | `#123d32` | шапка сайта, заголовки, подложка логотипа, `themeColor` |
| `brand-950` | `#0c2a22` | подвал |
| `ink-50` | `#f5f7f5` | фон страниц маркетплейса |
| `ink-100` | `#e6ebe8` | рамки карточек (`ring-ink-100`) |
| `ink-200` | `#d5dcd8` | рамки карточек и полей |
| `ink-300` | `#b8c2bd` | рамки полей, отключённые кнопки |
| `ink-400` | `#7d8a83` | |
| `ink-500` | `#5f6c65` | второстепенный текст, подсказки |
| `ink-600` | `#4c5852` | |
| `ink-700` | `#38443e` | |
| `ink-800` | `#2a362f` | |
| `ink-900` | `#1f2a25` | основной текст |
| `accent-400` | `#e7b44e` | только логотип и промо-акценты |

Производные оттенки — через `color-mix` из этих токенов, например фон страниц входа `color-mix(accent-400 5%, white)`. Красный и янтарный Tailwind (`red-*`, `amber-*`) — только для ошибок, предупреждений и метки «Демо».

## 2. Логотип

Один знак — здание янтарного цвета `#e7b44e` (решение от 18.12.2026: значок DIDAR не используется). Источники:

- [Logo.tsx](../frontend/src/components/layout/Logo.tsx): `Logo` — для тёмных поверхностей (шапка, подвал): «QURYLYS» белым, подпись янтарным. `BrandLogo` — для светлых (страницы входа): знак на подложке `brand-900`, «QURYLYS B2B» цветом `brand-900`, слоган `auth.slogan`. Оба рисуют один и тот же контур `Building`.
- [icon.svg](../frontend/src/app/icon.svg) — значок вкладки: тот же знак на `#123d32`.

Логотип всегда ведёт на главную `/`.

## 3. Типографика

- Шрифт: системный стек `--font-sans` (`system-ui, -apple-system, "Segoe UI", Roboto, "Noto Sans", …`), веб-шрифты не загружаются.
- Заголовки страниц: `text-2xl`–`text-3xl`, `font-extrabold`/`font-bold`, `text-brand-900` или `text-ink-900`. Заголовок левой колонки входа: `clamp(38px, 3.3vw, 50px)`, межбуквенный `-0.04em`.
- Основной текст: `text-sm`/`text-base`; подписи и подсказки: `text-xs`–`text-[13px]`, `text-ink-500`.
- Поля ввода на касание — не меньше `text-base` (16px), иначе iOS увеличивает страницу; мельче (`text-sm`) — только при `pointer-fine`.
- Тексты интерфейса — только в словарях `kk.ts` (эталон) и `ru.ts`.

## 4. Контейнеры и отступы

- Маркетплейс: `mx-auto max-w-[1600px] px-4 sm:px-6` (шапка, подвал, страницы). Текстовые страницы — `max-w-3xl`/`max-w-5xl`.
- Страницы входа: контейнер `max-w-[1126px]`, `min-h-[700px]` на `lg`, колонки `46fr / 54fr`, на телефоне — одна колонка `max-w-[560px]`.
- Шаг отступов — сетка Tailwind (4px): между полями формы `space-y-3`/`space-y-4`, внутри карточек `p-4 sm:p-6`, между секциями главной `mt-10`–`mt-16`.
- Скругления: карточки и панели `rounded-2xl`, кнопки и поля `rounded-xl` (поля входа `rounded-[10px]`), контейнер входа `rounded-[20px]`, бейджи `rounded-full`.

## 5. Компоненты

| Что | Где | Правило |
|---|---|---|
| Кнопки | [Button.tsx](../frontend/src/components/ui/Button.tsx) | `primary` — `bg-brand-700`, наведение `brand-800`; `secondary` — `bg-brand-50` с рамкой `brand-200`; `ghost`; `UnavailableButton` — отключённая с меткой «Жақында/Скоро». Новых вариантов кнопок вне этого файла не заводить. |
| Поля | [Field.tsx](../frontend/src/components/ui/Field.tsx) | `h-11 rounded-xl border-ink-300`, фокус `brand-700` + `ring-brand-200`; подсказка `text-xs text-ink-500`. Поля формы входа — `LoginField` в [LoginForm.tsx](../frontend/src/features/auth/LoginForm.tsx): `h-12`, фон `brand-50/50`, рамка `ink-200`. |
| Ошибки и сообщения | `Alert` в Field.tsx | `error`/`success`/`info`. |
| Карточки | `Card` в Field.tsx, карточки товаров и поставщиков | белый фон, `rounded-2xl`, рамка `border-ink-200` или `ring-1 ring-ink-100`, тень только при наведении. |
| Бейджи | [Badge.tsx](../frontend/src/components/ui/Badge.tsx) | `brand`, `demo` (обязателен для демо-данных), `attention`, `muted`, `danger`. |
| Иконки | [Icon.tsx](../frontend/src/components/ui/Icon.tsx) | линейные SVG 24×24; новые иконки — только туда. |
| Состояния | [StateMessage.tsx](../frontend/src/components/ui/StateMessage.tsx), [Skeleton.tsx](../frontend/src/components/ui/Skeleton.tsx) | загрузка, пусто, ошибка с повтором — на каждом экране с данными. |
| Язык | [LanguageSwitcher.tsx](../frontend/src/components/layout/LanguageSwitcher.tsx) | `LanguageSwitcher` (KZ/RU) — шапка маркетплейса; `LanguageSelect` (список) — страницы входа. Оба пишут cookie через `setLocale`. |

Глобальные стили — только токены и `@layer base` в `globals.css`. Стили, которые меняют вид всех элементов одного типа (`button`, `input`, `h1` и т. п.), не добавлять: они меняют сразу все страницы.

## 6. Адаптивность

- Точки Tailwind: `sm` 640, `md` 768, `lg` 1024, `xl` 1280, `2xl` 1536 px. Проверяемые ширины: 320, 390, 768, 1024, 1366, 1440, 1920.
- Горизонтальной прокрутки нет ни на одной ширине.
- Наведение и раскрывающиеся меню — только при `any-pointer-fine`; на касание — раскрытие на месте.
- Вход: две колонки с `lg`; ниже — короткий заголовок сверху и форма, номера 01–03 и нижняя строка скрыты.

## 7. Макеты (layouts)

| Группа маршрутов | Макет | Состав |
|---|---|---|
| все | [app/layout.tsx](../frontend/src/app/layout.tsx) | `<html lang>`, `globals.css`, `I18nProvider`. Здесь ничего видимого не добавлять. |
| `(public)` | [app/(public)/layout.tsx](<../frontend/src/app/(public)/layout.tsx>) — макет маркетплейса | `Header` (тёмная шапка: логотип, поиск, «Вход»/«Регистрация», язык, главное меню `MainNav`) → `main` → `Footer`. |
| `(cabinet)/account` | [account/layout.tsx](<../frontend/src/app/(cabinet)/account/layout.tsx>), `account/admin/**/layout.tsx` | кабинет. Макет выбирается по активной компании: у поставщика — `SupplierShell` ([features/supplier](../frontend/src/features/supplier/SupplierShell.tsx)): постоянные `SupplierSidebar` (логотип, компания, меню со своей прокруткой, сворачивание, поддержка) и `SupplierHeader` (поиск по своим товарам, язык, профиль, выход), без шапки и подвала маркетплейса. Остальным (покупатель, без компании, администратор, MRX, модератор) — прежний вид: `MarketplaceFrame` ([MarketplaceFrame.tsx](../frontend/src/components/layout/MarketplaceFrame.tsx), тот же `Header`/`Footer`, что у `(public)`) и `AccountShell`. Адреса `/account/**` не менялись; администрирование — свои проверки прав. Страницы кабинета лежат в группе `account/(work)` с макетом `CabinetFrame`. `/account/admin/**` в сессии SA (вход с кодом SA) — `SAShell` ([features/super-admin](../frontend/src/features/super-admin/SAShell.tsx)): тёмный `SASidebar` (логотип, карточка SA, меню по группам со своей прокруткой, сворачивание той же cookie, что у поставщика, «Жақында/Скоро» у следующих этапов, «Нет права» у разделов каталога без разрешения), `SAHeader` (поиск пользователя, язык, профиль), `SAContent` (до 1600 px), главная `SADashboard`; этап 3: компании и карточка компании, «Проверка компаний» (`VerificationViews`, только просмотр), «Журнал действий» (`AuditView`), «Настройки» (`SettingsView`), модерация каталога `/account/admin/catalog-moderation` (старый адрес `/account/catalog-moderation` в своём кабинете остаётся). Без сессии SA — `CabinetFrame` и `AdminNav`. |
| `(auth)` | [app/(auth)/layout.tsx](<../frontend/src/app/(auth)/layout.tsx>) — `/register/account` и `/forgot` | светлая шапка с `BrandLogo` и слоганом, без меню, поиска и подвала; страница — `AuthCard` ([AuthCard.tsx](../frontend/src/features/auth/AuthCard.tsx)): слева `LoginIntro`, справа выбор языка, заголовок и форма. |

Вход `/login` с 18.12.2026 — в макете `(public)`, как регистрация компании `/register`: общие `Header`, `MainNav` и `Footer`, меняется только содержимое (`AuthCard` с `LoginIntro` и `LoginForm`). Поэтому изменение шапки, меню или подвала меняет и вход — эталоны входа проверяют это (раздел 9). Макет `(auth)` не импортирует `Header`, `MainNav`, `SearchForm` и `Footer`; это проверяет тест «auth layout».

## 8. Страницы и маршруты

Маркетплейс `(public)`:

| Маршрут | Страница | Основные компоненты |
|---|---|---|
| `/` | Главная | `features/home` |
| `/catalog` | Каталог | `features/catalog` (`CategoryFilter`, фильтры, сетка товаров) |
| `/categories` | Категории | сама страница (`components/ui`) |
| `/brands`, `/brands/[id]` | Бренды | `features/public` |
| `/suppliers`, `/suppliers/[id]` | Поставщики | `features/suppliers` |
| `/products/[id]` | Товар | `features/products` |
| `/promotions` | Акции | `features/promotions` |
| `/delivery` | Доставка | `features/public` |
| `/assistant` | ИИ-помощник («Скоро») | `features/public`, `features/home` |
| `/register` | Регистрация компании | `features/registration/BusinessRegistration` |
| `/login` | Вход | `AuthCard`, `LoginForm` |
| `/account/**` | Кабинет и администрирование | `features/account`, `features/supplier` (кабинет поставщика), `features/admin`, `features/seller-offers`, `features/catalog-requests` |

Макет `(auth)`:

| Маршрут | Страница | Форма |
|---|---|---|
| `/register/account` | Регистрация аккаунта сотрудника (без компании) | `RegisterForm` |
| `/forgot` | Восстановление пароля | `ForgotForm` |

Нет и пока не создаются (решение от 18.12.2026, ждут утверждённых текстов): «Политика конфиденциальности», «Пользовательское соглашение». Флажки согласия в регистрации ссылок на них не имеют.

## 9. Утверждённые страницы и визуальные эталоны

Эталоны — снимки в [frontend/e2e/\_\_screenshots\_\_/linux](../frontend/e2e/__screenshots__/linux): `desktop-ru-<имя>.png` (1440×900, русский, вся страница) и `mobile-kk-<имя>.png` (390×844, казахский, вся страница). Как запускать — [testing/visual.md](testing/visual.md).

**Правило.** Эталоны не перезаписываются ради прохождения тестов. Если тест показал разницу:

- разница случайна — исправляется код;
- вид изменён намеренно — он вместе с новым эталоном принимается только после согласования с заказчиком;
- `--update-snapshots` запускается только после такого согласования, а в PR показываются снимки до и после.

Это касается и смены тестовых данных стенда.

| Страница | Маршрут | Макет | Компоненты | Эталон `<имя>` | Статус |
|---|---|---|---|---|---|
| Главная | `/` | маркетплейс | `features/home` | `home` | утверждена 17.12.2026, `e412fd7` (PR #25) |
| Каталог | `/catalog` | маркетплейс | `features/catalog` | `catalog` | утверждён 17–18.12.2026, `6383af9` (PR #22), `97ef1ff` (PR #27) |
| Категории | `/categories` | маркетплейс | страница, `components/ui` | `categories` | закреплена текущим видом, отдельно не утверждалась |
| Бренды | `/brands` | маркетплейс | `features/public` | `brands` | закреплена текущим видом |
| Бренд | `/brands/[id]` | маркетплейс | `features/public` | `brands-detail` | закреплена текущим видом |
| Поставщики | `/suppliers` | маркетплейс | `features/suppliers` | `suppliers` | утверждена 18.12.2026, `30d0012` (PR #26) |
| Поставщик | `/suppliers/[id]` | маркетплейс | `features/suppliers`, `features/public` | `suppliers-detail` | утверждена вместе со списком, `30d0012` (PR #26) |
| Товар | `/products/[id]` | маркетплейс | `features/products` | `products-detail` | закреплена текущим видом |
| Акции | `/promotions` | маркетплейс | `features/promotions` | `promotions` | утверждена 17.12.2026, `6455153` (PR #24) |
| Доставка | `/delivery` | маркетплейс | `features/public` | `delivery` | утверждена 17.12.2026, `6455153` (PR #24) |
| ИИ-помощник | `/assistant` | маркетплейс | `features/public`, `features/home` | `assistant` | закреплена текущим видом («Скоро») |
| Регистрация компании | `/register` | маркетплейс | `features/registration` | `register` | закреплена текущим видом; макет не менялся по решению от 18.12.2026 |
| Вход | `/login` | маркетплейс | `Header`, `MainNav`, `Footer`; `AuthCard`, `LoginIntro`, `LoginForm` | `login`, а также `reference-kk-login`, `reference-ru-login` (1536×960) | панель — утверждена 18.12.2026, `7958b3c` (PR #28), образец — скриншот DIDAR `вход.jpeg`; общий макет с регистрацией — утверждён 18.12.2026, ветка `feature/page-architecture`; подсказка «Код роли» дополнена кодом SA — эталоны обновлены с согласия заказчика 19.12.2026, ветка `feature/super-admin` |
| Регистрация аккаунта | `/register/account` | вход | `AuthCard`, `RegisterForm` | `register-account` | ветка `feature/page-architecture`, ждёт приёмки |
| Восстановление пароля | `/forgot` | вход | `AuthCard`, `ForgotForm` | `forgot` | ветка `feature/page-architecture`, ждёт приёмки |

Кабинет поставщика (этап 2, ветка `feature/supplier-cabinet`, ждёт приёмки) снимается с тестовым входом: эталоны `cabinet-*` ([testing/visual.md](testing/visual.md), «Кабинет поставщика»). Кабинет SA (этап 2, ветка `feature/super-admin`, ждёт приёмки) снимается с входом по коду SA: эталоны `sa-*` ([testing/visual.md](testing/visual.md), «Кабинет SA»). Остальные страницы кабинета и администрирования эталонов не имеют.

Данные на снимках — демо-данные и набор [visual-stand.sql](../frontend/e2e/fixtures/visual-stand.sql) с пометкой «ТЕСТ»: один проверенный поставщик, один бренд и одно предложение.

Отличия входа от эталона DIDAR, согласованные заранее: логотип QURYLYS; логин — email или телефон; код роли необязателен, подсказка под ним — действующая; флажка «Автоматический вход» нет (сессия и так до 30 дней); ссылка «Забыли пароль?» на его месте.

## 10. История: почему менялась страница входа

- Вход в QURYLYS с 24.11.2026 (`30c1cef`) был узкой карточкой `AuthCard` внутри макета маркетплейса. Дизайн с двумя колонками существовал только в DIDAR — отдельном статическом приложении вне этого репозитория.
- Поэтому при каждой переделке шапки и меню (`23b4ecf` 11.12, `6455153` 17.12, `e412fd7` 17.12) менялся и вид входа: страница наследовала шапку, меню, поиск и подвал маркетплейса. Отдельного макета, списка утверждённых страниц и визуальных тестов не было, и изменения никто не замечал.
- 18.12.2026 вход перенесён в отдельный макет `(auth)` (PR #28), затем туда же переведены `/forgot` и `/register/account`, панель входа вынесена в один компонент `AuthCard`, добавлены визуальные тесты.
- В тот же день по решению заказчика вход вернули в общий макет маркетплейса, как у «Регистрации компании»: шапка, меню и подвал — общие, двухколоночная панель входа не изменилась. Теперь изменения шапки и меню видны и на входе намеренно, а эталоны входа это фиксируют.
