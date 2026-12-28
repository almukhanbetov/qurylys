// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appTitle => 'QURYLYS B2B';

  @override
  String get home => 'Главная';

  @override
  String get catalog => 'Каталог';

  @override
  String get cart => 'Корзина';

  @override
  String get cabinet => 'Кабинет';

  @override
  String get loading => 'Загрузка';

  @override
  String get retry => 'Повторить';

  @override
  String get clear => 'Очистить';

  @override
  String get all => 'Все';

  @override
  String get save => 'Сохранить';

  @override
  String get saved => 'Сохранено';

  @override
  String get edit => 'Изменить';

  @override
  String get confirm => 'Подтвердить';

  @override
  String get accept => 'Принять';

  @override
  String get decline => 'Отклонить';

  @override
  String get required => 'Заполните поле';

  @override
  String get demo => 'Демо';

  @override
  String get verified => 'Проверен';

  @override
  String get status => 'Статус';

  @override
  String get history => 'История';

  @override
  String get you => 'вы';

  @override
  String get untitled => 'Без названия';

  @override
  String get language => 'Язык';

  @override
  String get offlineTitle => 'Нет подключения';

  @override
  String get offlineBody => 'Проверьте подключение к интернету и повторите.';

  @override
  String get sessionExpiredTitle => 'Сессия завершена';

  @override
  String get sessionExpiredBody => 'Сессия истекла или была завершена на другом устройстве. Войдите снова.';

  @override
  String get forbiddenTitle => 'Нет доступа';

  @override
  String get forbiddenBody => 'Этот раздел недоступен для вашей роли или выбранной компании.';

  @override
  String get notFoundTitle => 'Не найдено';

  @override
  String get notFoundBody => 'Страницы нет или она вам недоступна.';

  @override
  String get errorTitle => 'Что-то пошло не так';

  @override
  String get errorGeneric => 'Не удалось выполнить действие. Попробуйте позже.';

  @override
  String get errInvalidCredentials => 'Неверный контакт или пароль.';

  @override
  String get errInvalidCode => 'Код неверный или устарел. Запросите новый.';

  @override
  String get errWrongPassword => 'Текущий пароль указан неверно.';

  @override
  String get errInvalidPassword => 'Пароль слишком простой или неподходящей длины.';

  @override
  String get errInvalidContact => 'Укажите email или телефон в формате +7.';

  @override
  String get errChannelUnavailable => 'Отправить код на этот контакт пока нельзя. Используйте email.';

  @override
  String get errRateLimited => 'Слишком много попыток. Повторите позже.';

  @override
  String get errCompanyContext => 'Активная компания изменилась. Данные обновлены.';

  @override
  String get errCompanySuspended => 'Компания приостановлена.';

  @override
  String get errBinTaken => 'Компания с этим БИН уже зарегистрирована.';

  @override
  String get errInvalidBin => 'БИН/ИИН — 12 цифр с верной контрольной цифрой.';

  @override
  String get errDocumentRequired => 'Приложите документы к заявке (в веб-версии).';

  @override
  String get errCompanyIncomplete => 'Заполните все данные компании.';

  @override
  String get errVerificationState => 'Состояние заявки на проверку изменилось. Обновите страницу.';

  @override
  String get errVersionConflict => 'Данные уже изменил кто-то другой. Проверьте актуальную версию.';

  @override
  String get errOfferExists => 'У вас уже есть предложение на этот товар.';

  @override
  String get errSkuTaken => 'Этот артикул продавца уже используется в компании.';

  @override
  String get errNotPublishable => 'Предложение пока нельзя опубликовать: смотрите причины.';

  @override
  String get errCardUnavailable => 'Эта карточка товара недоступна.';

  @override
  String get errRequestNotEditable => 'Заявку сейчас нельзя изменить.';

  @override
  String get errGtinExists => 'Товар с таким GTIN уже есть.';

  @override
  String get errNotSupplier => 'У компании нет направления «Поставщик».';

  @override
  String get errAlreadyMember => 'Вы уже состоите в этой компании.';

  @override
  String get errLastOwner => 'Нельзя убрать последнего владельца.';

  @override
  String get errInvalidInput => 'Проверьте введённые данные.';

  @override
  String get heroTitle => 'Стройматериалы в одном месте';

  @override
  String get heroSubtitle => 'B2B-маркетплейс для компаний Казахстана';

  @override
  String get searchHint => 'Поиск товара или бренда';

  @override
  String get categories => 'Категории';

  @override
  String get newProducts => 'Новинки';

  @override
  String get brands => 'Бренды';

  @override
  String get brand => 'Бренд';

  @override
  String get suppliers => 'Поставщики';

  @override
  String get supplier => 'Поставщик';

  @override
  String get allProducts => 'Все товары';

  @override
  String get allInCategory => 'Все товары категории';

  @override
  String get allCategories => 'Все категории';

  @override
  String get noCategories => 'Категорий пока нет';

  @override
  String get category => 'Категория';

  @override
  String get filters => 'Фильтры';

  @override
  String get sort => 'Сортировка';

  @override
  String get sortNewest => 'Сначала новые';

  @override
  String get sortPriceAsc => 'Сначала дешёвые';

  @override
  String get sortPriceDesc => 'Сначала дорогие';

  @override
  String get sortOffers => 'По числу предложений';

  @override
  String get sortShortNewest => 'Сначала новые';

  @override
  String get sortShortPriceAsc => 'Сначала дешёвые';

  @override
  String get sortShortPriceDesc => 'Сначала дорогие';

  @override
  String get sortShortOffers => 'По предложениям';

  @override
  String get resetFilters => 'Сбросить';

  @override
  String get showResults => 'Показать';

  @override
  String get nothingFound => 'Ничего не найдено';

  @override
  String get nothingFoundBody => 'Измените запрос или сбросьте фильтры.';

  @override
  String get fromPrice => 'Цена от';

  @override
  String get noPublicPrice => 'Настоящих предложений пока нет';

  @override
  String get product => 'Товар';

  @override
  String get catalogNo => 'Артикул каталога';

  @override
  String get unit => 'Единица измерения';

  @override
  String get gtin => 'GTIN';

  @override
  String get gtinNotConfirmed => 'Не подтверждён';

  @override
  String get characteristics => 'Характеристики';

  @override
  String get description => 'Описание';

  @override
  String get offers => 'Предложения';

  @override
  String get noOffers => 'Настоящих предложений на этот товар пока нет.';

  @override
  String get retailPriceNote =>
      'Розничная цена (РРЦ) проверенных поставщиков за базовую единицу. Доставка в цену не входит.';

  @override
  String get demoOffersNote =>
      'Это не настоящие предложения: они не участвуют в сравнении, минимальной цене и сортировке, купить по ним нельзя.';

  @override
  String get notEnoughStock => 'Недостаточно остатка';

  @override
  String get deliveryAvailable => 'Есть доставка';

  @override
  String get searchBrands => 'Поиск бренда';

  @override
  String get noBrands => 'Брендов пока нет';

  @override
  String get noBrandsBody => 'Здесь появятся бренды, у которых есть опубликованные товары из справочника.';

  @override
  String get searchSuppliers => 'Поиск поставщика';

  @override
  String get allCities => 'Все города';

  @override
  String get noSuppliers => 'Проверенных поставщиков пока нет';

  @override
  String get noSuppliersBody => 'Здесь появятся компании-поставщики, прошедшие проверку.';

  @override
  String get verifiedMeaning => 'Отметка означает, что компания прошла проверку, но не является гарантией сделки.';

  @override
  String get assortment => 'Ассортимент';

  @override
  String get assortmentSoon => 'Здесь появятся предложения, опубликованные поставщиком.';

  @override
  String get cartSoonTitle => 'Корзина скоро';

  @override
  String get cartSoonBody => 'Оформление заказов пока недоступно: корзина и заказы на платформе ещё не запущены.';

  @override
  String get cartSoonRules =>
      'При запуске: отдельная корзина на каждого продавца, один заказ — один продавец, розница — больше 50 000 ₸. Платформа не принимает оплату и не организует доставку.';

  @override
  String get toCatalog => 'Перейти в каталог';

  @override
  String get ordersSoon =>
      'Оптовые цены видны на странице товара, если компания-покупатель проверена. Заказы появятся на следующем этапе.';

  @override
  String get signIn => 'Войти';

  @override
  String get signInTitle => 'Вход';

  @override
  String get signInSubtitle => 'Войдите в кабинет компании по email или телефону.';

  @override
  String get signOut => 'Выйти';

  @override
  String get signedOut => 'Вы вышли';

  @override
  String get register => 'Зарегистрироваться';

  @override
  String get registerTitle => 'Регистрация';

  @override
  String get registerSubtitle => 'Создайте аккаунт. Код подтверждения придёт на контакт.';

  @override
  String get noAccount => 'Нет аккаунта?';

  @override
  String get forgotPassword => 'Забыли пароль?';

  @override
  String get contact => 'Email или телефон';

  @override
  String get contactHelp => 'Например: name@company.kz или +7 701 000 00 00';

  @override
  String get contactRegisterHelp => 'Код придёт на этот контакт. Пока только на email.';

  @override
  String get password => 'Пароль';

  @override
  String get showPassword => 'Показать пароль';

  @override
  String get hidePassword => 'Скрыть пароль';

  @override
  String get passwordRule => 'От 10 до 128 символов, простые пароли не принимаются.';

  @override
  String get fullName => 'Имя и фамилия';

  @override
  String get getCode => 'Получить код';

  @override
  String get confirmTitle => 'Подтвердите контакт';

  @override
  String get code => 'Код';

  @override
  String get codeHelp => '6 цифр из сообщения';

  @override
  String get codeRule => 'Введите 6 цифр';

  @override
  String get changeContact => 'Изменить контакт';

  @override
  String get recoveryTitle => 'Восстановление доступа';

  @override
  String get recoverySubtitle => 'Укажите контакт аккаунта. Если аккаунт есть, на него придёт код.';

  @override
  String get recoveryCodeSent =>
      'Если аккаунт существует, на контакт отправлен код. Введите его и новый пароль. Все сессии будут завершены.';

  @override
  String get newPassword => 'Новый пароль';

  @override
  String get savePassword => 'Сохранить пароль';

  @override
  String get passwordResetDone => 'Пароль изменён. Войдите с новым паролем.';

  @override
  String get guestTitle => 'Кабинет компании';

  @override
  String get guestBody => 'Войдите, чтобы управлять предложениями, заявками и данными компании.';

  @override
  String get profile => 'Профиль';

  @override
  String get company => 'Компания';

  @override
  String get activeCompany => 'Активная компания';

  @override
  String get switchCompanyHint => 'Нажмите, чтобы выбрать другую компанию';

  @override
  String get chooseCompany => 'Выбор компании';

  @override
  String get chooseCompanyBody => 'Выберите активную компанию, чтобы работать с её разделами.';

  @override
  String get noCompanyBody => 'Вы пока не состоите ни в одной компании. Создайте компанию или примите приглашение.';

  @override
  String get createCompany => 'Создать компанию';

  @override
  String get toCabinet => 'В кабинет';

  @override
  String get roleOwner => 'Владелец';

  @override
  String get roleEmployee => 'Сотрудник';

  @override
  String get directionSupplier => 'Поставщик';

  @override
  String get directionBuyer => 'Покупатель';

  @override
  String get suspended => 'Приостановлена';

  @override
  String get companySections => 'Разделы компании';

  @override
  String get supplierSections => 'Поставщик';

  @override
  String get buyerSections => 'Покупатель';

  @override
  String get companyData => 'Данные компании';

  @override
  String get members => 'Состав';

  @override
  String get verification => 'Проверка компании';

  @override
  String get myOffers => 'Мои предложения';

  @override
  String get catalogRequests => 'Заявки на новые товары';

  @override
  String get platformStaff => 'Сотрудник платформы';

  @override
  String get staffWebOnly => 'Проверка, модерация каталога и администрирование доступны в веб-версии.';

  @override
  String get roleMrx => 'Проверяющий MRX';

  @override
  String get roleAdmin => 'Администратор';

  @override
  String get permModerate => 'Модерация каталога';

  @override
  String get permCategories => 'Категории';

  @override
  String get permBrands => 'Бренды';

  @override
  String get account => 'Аккаунт';

  @override
  String get sessions => 'Сессии';

  @override
  String get myInvitations => 'Приглашения';

  @override
  String get email => 'Email';

  @override
  String get phone => 'Телефон';

  @override
  String get contactsWebOnly => 'Сменить контакт можно в веб-версии.';

  @override
  String get changePassword => 'Смена пароля';

  @override
  String get changePasswordNote => 'Сессии на других устройствах будут завершены.';

  @override
  String get currentPassword => 'Текущий пароль';

  @override
  String get passwordChanged => 'Пароль изменён';

  @override
  String get sessionsNote => 'Устройства, с которых выполнен вход. Завершите незнакомую сессию.';

  @override
  String get unknownDevice => 'Неизвестное устройство';

  @override
  String get thisDevice => 'Это устройство';

  @override
  String get endSession => 'Завершить сессию';

  @override
  String get endOtherSessions => 'Завершить остальные сессии';

  @override
  String get otherSessionsEnded => 'Остальные сессии завершены';

  @override
  String get noInvitations => 'Приглашений нет';

  @override
  String get noInvitationsBody => 'Когда компания пригласит вас, приглашение появится здесь.';

  @override
  String get companyName => 'Название компании';

  @override
  String get editCompany => 'Изменение компании';

  @override
  String get bin => 'БИН';

  @override
  String get city => 'Город';

  @override
  String get legalAddress => 'Юридический адрес';

  @override
  String get actualAddress => 'Фактический адрес';

  @override
  String get workPhone => 'Рабочий телефон';

  @override
  String get representative => 'Представитель';

  @override
  String get directions => 'Направления';

  @override
  String get directionRequired => 'Выберите хотя бы одно направление.';

  @override
  String get keyFieldsNote => 'Изменение названия, БИН или адреса отправит компанию на повторную проверку.';

  @override
  String get membersWebOnly => 'Изменение ролей и приглашения доступны в веб-версии.';

  @override
  String get reviewerComment => 'Комментарий проверяющего';

  @override
  String get verificationMeaning => 'Проверка фиксирует только статус и не является гарантией сделки.';

  @override
  String get startVerification => 'Создать заявку на проверку';

  @override
  String get submitVerification => 'Отправить на проверку';

  @override
  String get documentsWebOnly =>
      'Загрузка документов доступна в веб-версии. После загрузки заявку можно отправить отсюда.';

  @override
  String get ownerOnlyActions => 'Действия выполняет только владелец компании.';

  @override
  String get documents => 'Документы';

  @override
  String get noDocuments => 'Документы не загружены';

  @override
  String get docRegistration => 'Свидетельство о регистрации';

  @override
  String get docAuthority => 'Полномочия';

  @override
  String get docOther => 'Другое';

  @override
  String get verifNone => 'Не проверена';

  @override
  String get verifDraft => 'Черновик заявки';

  @override
  String get verifInReview => 'На проверке';

  @override
  String get verifNeedsChanges => 'Нужны исправления';

  @override
  String get verifApproved => 'Проверена';

  @override
  String get verifRejected => 'Отклонена';

  @override
  String get verifReverification => 'Повторная проверка';

  @override
  String get evCreated => 'Создана';

  @override
  String get evSubmitted => 'Отправлена';

  @override
  String get evApproved => 'Одобрена';

  @override
  String get evChangesRequested => 'Возвращена на исправление';

  @override
  String get evRejected => 'Отклонена';

  @override
  String get evVerificationLost => 'Проверка снята';

  @override
  String get evGtinConfirmed => 'GTIN подтверждён';

  @override
  String get offer => 'Предложение';

  @override
  String get newOffer => 'Добавить товар';

  @override
  String get editOffer => 'Изменение предложения';

  @override
  String get noOffersYet => 'Предложений пока нет';

  @override
  String get noOffersYetBody => 'Выберите товар из общего каталога и укажите цену и остаток.';

  @override
  String get noOffersEmployee => 'Предложения добавляет владелец компании.';

  @override
  String get offerDraft => 'Черновик';

  @override
  String get offerPublished => 'Опубликовано';

  @override
  String get offerHidden => 'Скрыто';

  @override
  String get sellerSku => 'Артикул продавца';

  @override
  String get sellerSkuHelp => 'Ваш артикул в компании, отдельно от артикула каталога.';

  @override
  String get priceNotSet => 'Цена не указана';

  @override
  String get cannotPublish => 'Чтобы опубликовать';

  @override
  String get publishOffer => 'Опубликовать';

  @override
  String get hideOffer => 'Скрыть';

  @override
  String get vat => 'НДС';

  @override
  String get withVat => 'С НДС';

  @override
  String get withoutVat => 'Без НДС';

  @override
  String get packSize => 'Количество в упаковке';

  @override
  String get packSizeHelp => 'Заполните, если продаёте упаковками';

  @override
  String get stockLabel => 'Остаток';

  @override
  String get levelRetail => 'РРЦ (розница)';

  @override
  String get levelWholesale => 'Опт';

  @override
  String get levelLargeWholesale => 'Крупный опт';

  @override
  String get wholesalePrivate => 'Видят только проверенные покупатели';

  @override
  String get saleMode => 'Способ продажи';

  @override
  String get byPiece => 'Поштучно';

  @override
  String get byPack => 'Упаковками';

  @override
  String get minQuantityLabel => 'Минимальный заказ';

  @override
  String get stepQuantityLabel => 'Шаг (кратность)';

  @override
  String get quantityRule => 'Число, до 3 знаков после запятой';

  @override
  String get priceRule => 'Цена в тенге, до 2 знаков тиынов';

  @override
  String get catalogCard => 'Карточка каталога';

  @override
  String get pickCard => 'Выберите товар';

  @override
  String get pickCardHelp => 'Карточка из общего каталога';

  @override
  String get pickCardFirst => 'Сначала выберите товар из каталога';

  @override
  String get searchCards => 'Название, артикул или GTIN';

  @override
  String get cardMissingHint => 'Товара нет в каталоге? Отправьте заявку на новый товар.';

  @override
  String get alreadyHasOffer => 'предложение уже есть';

  @override
  String get offerSaveNote => 'Сохранение не публикует предложение. Правила (кратность, единицы) проверяет сервер.';

  @override
  String get reasonCompanySuspended => 'Компания приостановлена';

  @override
  String get reasonCompanyNotSupplier => 'У компании нет направления «Поставщик»';

  @override
  String get reasonCompanyNotVerified => 'Компания должна пройти проверку';

  @override
  String get reasonCardInactive => 'Карточка товара недоступна';

  @override
  String get reasonCardDemo => 'На демо-карточку нельзя публиковать предложение';

  @override
  String get reasonCardNeedsReview => 'Карточку должен проверить модератор';

  @override
  String get reasonCardGtin => 'GTIN карточки не подтверждён';

  @override
  String get reasonPriceMissing => 'Укажите РРЦ';

  @override
  String get reasonSkuMissing => 'Укажите артикул продавца';

  @override
  String get reasonVatMissing => 'Укажите признак НДС';

  @override
  String get catalogRequest => 'Заявка на товар';

  @override
  String get newRequest => 'Новая заявка';

  @override
  String get editRequest => 'Изменение заявки';

  @override
  String get noRequests => 'Заявок нет';

  @override
  String get noRequestsBody => 'Отправьте заявку, чтобы добавить товар, которого нет в каталоге.';

  @override
  String get reqDraft => 'Черновик';

  @override
  String get reqInReview => 'На модерации';

  @override
  String get reqNeedsChanges => 'Нужны исправления';

  @override
  String get reqApproved => 'Одобрена';

  @override
  String get reqRejected => 'Отклонена';

  @override
  String get moderatorComment => 'Комментарий модератора';

  @override
  String get nameKk => 'Название (казахский)';

  @override
  String get nameRu => 'Название (русский)';

  @override
  String get descriptionKk => 'Описание (казахский)';

  @override
  String get descriptionRu => 'Описание (русский)';

  @override
  String get gtinConfirmed => 'подтверждён';

  @override
  String get gtinSource => 'Источник GTIN';

  @override
  String get gtinSourceKind => 'Тип источника GTIN';

  @override
  String get gtinHelp => '8, 12, 13 или 14 цифр с упаковки';

  @override
  String get gtinRule => 'GTIN состоит из 8, 12, 13 или 14 цифр';

  @override
  String get srcManufacturer => 'Изготовитель';

  @override
  String get srcPackaging => 'Официальная упаковка';

  @override
  String get srcOfficialCatalog => 'Официальный каталог';

  @override
  String get requestFormNote =>
      'Заявка сохраняется черновиком. Для отправки на модерацию нужен GTIN и его источник; модератор подтверждает GTIN.';

  @override
  String get saveDraft => 'Сохранить черновик';

  @override
  String get savedDraft => 'Черновик сохранён';

  @override
  String get submitForModeration => 'Отправить на модерацию';

  @override
  String get submitted => 'Отправлено';

  @override
  String get unitPiece => 'шт';

  @override
  String get unitKg => 'кг';

  @override
  String get unitTonne => 'т';

  @override
  String get unitBag => 'мешок';

  @override
  String get unitM => 'м';

  @override
  String get unitM2 => 'м²';

  @override
  String get unitM3 => 'м³';

  @override
  String get unitLitre => 'л';

  @override
  String get unitPack => 'упак.';

  @override
  String get unitRoll => 'рулон';

  @override
  String get unitSheet => 'лист';

  @override
  String get unitPallet => 'паллет';

  @override
  String productCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товаров',
      few: '$count товара',
      one: '$count товар',
    );
    return '$_temp0';
  }

  @override
  String offerCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count предложений',
      few: '$count предложения',
      one: '$count предложение',
    );
    return '$_temp0';
  }

  @override
  String foundCount(int count) {
    return 'Найдено: $count';
  }

  @override
  String invitationsPending(int count) {
    return 'Новых приглашений: $count';
  }

  @override
  String cannotPublishCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Не выполнено $count условий публикации',
      few: 'Не выполнено $count условия публикации',
      one: 'Не выполнено $count условие публикации',
    );
    return '$_temp0';
  }

  @override
  String minOrder(String qty) {
    return 'Минимальный заказ: $qty';
  }

  @override
  String inStockQty(String qty) {
    return 'В наличии: $qty';
  }

  @override
  String stock(String qty) {
    return 'Остаток: $qty';
  }

  @override
  String minQty(String qty) {
    return 'Минимум: $qty';
  }

  @override
  String stepQty(String qty) {
    return 'Шаг: $qty';
  }

  @override
  String packPrice(String price) {
    return 'Цена упаковки: $price';
  }

  @override
  String minTotal(String price) {
    return 'Сумма минимального заказа: $price';
  }

  @override
  String pricePerUnit(String unit) {
    return 'Цена за $unit';
  }

  @override
  String deliveryDays(int min, int max) {
    return 'Доставка: $min–$max дн.';
  }

  @override
  String cardCreated(String catalogNo) {
    return 'Карточка создана: $catalogNo';
  }

  @override
  String lastActive(String when) {
    return 'Последняя активность: $when';
  }

  @override
  String expiresAt(String when) {
    return 'Действует до $when';
  }

  @override
  String codeSent(String contact) {
    return 'На $contact отправлен код из 6 цифр. Он действует 15 минут.';
  }

  @override
  String invitedBy(String name) {
    return 'Пригласил(а): $name';
  }

  @override
  String errInvalidField(String field) {
    return 'Проверьте поле: $field';
  }

  @override
  String get unsavedTitle => 'Несохранённые изменения';

  @override
  String get unsavedBody => 'Выйти без сохранения? Внесённые изменения будут потеряны.';

  @override
  String get stay => 'Остаться';

  @override
  String get leaveWithoutSaving => 'Выйти без сохранения';

  @override
  String get resetAll => 'Сбросить всё';

  @override
  String characteristicsMore(int count) {
    return 'Ещё характеристики ($count)';
  }

  @override
  String get characteristicsLess => 'Свернуть';

  @override
  String valuesMore(int count) {
    return 'Показать ещё $count';
  }

  @override
  String get valuesLess => 'Свернуть';

  @override
  String get rangeMin => 'От';

  @override
  String get rangeMax => 'До';

  @override
  String rangeFrom(String value) {
    return 'от $value';
  }

  @override
  String rangeTo(String value) {
    return 'до $value';
  }

  @override
  String get rangeInvalid => 'Укажите числа: «от» не больше «до».';

  @override
  String get facetsNone => 'Фильтров по характеристикам для этой категории пока нет.';

  @override
  String get personalSection => 'Личное';

  @override
  String get switchCompany => 'Сменить';

  @override
  String get verifNextNone => 'Чтобы публиковать предложения, отправьте компанию на проверку.';

  @override
  String get verifNextDraft => 'Завершите заявку и отправьте её на проверку.';

  @override
  String get verifNextInReview => 'Заявка на проверке. Дождитесь решения.';

  @override
  String get verifNextNeedsChanges => 'Исправьте замечания проверяющего и отправьте заявку снова.';

  @override
  String get verifNextRejected => 'Заявка отклонена. Посмотрите причину и подайте новую.';

  @override
  String get verifNextReverification => 'Данные изменились: отправьте компанию на повторную проверку.';

  @override
  String get verifNextApproved => 'Компания проверена. Отметка не гарантирует сделку.';

  @override
  String get verifNextOwnerOnly => 'Заявку подаёт владелец компании.';

  @override
  String get openVerification => 'Открыть проверку';

  @override
  String get offerBlockCard => 'Товар';

  @override
  String get offerBlockMain => 'Основное';

  @override
  String get offerBlockStock => 'Остаток и упаковка';

  @override
  String get offerBlockPrices => 'Цены';

  @override
  String stockUnitHelp(String unit) {
    return 'Сколько есть в наличии, единица: $unit';
  }

  @override
  String packSizeUnitHelp(String unit) {
    return 'Сколько единиц ($unit) в одной упаковке. Заполните, если продаёте упаковками.';
  }

  @override
  String moreReasons(int count) {
    return 'и ещё $count';
  }

  @override
  String get productDetails => 'О товаре';

  @override
  String unitPerPack(String qty) {
    return '1 упаковка = $qty';
  }

  @override
  String get packPriceLabel => 'Цена упаковки';

  @override
  String get minTotalLabel => 'Сумма минимального заказа';

  @override
  String demoPriceFrom(String price) {
    return 'Демонстрационная цена: от $price';
  }

  @override
  String get demoPriceLabel => 'Демонстрационная цена';

  @override
  String get demoOffersTitle => 'Демонстрационные предложения';

  @override
  String get priceLevel => 'Уровень цены';

  @override
  String get bestPrice => 'Лучшая цена';

  @override
  String get levelUnavailable => 'Нет этого уровня';

  @override
  String get verifiedSupplier => 'Проверенный поставщик';

  @override
  String get wholesaleGuest => 'Оптовые цены видят сотрудники проверенных компаний-покупателей.';

  @override
  String get wholesaleNotAllowed =>
      'Оптовые цены видит проверенная компания с направлением «Покупатель». Выберите такую компанию в кабинете или пройдите проверку.';

  @override
  String wholesaleFor(String company) {
    return 'Оптовые цены для компании $company';
  }

  @override
  String get deliveryNotIncluded => 'Доставка не входит в цену и согласуется с продавцом.';

  @override
  String get assortmentNote => 'Цены — РРЦ этого поставщика за базовую единицу.';

  @override
  String get assortmentEmpty => 'Опубликованных предложений пока нет';

  @override
  String get offerPublicYes => 'Показывается в каталоге';

  @override
  String get offerPublicNo => 'В каталоге не показывается';

  @override
  String get offerPublicNote =>
      'Показ определяет система: выбор «Опубликовано», проверенная компания с направлением «Поставщик» и подтверждённая незаблокированная карточка. Остаток влияет только на доступность уровня.';

  @override
  String get supplierRemovalTitle => 'Снять направление «Поставщик»?';

  @override
  String get supplierRemovalBody =>
      'Предложения и заявки сохранятся, но исчезнут из каталога: опубликованные станут скрытыми. При повторном включении компания снова пройдёт проверку, а предложения нужно будет опубликовать заново.';

  @override
  String get cancel => 'Отмена';

  @override
  String demoPriceShort(String price) {
    return 'Демо-цена: от $price';
  }

  @override
  String get brandNone => 'Без бренда';

  @override
  String brandSaved(String name) {
    return '$name (указан ранее)';
  }

  @override
  String get brandHint => 'Только бренды, разрешённые вашей компании модератором при проверке.';

  @override
  String get brandNoneAllowed =>
      'Вашей компании пока не разрешён ни один бренд. Можно отправить заявку без бренда или попросить модератора разрешить бренд.';

  @override
  String get errBrandNotAllowed =>
      'Этот бренд не разрешён вашей компании. Выберите бренд из разрешённых или оставьте «Без бренда».';

  @override
  String get pfManufacturer => 'Производитель';

  @override
  String get pfManufacturerHint => 'Компания, которая выпускает товар. Для товара с брендом обязательно.';

  @override
  String get pfCountry => 'Страна производства';

  @override
  String get pfMpn => 'Артикул производителя';

  @override
  String get pfMpnHint =>
      'Код модели с упаковки или из каталога производителя. Ваш собственный артикул указывают в предложении.';

  @override
  String get pfModel => 'Модель';

  @override
  String get pfModelHint => 'Название модели у производителя, например «ПК 300». Можно не заполнять.';

  @override
  String get pfNetWeight => 'Вес нетто';

  @override
  String get pfGrossWeight => 'Вес брутто';

  @override
  String get pfLength => 'Длина';

  @override
  String get pfWidth => 'Ширина';

  @override
  String get pfHeight => 'Высота';

  @override
  String get pfSize => 'Размеры упаковки (Д × Ш × В)';

  @override
  String get pfSizeHint => 'Для одной базовой единицы товара в упаковке. Можно не заполнять, если данных нет.';

  @override
  String get pfKg => 'кг';

  @override
  String get pfMm => 'мм';

  @override
  String pfPhotoHint(Object max) {
    return 'От 1 до $max фотографий, JPEG или PNG до 10 МБ. Первая фотография главная. Используйте только свои фотографии или те, на которые у вас есть права.';
  }

  @override
  String get pfPhotoAdd => 'Добавить фотографии';

  @override
  String get pfPhotoUploading => 'Загрузка…';

  @override
  String get pfPhotoMain => 'Главная';

  @override
  String get pfPhotoMakeMain => 'Сделать главной';

  @override
  String pfPhotoRemoveLabel(Object n) {
    return 'Убрать фотографию $n';
  }

  @override
  String pfPhotoAlt(Object n) {
    return 'Фотография $n';
  }

  @override
  String get pfPhotoCamera => 'Снять камерой';

  @override
  String get pfPhotoGallery => 'Выбрать из галереи';

  @override
  String get pfPhotoCameraDenied => 'Нет доступа к камере. Разрешите его приложению в настройках телефона.';

  @override
  String get pfPhotoGalleryDenied => 'Нет доступа к фотографиям. Разрешите его приложению в настройках телефона.';

  @override
  String get pfPhotoNoCamera => 'Камера на этом устройстве недоступна. Выберите фотографию из галереи.';

  @override
  String get pfPhotoRestored => 'Снимок, сделанный до перезапуска приложения, добавлен. Проверьте его.';

  @override
  String get pfNotSet => 'Не указано';

  @override
  String get pfChooseCategory => 'Выберите категорию: появятся её характеристики и единицы.';

  @override
  String get pfNoTemplate => 'Для этой категории характеристики ещё не заданы. Товар можно сохранить без них.';

  @override
  String get pfRequiredNote => '* — обязательные характеристики';

  @override
  String get pfYes => 'Да';

  @override
  String get pfNo => 'Нет';

  @override
  String pfFrom(Object n) {
    return 'Не меньше $n.';
  }

  @override
  String pfTo(Object n) {
    return 'Не больше $n.';
  }

  @override
  String get pfGroupCount => 'Количество';

  @override
  String get pfGroupSize => 'Сечение';

  @override
  String get pfGroupAdd => 'Добавить группу';

  @override
  String get pfGroupRemove => 'Убрать';

  @override
  String get pfSeveral => 'Можно выбрать несколько.';

  @override
  String get pfWithoutGtin => 'GTIN нет';

  @override
  String get pfNoGtinReason => 'Почему у товара нет GTIN';

  @override
  String get pfNoGtinHint =>
      'Например, товар отпускают навалом без упаковки. Причину проверяет модератор. Код придумывать нельзя.';

  @override
  String get pfOfferNow => 'Заполнить цену и остаток сейчас';

  @override
  String get pfOfferNowText =>
      'Черновик предложения сохранится вместе с заявкой. Модератор его не видит. После одобрения карточки он появится в «Моих предложениях», опубликуете его вы сами.';

  @override
  String get pfOfferLater =>
      'Цену, остаток и оптовые условия вы укажете в предложении, когда модератор одобрит карточку.';

  @override
  String get pfOfferUnit => 'Сначала выберите категорию и единицу: от них зависят поля предложения.';

  @override
  String get pfOfferKept => 'Вместе с заявкой сохранён черновик предложения. Модератор его не видит.';

  @override
  String get pfOpenOffer => 'Открыть предложение';

  @override
  String get pfNotANumber => 'Введите число.';

  @override
  String get pfNotAnInteger => 'Введите целое число.';

  @override
  String get pfOutOfRange => 'Недопустимое значение.';

  @override
  String get pfTooLong => 'Слишком длинный текст или недопустимые символы.';

  @override
  String get pfInvalidGroups => 'Укажите количество и сечение в каждой группе. Одинаковые сечения объедините.';

  @override
  String get errImageType => 'Подходят только фотографии JPEG и PNG.';

  @override
  String get errImageTooLarge => 'Фотография должна быть до 10 МБ и до 40 мегапикселей.';

  @override
  String get errImages => 'Добавьте хотя бы одну фотографию. Если фотография не сохраняется, загрузите её ещё раз.';

  @override
  String get errPackGtin => 'Штрихкод упаковки неверный: 8, 12, 13 или 14 цифр с правильной контрольной цифрой.';

  @override
  String get errPackKind => 'Этот вид упаковки не используется в категории.';

  @override
  String get errPackSize =>
      'Количество в упаковке: положительное число, для штучного товара целое. Обязательно для продажи упаковками.';

  @override
  String get errNoGtinReason => 'Укажите причину, по которой у товара нет GTIN, до 500 символов.';

  @override
  String get errGtinRequired => 'Для товара этой категории нужен GTIN.';

  @override
  String get errCategoryNotLeaf => 'Выберите категорию без подкатегорий.';

  @override
  String get errUnitNotAllowed => 'Выберите единицу, которая используется в этой категории.';

  @override
  String get errCharacteristics => 'Проверьте характеристики: отмеченные поля не заполнены или заполнены неверно.';

  @override
  String get errUpdateRequired => 'Обновите приложение, чтобы заполнять товары этой категории.';

  @override
  String get errManufacturer => 'Укажите производителя (до 200 символов). Для товара с брендом это обязательно.';

  @override
  String get errDescriptionKk => 'Заполните описание на казахском (до 2000 символов).';

  @override
  String get errDescriptionRu => 'Заполните описание на русском (до 2000 символов).';

  @override
  String get errNetWeight => 'Вес нетто: положительное число в килограммах, до 3 знаков после запятой.';

  @override
  String get errGrossWeight => 'Вес брутто: положительное число в килограммах, не меньше веса нетто.';

  @override
  String get errCategory => 'Выберите категорию.';

  @override
  String get errUnit => 'Выберите базовую единицу.';

  @override
  String get errGtinInvalid => 'GTIN неверный: 8, 12, 13 или 14 цифр с правильной контрольной цифрой.';

  @override
  String get errGtinSourceMissing => 'Укажите источник GTIN.';

  @override
  String get errVatStatus => 'Выберите статус НДС.';

  @override
  String get errStock => 'Остаток неверный: неотрицательное число, для штучного товара целое.';

  @override
  String get errOfferQuantity =>
      'РРЦ: минимум должен быть кратен шагу, а при продаже упаковками шаг — кратен упаковке. Поштучно шаг — 1.';

  @override
  String get pfSectionCategory => 'Категория и единица';

  @override
  String get pfSectionName => 'Название';

  @override
  String get pfSectionBrand => 'Бренд и производитель';

  @override
  String get pfSectionCharacteristics => 'Технические характеристики';

  @override
  String get pfSectionPhotos => 'Фотографии';

  @override
  String get pfSectionDescription => 'Описание';

  @override
  String get pfSectionSize => 'Вес и размеры упаковки';

  @override
  String get pfSectionOffer => 'Коммерческое предложение';

  @override
  String get packCoil => 'бухта';

  @override
  String get packReel => 'катушка';

  @override
  String get packBox => 'коробка';

  @override
  String get packBalloon => 'баллон';

  @override
  String get packBucket => 'ведро';

  @override
  String get packCanister => 'канистра';

  @override
  String get packPallet => 'паллета';

  @override
  String get packBag => 'мешок';

  @override
  String get packKind => 'Вид упаковки';

  @override
  String get packGtin => 'Штрихкод упаковки';

  @override
  String get packGtinHint => 'Код на коробке или паллете, если он есть. Это не штрихкод самого товара.';

  @override
  String get errPackageSide => 'Введите целое число миллиметров.';

  @override
  String get kindChange => 'Изменение';

  @override
  String changeTitle(String catalogNo) {
    return 'Изменение карточки $catalogNo';
  }

  @override
  String get changeIntro =>
      'Вы предлагаете изменить карточку общего каталога. После одобрения модератором изменения увидят все поставщики.';

  @override
  String get changeLinked =>
      'У карточки есть предложения поставщиков: категория, единица, бренд и заполненные значения не меняются, числа в названии тоже. Пустые поля можно заполнить.';

  @override
  String changeGtin(String gtin) {
    return 'GTIN карточки: $gtin. Его меняет только модератор.';
  }

  @override
  String get changeGtinNone => 'У карточки нет GTIN. Его подтверждает только модератор.';

  @override
  String get cardChangedSupplier =>
      'Карточка изменилась после создания заявки. Эту заявку уже нельзя применить: создайте новую заявку на изменение.';

  @override
  String gtinCardFound(String catalogNo, String name) {
    return 'Карточка с этим GTIN уже есть: $catalogNo · $name.';
  }

  @override
  String gtinCardHidden(String catalogNo) {
    return 'Карточка с этим GTIN уже есть ($catalogNo), но сейчас сделать к ней предложение нельзя.';
  }

  @override
  String gtinOwnRequest(int id, String status) {
    return 'У вас уже есть заявка №$id с этим GTIN ($status).';
  }

  @override
  String get gtinFree => 'Карточки с этим GTIN нет.';

  @override
  String get openRequest => 'Открыть заявку';

  @override
  String get proposeChange => 'Предложить изменение';

  @override
  String changeRequestN(int id) {
    return 'Заявка на изменение №$id';
  }

  @override
  String get createCard => 'Создать новый товар';

  @override
  String pfLeftOverNames(String names) {
    return 'В новой категории нет характеристик: $names. Их значения не сохранятся. Если вернуться к прежней категории до сохранения, они появятся снова.';
  }

  @override
  String get errGtinInOwnRequest => 'У вас уже есть незавершённая заявка с этим GTIN. Завершите её.';

  @override
  String get errChangeNotAllowed =>
      'Предложить изменение карточки может только поставщик, у которого есть предложение на неё или разрешён её бренд.';

  @override
  String get errChangeRequestOpen => 'У вас уже есть незавершённая заявка на изменение этой карточки.';

  @override
  String get errCardChanged => 'Карточка изменилась после создания заявки. Создайте новую заявку на изменение.';

  @override
  String get errCardLocked =>
      'У карточки есть предложения поставщиков: категория, единица, GTIN, бренд и заполненные характеристики не меняются.';

  @override
  String get errCardIdentity => 'У карточки с предложениями числа в названии не меняются.';

  @override
  String get errCardUnchanged => 'Ничего не изменилось.';

  @override
  String pfCounter(int total, int required, int filled) {
    return 'Характеристик: $total, обязательных: $required, заполнено обязательных: $filled из $required';
  }

  @override
  String pfCounterMissing(int count) {
    return 'Не заполнено обязательных: $count';
  }
}
