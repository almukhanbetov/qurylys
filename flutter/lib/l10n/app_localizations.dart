import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_kk.dart';
import 'app_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('kk'), Locale('ru')];

  /// No description provided for @appTitle.
  ///
  /// In kk, this message translates to:
  /// **'QURYLYS B2B'**
  String get appTitle;

  /// No description provided for @home.
  ///
  /// In kk, this message translates to:
  /// **'Басты бет'**
  String get home;

  /// No description provided for @catalog.
  ///
  /// In kk, this message translates to:
  /// **'Каталог'**
  String get catalog;

  /// No description provided for @cart.
  ///
  /// In kk, this message translates to:
  /// **'Себет'**
  String get cart;

  /// No description provided for @cabinet.
  ///
  /// In kk, this message translates to:
  /// **'Кабинет'**
  String get cabinet;

  /// No description provided for @loading.
  ///
  /// In kk, this message translates to:
  /// **'Жүктелуде'**
  String get loading;

  /// No description provided for @retry.
  ///
  /// In kk, this message translates to:
  /// **'Қайталау'**
  String get retry;

  /// No description provided for @clear.
  ///
  /// In kk, this message translates to:
  /// **'Тазалау'**
  String get clear;

  /// No description provided for @all.
  ///
  /// In kk, this message translates to:
  /// **'Барлығы'**
  String get all;

  /// No description provided for @save.
  ///
  /// In kk, this message translates to:
  /// **'Сақтау'**
  String get save;

  /// No description provided for @saved.
  ///
  /// In kk, this message translates to:
  /// **'Сақталды'**
  String get saved;

  /// No description provided for @edit.
  ///
  /// In kk, this message translates to:
  /// **'Өзгерту'**
  String get edit;

  /// No description provided for @confirm.
  ///
  /// In kk, this message translates to:
  /// **'Растау'**
  String get confirm;

  /// No description provided for @accept.
  ///
  /// In kk, this message translates to:
  /// **'Қабылдау'**
  String get accept;

  /// No description provided for @decline.
  ///
  /// In kk, this message translates to:
  /// **'Бас тарту'**
  String get decline;

  /// No description provided for @required.
  ///
  /// In kk, this message translates to:
  /// **'Толтырыңыз'**
  String get required;

  /// No description provided for @demo.
  ///
  /// In kk, this message translates to:
  /// **'Демо'**
  String get demo;

  /// No description provided for @verified.
  ///
  /// In kk, this message translates to:
  /// **'Тексерілген'**
  String get verified;

  /// No description provided for @status.
  ///
  /// In kk, this message translates to:
  /// **'Мәртебе'**
  String get status;

  /// No description provided for @history.
  ///
  /// In kk, this message translates to:
  /// **'Тарих'**
  String get history;

  /// No description provided for @you.
  ///
  /// In kk, this message translates to:
  /// **'сіз'**
  String get you;

  /// No description provided for @untitled.
  ///
  /// In kk, this message translates to:
  /// **'Атауы жоқ'**
  String get untitled;

  /// No description provided for @language.
  ///
  /// In kk, this message translates to:
  /// **'Тіл'**
  String get language;

  /// No description provided for @offlineTitle.
  ///
  /// In kk, this message translates to:
  /// **'Интернет жоқ'**
  String get offlineTitle;

  /// No description provided for @offlineBody.
  ///
  /// In kk, this message translates to:
  /// **'Желіге қосылуды тексеріп, қайталап көріңіз.'**
  String get offlineBody;

  /// No description provided for @sessionExpiredTitle.
  ///
  /// In kk, this message translates to:
  /// **'Сеанс аяқталды'**
  String get sessionExpiredTitle;

  /// No description provided for @sessionExpiredBody.
  ///
  /// In kk, this message translates to:
  /// **'Қауіпсіздік үшін сеанс аяқталды немесе басқа құрылғыда жабылды. Қайта кіріңіз.'**
  String get sessionExpiredBody;

  /// No description provided for @forbiddenTitle.
  ///
  /// In kk, this message translates to:
  /// **'Қолжетімсіз'**
  String get forbiddenTitle;

  /// No description provided for @forbiddenBody.
  ///
  /// In kk, this message translates to:
  /// **'Бұл бөлім сіздің рөліңізге немесе таңдалған компанияға қолжетімсіз.'**
  String get forbiddenBody;

  /// No description provided for @notFoundTitle.
  ///
  /// In kk, this message translates to:
  /// **'Табылмады'**
  String get notFoundTitle;

  /// No description provided for @notFoundBody.
  ///
  /// In kk, this message translates to:
  /// **'Бет жоқ немесе ол сізге қолжетімсіз.'**
  String get notFoundBody;

  /// No description provided for @errorTitle.
  ///
  /// In kk, this message translates to:
  /// **'Қате орын алды'**
  String get errorTitle;

  /// No description provided for @errorGeneric.
  ///
  /// In kk, this message translates to:
  /// **'Әрекет орындалмады. Кейінірек қайталап көріңіз.'**
  String get errorGeneric;

  /// No description provided for @errInvalidCredentials.
  ///
  /// In kk, this message translates to:
  /// **'Контакт немесе құпиясөз қате.'**
  String get errInvalidCredentials;

  /// No description provided for @errInvalidCode.
  ///
  /// In kk, this message translates to:
  /// **'Код қате немесе мерзімі өтті. Жаңа код сұраңыз.'**
  String get errInvalidCode;

  /// No description provided for @errWrongPassword.
  ///
  /// In kk, this message translates to:
  /// **'Ағымдағы құпиясөз қате.'**
  String get errWrongPassword;

  /// No description provided for @errInvalidPassword.
  ///
  /// In kk, this message translates to:
  /// **'Құпиясөз тым қарапайым немесе ұзындығы сәйкес емес.'**
  String get errInvalidPassword;

  /// No description provided for @errInvalidContact.
  ///
  /// In kk, this message translates to:
  /// **'Email немесе +7 форматындағы телефонды енгізіңіз.'**
  String get errInvalidContact;

  /// No description provided for @errChannelUnavailable.
  ///
  /// In kk, this message translates to:
  /// **'Бұл контактқа код жіберу әзірге мүмкін емес. Email қолданыңыз.'**
  String get errChannelUnavailable;

  /// No description provided for @errRateLimited.
  ///
  /// In kk, this message translates to:
  /// **'Әрекет тым жиі. Біраздан соң қайталаңыз.'**
  String get errRateLimited;

  /// No description provided for @errCompanyContext.
  ///
  /// In kk, this message translates to:
  /// **'Белсенді компания өзгерді. Деректер жаңартылды.'**
  String get errCompanyContext;

  /// No description provided for @errCompanySuspended.
  ///
  /// In kk, this message translates to:
  /// **'Компания тоқтатылған.'**
  String get errCompanySuspended;

  /// No description provided for @errBinTaken.
  ///
  /// In kk, this message translates to:
  /// **'Бұл БСН-мен компания тіркелген.'**
  String get errBinTaken;

  /// No description provided for @errInvalidBin.
  ///
  /// In kk, this message translates to:
  /// **'БСН/ЖСН — бақылау саны дұрыс 12 сан.'**
  String get errInvalidBin;

  /// No description provided for @errDocumentRequired.
  ///
  /// In kk, this message translates to:
  /// **'Өтінімге құжаттарды тіркеңіз (веб-нұсқада).'**
  String get errDocumentRequired;

  /// No description provided for @errCompanyIncomplete.
  ///
  /// In kk, this message translates to:
  /// **'Компания деректерін толық толтырыңыз.'**
  String get errCompanyIncomplete;

  /// No description provided for @errVerificationState.
  ///
  /// In kk, this message translates to:
  /// **'Тексеру өтінімінің күйі өзгерді. Бетті жаңартыңыз.'**
  String get errVerificationState;

  /// No description provided for @errVersionConflict.
  ///
  /// In kk, this message translates to:
  /// **'Деректерді басқа біреу өзгертті. Жаңа нұсқаны қараңыз.'**
  String get errVersionConflict;

  /// No description provided for @errOfferExists.
  ///
  /// In kk, this message translates to:
  /// **'Бұл тауарға ұсынысыңыз бар.'**
  String get errOfferExists;

  /// No description provided for @errSkuTaken.
  ///
  /// In kk, this message translates to:
  /// **'Бұл сатушы артикулы компанияда қолданылады.'**
  String get errSkuTaken;

  /// No description provided for @errNotPublishable.
  ///
  /// In kk, this message translates to:
  /// **'Ұсынысты әзірге жариялау мүмкін емес: себептерін қараңыз.'**
  String get errNotPublishable;

  /// No description provided for @errCardUnavailable.
  ///
  /// In kk, this message translates to:
  /// **'Бұл тауар картасы қолжетімсіз.'**
  String get errCardUnavailable;

  /// No description provided for @errRequestNotEditable.
  ///
  /// In kk, this message translates to:
  /// **'Өтінімді қазір өзгерту мүмкін емес.'**
  String get errRequestNotEditable;

  /// No description provided for @errGtinExists.
  ///
  /// In kk, this message translates to:
  /// **'Мұндай GTIN-мен тауар бар.'**
  String get errGtinExists;

  /// No description provided for @errNotSupplier.
  ///
  /// In kk, this message translates to:
  /// **'Компанияда «Жеткізуші» бағыты жоқ.'**
  String get errNotSupplier;

  /// No description provided for @errAlreadyMember.
  ///
  /// In kk, this message translates to:
  /// **'Сіз бұл компанияның мүшесісіз.'**
  String get errAlreadyMember;

  /// No description provided for @errLastOwner.
  ///
  /// In kk, this message translates to:
  /// **'Соңғы иені алып тастауға болмайды.'**
  String get errLastOwner;

  /// No description provided for @errInvalidInput.
  ///
  /// In kk, this message translates to:
  /// **'Енгізілген деректерді тексеріңіз.'**
  String get errInvalidInput;

  /// No description provided for @heroTitle.
  ///
  /// In kk, this message translates to:
  /// **'Құрылыс материалдары бір жерде'**
  String get heroTitle;

  /// No description provided for @heroSubtitle.
  ///
  /// In kk, this message translates to:
  /// **'Қазақстандағы компанияларға арналған B2B маркетплейс'**
  String get heroSubtitle;

  /// No description provided for @searchHint.
  ///
  /// In kk, this message translates to:
  /// **'Тауарды, брендті іздеу'**
  String get searchHint;

  /// No description provided for @categories.
  ///
  /// In kk, this message translates to:
  /// **'Санаттар'**
  String get categories;

  /// No description provided for @newProducts.
  ///
  /// In kk, this message translates to:
  /// **'Жаңа тауарлар'**
  String get newProducts;

  /// No description provided for @brands.
  ///
  /// In kk, this message translates to:
  /// **'Брендтер'**
  String get brands;

  /// No description provided for @brand.
  ///
  /// In kk, this message translates to:
  /// **'Бренд'**
  String get brand;

  /// No description provided for @suppliers.
  ///
  /// In kk, this message translates to:
  /// **'Жеткізушілер'**
  String get suppliers;

  /// No description provided for @supplier.
  ///
  /// In kk, this message translates to:
  /// **'Жеткізуші'**
  String get supplier;

  /// No description provided for @allProducts.
  ///
  /// In kk, this message translates to:
  /// **'Барлық тауарлар'**
  String get allProducts;

  /// No description provided for @allInCategory.
  ///
  /// In kk, this message translates to:
  /// **'Осы санаттың барлық тауарлары'**
  String get allInCategory;

  /// No description provided for @allCategories.
  ///
  /// In kk, this message translates to:
  /// **'Барлық санаттар'**
  String get allCategories;

  /// No description provided for @noCategories.
  ///
  /// In kk, this message translates to:
  /// **'Санаттар әзірге жоқ'**
  String get noCategories;

  /// No description provided for @category.
  ///
  /// In kk, this message translates to:
  /// **'Санат'**
  String get category;

  /// No description provided for @filters.
  ///
  /// In kk, this message translates to:
  /// **'Сүзгілер'**
  String get filters;

  /// No description provided for @sort.
  ///
  /// In kk, this message translates to:
  /// **'Сұрыптау'**
  String get sort;

  /// No description provided for @sortNewest.
  ///
  /// In kk, this message translates to:
  /// **'Алдымен жаңалары'**
  String get sortNewest;

  /// No description provided for @sortPriceAsc.
  ///
  /// In kk, this message translates to:
  /// **'Арзанынан'**
  String get sortPriceAsc;

  /// No description provided for @sortPriceDesc.
  ///
  /// In kk, this message translates to:
  /// **'Қымбатынан'**
  String get sortPriceDesc;

  /// No description provided for @sortOffers.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныс саны бойынша'**
  String get sortOffers;

  /// No description provided for @sortShortNewest.
  ///
  /// In kk, this message translates to:
  /// **'Жаңалары'**
  String get sortShortNewest;

  /// No description provided for @sortShortPriceAsc.
  ///
  /// In kk, this message translates to:
  /// **'Арзанынан'**
  String get sortShortPriceAsc;

  /// No description provided for @sortShortPriceDesc.
  ///
  /// In kk, this message translates to:
  /// **'Қымбатынан'**
  String get sortShortPriceDesc;

  /// No description provided for @sortShortOffers.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныс саны'**
  String get sortShortOffers;

  /// No description provided for @resetFilters.
  ///
  /// In kk, this message translates to:
  /// **'Тазалау'**
  String get resetFilters;

  /// No description provided for @showResults.
  ///
  /// In kk, this message translates to:
  /// **'Көрсету'**
  String get showResults;

  /// No description provided for @nothingFound.
  ///
  /// In kk, this message translates to:
  /// **'Ештеңе табылмады'**
  String get nothingFound;

  /// No description provided for @nothingFoundBody.
  ///
  /// In kk, this message translates to:
  /// **'Сұрауды өзгертіп немесе сүзгілерді тазалап көріңіз.'**
  String get nothingFoundBody;

  /// No description provided for @fromPrice.
  ///
  /// In kk, this message translates to:
  /// **'Ең төмен баға'**
  String get fromPrice;

  /// No description provided for @noPublicPrice.
  ///
  /// In kk, this message translates to:
  /// **'Нақты ұсыныстар әзірге жоқ'**
  String get noPublicPrice;

  /// No description provided for @product.
  ///
  /// In kk, this message translates to:
  /// **'Тауар'**
  String get product;

  /// No description provided for @catalogNo.
  ///
  /// In kk, this message translates to:
  /// **'Каталог артикулы'**
  String get catalogNo;

  /// No description provided for @unit.
  ///
  /// In kk, this message translates to:
  /// **'Өлшем бірлігі'**
  String get unit;

  /// No description provided for @gtin.
  ///
  /// In kk, this message translates to:
  /// **'GTIN'**
  String get gtin;

  /// No description provided for @gtinNotConfirmed.
  ///
  /// In kk, this message translates to:
  /// **'Расталмаған'**
  String get gtinNotConfirmed;

  /// No description provided for @characteristics.
  ///
  /// In kk, this message translates to:
  /// **'Сипаттамалар'**
  String get characteristics;

  /// No description provided for @description.
  ///
  /// In kk, this message translates to:
  /// **'Сипаттамасы'**
  String get description;

  /// No description provided for @offers.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныстар'**
  String get offers;

  /// No description provided for @noOffers.
  ///
  /// In kk, this message translates to:
  /// **'Бұл тауарға нақты ұсыныстар әзірге жоқ.'**
  String get noOffers;

  /// No description provided for @retailPriceNote.
  ///
  /// In kk, this message translates to:
  /// **'Тексерілген жеткізушілердің бөлшек бағасы (РРЦ), базалық бірлік үшін. Жеткізу бағаға кірмейді.'**
  String get retailPriceNote;

  /// No description provided for @demoOffersNote.
  ///
  /// In kk, this message translates to:
  /// **'Бұл нақты ұсыныстар емес: олар салыстыруға, ең төмен бағаға және сұрыптауға қатыспайды, сатып алуға болмайды.'**
  String get demoOffersNote;

  /// No description provided for @notEnoughStock.
  ///
  /// In kk, this message translates to:
  /// **'Қалдық жеткіліксіз'**
  String get notEnoughStock;

  /// No description provided for @deliveryAvailable.
  ///
  /// In kk, this message translates to:
  /// **'Жеткізу бар'**
  String get deliveryAvailable;

  /// No description provided for @searchBrands.
  ///
  /// In kk, this message translates to:
  /// **'Брендті іздеу'**
  String get searchBrands;

  /// No description provided for @noBrands.
  ///
  /// In kk, this message translates to:
  /// **'Брендтер әзірге жоқ'**
  String get noBrands;

  /// No description provided for @noBrandsBody.
  ///
  /// In kk, this message translates to:
  /// **'Мұнда анықтамалыққа байланған жарияланған тауарлары бар брендтер көрсетіледі.'**
  String get noBrandsBody;

  /// No description provided for @searchSuppliers.
  ///
  /// In kk, this message translates to:
  /// **'Жеткізушіні іздеу'**
  String get searchSuppliers;

  /// No description provided for @allCities.
  ///
  /// In kk, this message translates to:
  /// **'Барлық қалалар'**
  String get allCities;

  /// No description provided for @noSuppliers.
  ///
  /// In kk, this message translates to:
  /// **'Тексерілген жеткізушілер әзірге жоқ'**
  String get noSuppliers;

  /// No description provided for @noSuppliersBody.
  ///
  /// In kk, this message translates to:
  /// **'Мұнда тексеруден өткен жеткізуші компаниялар көрсетіледі.'**
  String get noSuppliersBody;

  /// No description provided for @verifiedMeaning.
  ///
  /// In kk, this message translates to:
  /// **'Белгі компания тексеруден өткенін білдіреді, бірақ мәмілеге кепілдік емес.'**
  String get verifiedMeaning;

  /// No description provided for @assortment.
  ///
  /// In kk, this message translates to:
  /// **'Ассортимент'**
  String get assortment;

  /// No description provided for @assortmentSoon.
  ///
  /// In kk, this message translates to:
  /// **'Жеткізуші жариялаған ұсыныстар осында пайда болады.'**
  String get assortmentSoon;

  /// No description provided for @cartSoonTitle.
  ///
  /// In kk, this message translates to:
  /// **'Себет жақында'**
  String get cartSoonTitle;

  /// No description provided for @cartSoonBody.
  ///
  /// In kk, this message translates to:
  /// **'Тапсырыс беру әзірге қолжетімсіз: платформада себет пен тапсырыстар әлі іске қосылмаған.'**
  String get cartSoonBody;

  /// No description provided for @cartSoonRules.
  ///
  /// In kk, this message translates to:
  /// **'Іске қосылғанда: әр сатушыға жеке себет, бір тапсырыс — бір сатушы, бөлшек сауда 50 000 ₸-ден жоғары. Платформа төлем қабылдамайды және жеткізуді ұйымдастырмайды.'**
  String get cartSoonRules;

  /// No description provided for @toCatalog.
  ///
  /// In kk, this message translates to:
  /// **'Каталогқа өту'**
  String get toCatalog;

  /// No description provided for @ordersSoon.
  ///
  /// In kk, this message translates to:
  /// **'Көтерме бағаларды «Сатып алушы» бағыты бар тексерілген компания тауар бетінде көреді. Тапсырыстар келесі кезеңде іске қосылады.'**
  String get ordersSoon;

  /// No description provided for @signIn.
  ///
  /// In kk, this message translates to:
  /// **'Кіру'**
  String get signIn;

  /// No description provided for @signInTitle.
  ///
  /// In kk, this message translates to:
  /// **'Кіру'**
  String get signInTitle;

  /// No description provided for @signInSubtitle.
  ///
  /// In kk, this message translates to:
  /// **'Компания кабинетіне email немесе телефон арқылы кіріңіз.'**
  String get signInSubtitle;

  /// No description provided for @signOut.
  ///
  /// In kk, this message translates to:
  /// **'Шығу'**
  String get signOut;

  /// No description provided for @signedOut.
  ///
  /// In kk, this message translates to:
  /// **'Сіз шықтыңыз'**
  String get signedOut;

  /// No description provided for @register.
  ///
  /// In kk, this message translates to:
  /// **'Тіркелу'**
  String get register;

  /// No description provided for @registerTitle.
  ///
  /// In kk, this message translates to:
  /// **'Тіркелу'**
  String get registerTitle;

  /// No description provided for @registerSubtitle.
  ///
  /// In kk, this message translates to:
  /// **'Аккаунт жасаңыз. Растау коды контактіге жіберіледі.'**
  String get registerSubtitle;

  /// No description provided for @noAccount.
  ///
  /// In kk, this message translates to:
  /// **'Аккаунтыңыз жоқ па?'**
  String get noAccount;

  /// No description provided for @forgotPassword.
  ///
  /// In kk, this message translates to:
  /// **'Құпиясөзді ұмыттыңыз ба?'**
  String get forgotPassword;

  /// No description provided for @contact.
  ///
  /// In kk, this message translates to:
  /// **'Email немесе телефон'**
  String get contact;

  /// No description provided for @contactHelp.
  ///
  /// In kk, this message translates to:
  /// **'Мысалы: name@company.kz немесе +7 701 000 00 00'**
  String get contactHelp;

  /// No description provided for @contactRegisterHelp.
  ///
  /// In kk, this message translates to:
  /// **'Код осы контактқа жіберіледі. Әзірге тек email арқылы.'**
  String get contactRegisterHelp;

  /// No description provided for @password.
  ///
  /// In kk, this message translates to:
  /// **'Құпиясөз'**
  String get password;

  /// No description provided for @showPassword.
  ///
  /// In kk, this message translates to:
  /// **'Құпиясөзді көрсету'**
  String get showPassword;

  /// No description provided for @hidePassword.
  ///
  /// In kk, this message translates to:
  /// **'Құпиясөзді жасыру'**
  String get hidePassword;

  /// No description provided for @passwordRule.
  ///
  /// In kk, this message translates to:
  /// **'10-нан 128 таңбаға дейін, қарапайым құпиясөздер қабылданбайды.'**
  String get passwordRule;

  /// No description provided for @fullName.
  ///
  /// In kk, this message translates to:
  /// **'Аты-жөні'**
  String get fullName;

  /// No description provided for @getCode.
  ///
  /// In kk, this message translates to:
  /// **'Код алу'**
  String get getCode;

  /// No description provided for @confirmTitle.
  ///
  /// In kk, this message translates to:
  /// **'Контактіні растаңыз'**
  String get confirmTitle;

  /// No description provided for @code.
  ///
  /// In kk, this message translates to:
  /// **'Код'**
  String get code;

  /// No description provided for @codeHelp.
  ///
  /// In kk, this message translates to:
  /// **'Хаттағы 6 сан'**
  String get codeHelp;

  /// No description provided for @codeRule.
  ///
  /// In kk, this message translates to:
  /// **'6 сан енгізіңіз'**
  String get codeRule;

  /// No description provided for @changeContact.
  ///
  /// In kk, this message translates to:
  /// **'Контактіні өзгерту'**
  String get changeContact;

  /// No description provided for @recoveryTitle.
  ///
  /// In kk, this message translates to:
  /// **'Қолжетімділікті қалпына келтіру'**
  String get recoveryTitle;

  /// No description provided for @recoverySubtitle.
  ///
  /// In kk, this message translates to:
  /// **'Аккаунттың контактісін енгізіңіз. Аккаунт бар болса, код жіберіледі.'**
  String get recoverySubtitle;

  /// No description provided for @recoveryCodeSent.
  ///
  /// In kk, this message translates to:
  /// **'Аккаунт бар болса, контактіге код жіберілді. Кодты және жаңа құпиясөзді енгізіңіз. Барлық сеанстар аяқталады.'**
  String get recoveryCodeSent;

  /// No description provided for @newPassword.
  ///
  /// In kk, this message translates to:
  /// **'Жаңа құпиясөз'**
  String get newPassword;

  /// No description provided for @savePassword.
  ///
  /// In kk, this message translates to:
  /// **'Құпиясөзді сақтау'**
  String get savePassword;

  /// No description provided for @passwordResetDone.
  ///
  /// In kk, this message translates to:
  /// **'Құпиясөз өзгертілді. Жаңа құпиясөзбен кіріңіз.'**
  String get passwordResetDone;

  /// No description provided for @guestTitle.
  ///
  /// In kk, this message translates to:
  /// **'Компания кабинеті'**
  String get guestTitle;

  /// No description provided for @guestBody.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныстарды, өтінімдерді және компания деректерін басқару үшін кіріңіз.'**
  String get guestBody;

  /// No description provided for @profile.
  ///
  /// In kk, this message translates to:
  /// **'Профиль'**
  String get profile;

  /// No description provided for @company.
  ///
  /// In kk, this message translates to:
  /// **'Компания'**
  String get company;

  /// No description provided for @activeCompany.
  ///
  /// In kk, this message translates to:
  /// **'Белсенді компания'**
  String get activeCompany;

  /// No description provided for @switchCompanyHint.
  ///
  /// In kk, this message translates to:
  /// **'Басқа компанияны таңдау үшін басыңыз'**
  String get switchCompanyHint;

  /// No description provided for @chooseCompany.
  ///
  /// In kk, this message translates to:
  /// **'Компанияны таңдау'**
  String get chooseCompany;

  /// No description provided for @chooseCompanyBody.
  ///
  /// In kk, this message translates to:
  /// **'Компания бөлімдерімен жұмыс істеу үшін белсенді компанияны таңдаңыз.'**
  String get chooseCompanyBody;

  /// No description provided for @noCompanyBody.
  ///
  /// In kk, this message translates to:
  /// **'Сіз әлі ешбір компанияда емессіз. Компания құрыңыз немесе шақыруды қабылдаңыз.'**
  String get noCompanyBody;

  /// No description provided for @createCompany.
  ///
  /// In kk, this message translates to:
  /// **'Компания құру'**
  String get createCompany;

  /// No description provided for @toCabinet.
  ///
  /// In kk, this message translates to:
  /// **'Кабинетке'**
  String get toCabinet;

  /// No description provided for @roleOwner.
  ///
  /// In kk, this message translates to:
  /// **'Иесі'**
  String get roleOwner;

  /// No description provided for @roleEmployee.
  ///
  /// In kk, this message translates to:
  /// **'Қызметкер'**
  String get roleEmployee;

  /// No description provided for @directionSupplier.
  ///
  /// In kk, this message translates to:
  /// **'Жеткізуші'**
  String get directionSupplier;

  /// No description provided for @directionBuyer.
  ///
  /// In kk, this message translates to:
  /// **'Сатып алушы'**
  String get directionBuyer;

  /// No description provided for @suspended.
  ///
  /// In kk, this message translates to:
  /// **'Тоқтатылған'**
  String get suspended;

  /// No description provided for @companySections.
  ///
  /// In kk, this message translates to:
  /// **'Компания бөлімдері'**
  String get companySections;

  /// No description provided for @supplierSections.
  ///
  /// In kk, this message translates to:
  /// **'Жеткізуші'**
  String get supplierSections;

  /// No description provided for @buyerSections.
  ///
  /// In kk, this message translates to:
  /// **'Сатып алушы'**
  String get buyerSections;

  /// No description provided for @companyData.
  ///
  /// In kk, this message translates to:
  /// **'Компания деректері'**
  String get companyData;

  /// No description provided for @members.
  ///
  /// In kk, this message translates to:
  /// **'Құрамы'**
  String get members;

  /// No description provided for @verification.
  ///
  /// In kk, this message translates to:
  /// **'Компанияны тексеру'**
  String get verification;

  /// No description provided for @myOffers.
  ///
  /// In kk, this message translates to:
  /// **'Менің ұсыныстарым'**
  String get myOffers;

  /// No description provided for @catalogRequests.
  ///
  /// In kk, this message translates to:
  /// **'Жаңа тауарға өтінімдер'**
  String get catalogRequests;

  /// No description provided for @platformStaff.
  ///
  /// In kk, this message translates to:
  /// **'Платформа қызметкері'**
  String get platformStaff;

  /// No description provided for @staffWebOnly.
  ///
  /// In kk, this message translates to:
  /// **'Тексеру, каталог модерациясы және әкімшілік веб-нұсқада қолжетімді.'**
  String get staffWebOnly;

  /// No description provided for @roleMrx.
  ///
  /// In kk, this message translates to:
  /// **'MRX тексерушісі'**
  String get roleMrx;

  /// No description provided for @roleAdmin.
  ///
  /// In kk, this message translates to:
  /// **'Әкімші'**
  String get roleAdmin;

  /// No description provided for @permModerate.
  ///
  /// In kk, this message translates to:
  /// **'Каталог модерациясы'**
  String get permModerate;

  /// No description provided for @permCategories.
  ///
  /// In kk, this message translates to:
  /// **'Санаттар'**
  String get permCategories;

  /// No description provided for @permBrands.
  ///
  /// In kk, this message translates to:
  /// **'Брендтер'**
  String get permBrands;

  /// No description provided for @account.
  ///
  /// In kk, this message translates to:
  /// **'Аккаунт'**
  String get account;

  /// No description provided for @sessions.
  ///
  /// In kk, this message translates to:
  /// **'Сеанстар'**
  String get sessions;

  /// No description provided for @myInvitations.
  ///
  /// In kk, this message translates to:
  /// **'Шақырулар'**
  String get myInvitations;

  /// No description provided for @email.
  ///
  /// In kk, this message translates to:
  /// **'Email'**
  String get email;

  /// No description provided for @phone.
  ///
  /// In kk, this message translates to:
  /// **'Телефон'**
  String get phone;

  /// No description provided for @contactsWebOnly.
  ///
  /// In kk, this message translates to:
  /// **'Контактіні өзгерту веб-нұсқада қолжетімді.'**
  String get contactsWebOnly;

  /// No description provided for @changePassword.
  ///
  /// In kk, this message translates to:
  /// **'Құпиясөзді өзгерту'**
  String get changePassword;

  /// No description provided for @changePasswordNote.
  ///
  /// In kk, this message translates to:
  /// **'Басқа құрылғылардағы сеанстар аяқталады.'**
  String get changePasswordNote;

  /// No description provided for @currentPassword.
  ///
  /// In kk, this message translates to:
  /// **'Ағымдағы құпиясөз'**
  String get currentPassword;

  /// No description provided for @passwordChanged.
  ///
  /// In kk, this message translates to:
  /// **'Құпиясөз өзгертілді'**
  String get passwordChanged;

  /// No description provided for @sessionsNote.
  ///
  /// In kk, this message translates to:
  /// **'Аккаунтқа кірген құрылғылар. Таныс емес сеансты аяқтаңыз.'**
  String get sessionsNote;

  /// No description provided for @unknownDevice.
  ///
  /// In kk, this message translates to:
  /// **'Белгісіз құрылғы'**
  String get unknownDevice;

  /// No description provided for @thisDevice.
  ///
  /// In kk, this message translates to:
  /// **'Осы құрылғы'**
  String get thisDevice;

  /// No description provided for @endSession.
  ///
  /// In kk, this message translates to:
  /// **'Сеансты аяқтау'**
  String get endSession;

  /// No description provided for @endOtherSessions.
  ///
  /// In kk, this message translates to:
  /// **'Басқа сеанстарды аяқтау'**
  String get endOtherSessions;

  /// No description provided for @otherSessionsEnded.
  ///
  /// In kk, this message translates to:
  /// **'Басқа сеанстар аяқталды'**
  String get otherSessionsEnded;

  /// No description provided for @noInvitations.
  ///
  /// In kk, this message translates to:
  /// **'Шақырулар жоқ'**
  String get noInvitations;

  /// No description provided for @noInvitationsBody.
  ///
  /// In kk, this message translates to:
  /// **'Компания сізді шақырса, ол осында көрсетіледі.'**
  String get noInvitationsBody;

  /// No description provided for @companyName.
  ///
  /// In kk, this message translates to:
  /// **'Компания атауы'**
  String get companyName;

  /// No description provided for @editCompany.
  ///
  /// In kk, this message translates to:
  /// **'Компанияны өзгерту'**
  String get editCompany;

  /// No description provided for @bin.
  ///
  /// In kk, this message translates to:
  /// **'БСН'**
  String get bin;

  /// No description provided for @city.
  ///
  /// In kk, this message translates to:
  /// **'Қала'**
  String get city;

  /// No description provided for @legalAddress.
  ///
  /// In kk, this message translates to:
  /// **'Заңды мекенжайы'**
  String get legalAddress;

  /// No description provided for @actualAddress.
  ///
  /// In kk, this message translates to:
  /// **'Нақты мекенжайы'**
  String get actualAddress;

  /// No description provided for @workPhone.
  ///
  /// In kk, this message translates to:
  /// **'Жұмыс телефоны'**
  String get workPhone;

  /// No description provided for @representative.
  ///
  /// In kk, this message translates to:
  /// **'Өкіл'**
  String get representative;

  /// No description provided for @directions.
  ///
  /// In kk, this message translates to:
  /// **'Бағыттар'**
  String get directions;

  /// No description provided for @directionRequired.
  ///
  /// In kk, this message translates to:
  /// **'Кемінде бір бағытты таңдаңыз.'**
  String get directionRequired;

  /// No description provided for @keyFieldsNote.
  ///
  /// In kk, this message translates to:
  /// **'Атауды, БСН-ді немесе мекенжайды өзгерту компанияны қайта тексеруге жібереді.'**
  String get keyFieldsNote;

  /// No description provided for @membersWebOnly.
  ///
  /// In kk, this message translates to:
  /// **'Рөлдерді өзгерту және шақыру веб-нұсқада қолжетімді.'**
  String get membersWebOnly;

  /// No description provided for @reviewerComment.
  ///
  /// In kk, this message translates to:
  /// **'Тексерушінің пікірі'**
  String get reviewerComment;

  /// No description provided for @verificationMeaning.
  ///
  /// In kk, this message translates to:
  /// **'Тексеру тек мәртебені тіркейді және мәмілеге кепілдік емес.'**
  String get verificationMeaning;

  /// No description provided for @startVerification.
  ///
  /// In kk, this message translates to:
  /// **'Тексеру өтінімін құру'**
  String get startVerification;

  /// No description provided for @submitVerification.
  ///
  /// In kk, this message translates to:
  /// **'Тексеруге жіберу'**
  String get submitVerification;

  /// No description provided for @documentsWebOnly.
  ///
  /// In kk, this message translates to:
  /// **'Құжаттарды жүктеу веб-нұсқада қолжетімді. Жүктегеннен кейін өтінімді осы жерден жіберуге болады.'**
  String get documentsWebOnly;

  /// No description provided for @ownerOnlyActions.
  ///
  /// In kk, this message translates to:
  /// **'Әрекеттерді тек компания иесі орындайды.'**
  String get ownerOnlyActions;

  /// No description provided for @documents.
  ///
  /// In kk, this message translates to:
  /// **'Құжаттар'**
  String get documents;

  /// No description provided for @noDocuments.
  ///
  /// In kk, this message translates to:
  /// **'Құжаттар жүктелмеген'**
  String get noDocuments;

  /// No description provided for @docRegistration.
  ///
  /// In kk, this message translates to:
  /// **'Тіркеу туралы куәлік'**
  String get docRegistration;

  /// No description provided for @docAuthority.
  ///
  /// In kk, this message translates to:
  /// **'Өкілеттік'**
  String get docAuthority;

  /// No description provided for @docOther.
  ///
  /// In kk, this message translates to:
  /// **'Басқа'**
  String get docOther;

  /// No description provided for @verifNone.
  ///
  /// In kk, this message translates to:
  /// **'Тексерілмеген'**
  String get verifNone;

  /// No description provided for @verifDraft.
  ///
  /// In kk, this message translates to:
  /// **'Өтінім жобасы'**
  String get verifDraft;

  /// No description provided for @verifInReview.
  ///
  /// In kk, this message translates to:
  /// **'Тексерілуде'**
  String get verifInReview;

  /// No description provided for @verifNeedsChanges.
  ///
  /// In kk, this message translates to:
  /// **'Түзету қажет'**
  String get verifNeedsChanges;

  /// No description provided for @verifApproved.
  ///
  /// In kk, this message translates to:
  /// **'Тексерілген'**
  String get verifApproved;

  /// No description provided for @verifRejected.
  ///
  /// In kk, this message translates to:
  /// **'Қабылданбады'**
  String get verifRejected;

  /// No description provided for @verifReverification.
  ///
  /// In kk, this message translates to:
  /// **'Қайта тексеру'**
  String get verifReverification;

  /// No description provided for @evCreated.
  ///
  /// In kk, this message translates to:
  /// **'Құрылды'**
  String get evCreated;

  /// No description provided for @evSubmitted.
  ///
  /// In kk, this message translates to:
  /// **'Жіберілді'**
  String get evSubmitted;

  /// No description provided for @evApproved.
  ///
  /// In kk, this message translates to:
  /// **'Мақұлданды'**
  String get evApproved;

  /// No description provided for @evChangesRequested.
  ///
  /// In kk, this message translates to:
  /// **'Түзетуге қайтарылды'**
  String get evChangesRequested;

  /// No description provided for @evRejected.
  ///
  /// In kk, this message translates to:
  /// **'Қабылданбады'**
  String get evRejected;

  /// No description provided for @evVerificationLost.
  ///
  /// In kk, this message translates to:
  /// **'Тексеру белгісі алынды'**
  String get evVerificationLost;

  /// No description provided for @evGtinConfirmed.
  ///
  /// In kk, this message translates to:
  /// **'GTIN расталды'**
  String get evGtinConfirmed;

  /// No description provided for @offer.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныс'**
  String get offer;

  /// No description provided for @newOffer.
  ///
  /// In kk, this message translates to:
  /// **'Тауар қосу'**
  String get newOffer;

  /// No description provided for @editOffer.
  ///
  /// In kk, this message translates to:
  /// **'Ұсынысты өзгерту'**
  String get editOffer;

  /// No description provided for @noOffersYet.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныстар әзірге жоқ'**
  String get noOffersYet;

  /// No description provided for @noOffersYetBody.
  ///
  /// In kk, this message translates to:
  /// **'Ортақ каталогтан тауарды таңдап, баға мен қалдықты көрсетіңіз.'**
  String get noOffersYetBody;

  /// No description provided for @noOffersEmployee.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныстарды компания иесі қосады.'**
  String get noOffersEmployee;

  /// No description provided for @offerDraft.
  ///
  /// In kk, this message translates to:
  /// **'Жоба'**
  String get offerDraft;

  /// No description provided for @offerPublished.
  ///
  /// In kk, this message translates to:
  /// **'Жарияланған'**
  String get offerPublished;

  /// No description provided for @offerHidden.
  ///
  /// In kk, this message translates to:
  /// **'Жасырылған'**
  String get offerHidden;

  /// No description provided for @sellerSku.
  ///
  /// In kk, this message translates to:
  /// **'Сатушы артикулы'**
  String get sellerSku;

  /// No description provided for @sellerSkuHelp.
  ///
  /// In kk, this message translates to:
  /// **'Компаниядағы өз артикулыңыз, каталог артикулынан бөлек.'**
  String get sellerSkuHelp;

  /// No description provided for @priceNotSet.
  ///
  /// In kk, this message translates to:
  /// **'Баға көрсетілмеген'**
  String get priceNotSet;

  /// No description provided for @cannotPublish.
  ///
  /// In kk, this message translates to:
  /// **'Жариялау үшін'**
  String get cannotPublish;

  /// No description provided for @publishOffer.
  ///
  /// In kk, this message translates to:
  /// **'Жариялау'**
  String get publishOffer;

  /// No description provided for @hideOffer.
  ///
  /// In kk, this message translates to:
  /// **'Жасыру'**
  String get hideOffer;

  /// No description provided for @vat.
  ///
  /// In kk, this message translates to:
  /// **'ҚҚС'**
  String get vat;

  /// No description provided for @withVat.
  ///
  /// In kk, this message translates to:
  /// **'ҚҚС-пен'**
  String get withVat;

  /// No description provided for @withoutVat.
  ///
  /// In kk, this message translates to:
  /// **'ҚҚС-сыз'**
  String get withoutVat;

  /// No description provided for @packSize.
  ///
  /// In kk, this message translates to:
  /// **'Қаптамадағы мөлшер'**
  String get packSize;

  /// No description provided for @packSizeHelp.
  ///
  /// In kk, this message translates to:
  /// **'Қаптамамен сатылса толтырыңыз'**
  String get packSizeHelp;

  /// No description provided for @stockLabel.
  ///
  /// In kk, this message translates to:
  /// **'Қалдық'**
  String get stockLabel;

  /// No description provided for @levelRetail.
  ///
  /// In kk, this message translates to:
  /// **'РРЦ (бөлшек)'**
  String get levelRetail;

  /// No description provided for @levelWholesale.
  ///
  /// In kk, this message translates to:
  /// **'Көтерме'**
  String get levelWholesale;

  /// No description provided for @levelLargeWholesale.
  ///
  /// In kk, this message translates to:
  /// **'Ірі көтерме'**
  String get levelLargeWholesale;

  /// No description provided for @wholesalePrivate.
  ///
  /// In kk, this message translates to:
  /// **'Тек тексерілген сатып алушыларға көрсетіледі'**
  String get wholesalePrivate;

  /// No description provided for @saleMode.
  ///
  /// In kk, this message translates to:
  /// **'Сату тәсілі'**
  String get saleMode;

  /// No description provided for @byPiece.
  ///
  /// In kk, this message translates to:
  /// **'Даналап'**
  String get byPiece;

  /// No description provided for @byPack.
  ///
  /// In kk, this message translates to:
  /// **'Қаптамамен'**
  String get byPack;

  /// No description provided for @minQuantityLabel.
  ///
  /// In kk, this message translates to:
  /// **'Ең аз тапсырыс'**
  String get minQuantityLabel;

  /// No description provided for @stepQuantityLabel.
  ///
  /// In kk, this message translates to:
  /// **'Қадам (еселік)'**
  String get stepQuantityLabel;

  /// No description provided for @quantityRule.
  ///
  /// In kk, this message translates to:
  /// **'Сан, үтірден кейін 3 таңбаға дейін'**
  String get quantityRule;

  /// No description provided for @priceRule.
  ///
  /// In kk, this message translates to:
  /// **'Теңгедегі баға, тиынмен 2 таңбаға дейін'**
  String get priceRule;

  /// No description provided for @catalogCard.
  ///
  /// In kk, this message translates to:
  /// **'Каталог картасы'**
  String get catalogCard;

  /// No description provided for @pickCard.
  ///
  /// In kk, this message translates to:
  /// **'Тауарды таңдаңыз'**
  String get pickCard;

  /// No description provided for @pickCardHelp.
  ///
  /// In kk, this message translates to:
  /// **'Ортақ каталогтағы карта'**
  String get pickCardHelp;

  /// No description provided for @pickCardFirst.
  ///
  /// In kk, this message translates to:
  /// **'Алдымен каталогтан тауарды таңдаңыз'**
  String get pickCardFirst;

  /// No description provided for @searchCards.
  ///
  /// In kk, this message translates to:
  /// **'Атауы, артикулы немесе GTIN'**
  String get searchCards;

  /// No description provided for @cardMissingHint.
  ///
  /// In kk, this message translates to:
  /// **'Тауар каталогта жоқ па? Жаңа тауарға өтінім жіберіңіз.'**
  String get cardMissingHint;

  /// No description provided for @alreadyHasOffer.
  ///
  /// In kk, this message translates to:
  /// **'ұсыныс бар'**
  String get alreadyHasOffer;

  /// No description provided for @offerSaveNote.
  ///
  /// In kk, this message translates to:
  /// **'Сақтау ұсынысты жарияламайды. Ережелерді (еселік, бірлік) сервер тексереді.'**
  String get offerSaveNote;

  /// No description provided for @reasonCompanySuspended.
  ///
  /// In kk, this message translates to:
  /// **'Компания тоқтатылған'**
  String get reasonCompanySuspended;

  /// No description provided for @reasonCompanyNotSupplier.
  ///
  /// In kk, this message translates to:
  /// **'Компанияда «Жеткізуші» бағыты жоқ'**
  String get reasonCompanyNotSupplier;

  /// No description provided for @reasonCompanyNotVerified.
  ///
  /// In kk, this message translates to:
  /// **'Компания тексеруден өтуі керек'**
  String get reasonCompanyNotVerified;

  /// No description provided for @reasonCardInactive.
  ///
  /// In kk, this message translates to:
  /// **'Тауар картасы қолжетімсіз'**
  String get reasonCardInactive;

  /// No description provided for @reasonCardDemo.
  ///
  /// In kk, this message translates to:
  /// **'Демо-картаға ұсыныс жариялауға болмайды'**
  String get reasonCardDemo;

  /// No description provided for @reasonCardNeedsReview.
  ///
  /// In kk, this message translates to:
  /// **'Картаны модератор тексеруі керек'**
  String get reasonCardNeedsReview;

  /// No description provided for @reasonCardGtin.
  ///
  /// In kk, this message translates to:
  /// **'Картаның GTIN-і расталмаған'**
  String get reasonCardGtin;

  /// No description provided for @reasonPriceMissing.
  ///
  /// In kk, this message translates to:
  /// **'РРЦ көрсетіңіз'**
  String get reasonPriceMissing;

  /// No description provided for @reasonSkuMissing.
  ///
  /// In kk, this message translates to:
  /// **'Сатушы артикулын көрсетіңіз'**
  String get reasonSkuMissing;

  /// No description provided for @reasonVatMissing.
  ///
  /// In kk, this message translates to:
  /// **'ҚҚС белгісін көрсетіңіз'**
  String get reasonVatMissing;

  /// No description provided for @catalogRequest.
  ///
  /// In kk, this message translates to:
  /// **'Тауарға өтінім'**
  String get catalogRequest;

  /// No description provided for @newRequest.
  ///
  /// In kk, this message translates to:
  /// **'Жаңа өтінім'**
  String get newRequest;

  /// No description provided for @editRequest.
  ///
  /// In kk, this message translates to:
  /// **'Өтінімді өзгерту'**
  String get editRequest;

  /// No description provided for @noRequests.
  ///
  /// In kk, this message translates to:
  /// **'Өтінімдер жоқ'**
  String get noRequests;

  /// No description provided for @noRequestsBody.
  ///
  /// In kk, this message translates to:
  /// **'Каталогта жоқ тауарды қосу үшін өтінім жіберіңіз.'**
  String get noRequestsBody;

  /// No description provided for @reqDraft.
  ///
  /// In kk, this message translates to:
  /// **'Жоба'**
  String get reqDraft;

  /// No description provided for @reqInReview.
  ///
  /// In kk, this message translates to:
  /// **'Модерацияда'**
  String get reqInReview;

  /// No description provided for @reqNeedsChanges.
  ///
  /// In kk, this message translates to:
  /// **'Түзету қажет'**
  String get reqNeedsChanges;

  /// No description provided for @reqApproved.
  ///
  /// In kk, this message translates to:
  /// **'Мақұлданды'**
  String get reqApproved;

  /// No description provided for @reqRejected.
  ///
  /// In kk, this message translates to:
  /// **'Қабылданбады'**
  String get reqRejected;

  /// No description provided for @moderatorComment.
  ///
  /// In kk, this message translates to:
  /// **'Модератордың пікірі'**
  String get moderatorComment;

  /// No description provided for @nameKk.
  ///
  /// In kk, this message translates to:
  /// **'Атауы (қазақша)'**
  String get nameKk;

  /// No description provided for @nameRu.
  ///
  /// In kk, this message translates to:
  /// **'Атауы (орысша)'**
  String get nameRu;

  /// No description provided for @descriptionKk.
  ///
  /// In kk, this message translates to:
  /// **'Сипаттамасы (қазақша)'**
  String get descriptionKk;

  /// No description provided for @descriptionRu.
  ///
  /// In kk, this message translates to:
  /// **'Сипаттамасы (орысша)'**
  String get descriptionRu;

  /// No description provided for @gtinConfirmed.
  ///
  /// In kk, this message translates to:
  /// **'расталды'**
  String get gtinConfirmed;

  /// No description provided for @gtinSource.
  ///
  /// In kk, this message translates to:
  /// **'GTIN көзі'**
  String get gtinSource;

  /// No description provided for @gtinSourceKind.
  ///
  /// In kk, this message translates to:
  /// **'GTIN көзінің түрі'**
  String get gtinSourceKind;

  /// No description provided for @gtinHelp.
  ///
  /// In kk, this message translates to:
  /// **'Қаптамадағы 8, 12, 13 немесе 14 сан'**
  String get gtinHelp;

  /// No description provided for @gtinRule.
  ///
  /// In kk, this message translates to:
  /// **'GTIN 8, 12, 13 немесе 14 саннан тұрады'**
  String get gtinRule;

  /// No description provided for @srcManufacturer.
  ///
  /// In kk, this message translates to:
  /// **'Өндіруші'**
  String get srcManufacturer;

  /// No description provided for @srcPackaging.
  ///
  /// In kk, this message translates to:
  /// **'Ресми қаптама'**
  String get srcPackaging;

  /// No description provided for @srcOfficialCatalog.
  ///
  /// In kk, this message translates to:
  /// **'Ресми каталог'**
  String get srcOfficialCatalog;

  /// No description provided for @requestFormNote.
  ///
  /// In kk, this message translates to:
  /// **'Өтінім жоба ретінде сақталады. Модерацияға жіберу үшін GTIN және оның көзі қажет; модератор GTIN-ді растайды.'**
  String get requestFormNote;

  /// No description provided for @saveDraft.
  ///
  /// In kk, this message translates to:
  /// **'Жобаны сақтау'**
  String get saveDraft;

  /// No description provided for @savedDraft.
  ///
  /// In kk, this message translates to:
  /// **'Жоба сақталды'**
  String get savedDraft;

  /// No description provided for @submitForModeration.
  ///
  /// In kk, this message translates to:
  /// **'Модерацияға жіберу'**
  String get submitForModeration;

  /// No description provided for @submitted.
  ///
  /// In kk, this message translates to:
  /// **'Жіберілді'**
  String get submitted;

  /// No description provided for @unitPiece.
  ///
  /// In kk, this message translates to:
  /// **'дана'**
  String get unitPiece;

  /// No description provided for @unitKg.
  ///
  /// In kk, this message translates to:
  /// **'кг'**
  String get unitKg;

  /// No description provided for @unitTonne.
  ///
  /// In kk, this message translates to:
  /// **'т'**
  String get unitTonne;

  /// No description provided for @unitBag.
  ///
  /// In kk, this message translates to:
  /// **'қап'**
  String get unitBag;

  /// No description provided for @unitM.
  ///
  /// In kk, this message translates to:
  /// **'м'**
  String get unitM;

  /// No description provided for @unitM2.
  ///
  /// In kk, this message translates to:
  /// **'м²'**
  String get unitM2;

  /// No description provided for @unitM3.
  ///
  /// In kk, this message translates to:
  /// **'м³'**
  String get unitM3;

  /// No description provided for @unitLitre.
  ///
  /// In kk, this message translates to:
  /// **'л'**
  String get unitLitre;

  /// No description provided for @unitPack.
  ///
  /// In kk, this message translates to:
  /// **'қаптама'**
  String get unitPack;

  /// No description provided for @unitRoll.
  ///
  /// In kk, this message translates to:
  /// **'орам'**
  String get unitRoll;

  /// No description provided for @unitSheet.
  ///
  /// In kk, this message translates to:
  /// **'парақ'**
  String get unitSheet;

  /// No description provided for @unitPallet.
  ///
  /// In kk, this message translates to:
  /// **'паллет'**
  String get unitPallet;

  /// No description provided for @productCount.
  ///
  /// In kk, this message translates to:
  /// **'{count} тауар'**
  String productCount(int count);

  /// No description provided for @offerCount.
  ///
  /// In kk, this message translates to:
  /// **'{count} ұсыныс'**
  String offerCount(int count);

  /// No description provided for @foundCount.
  ///
  /// In kk, this message translates to:
  /// **'Табылды: {count}'**
  String foundCount(int count);

  /// No description provided for @invitationsPending.
  ///
  /// In kk, this message translates to:
  /// **'Жаңа шақырулар: {count}'**
  String invitationsPending(int count);

  /// No description provided for @cannotPublishCount.
  ///
  /// In kk, this message translates to:
  /// **'Жариялау үшін {count} шарт орындалмаған'**
  String cannotPublishCount(int count);

  /// No description provided for @minOrder.
  ///
  /// In kk, this message translates to:
  /// **'Ең аз тапсырыс: {qty}'**
  String minOrder(String qty);

  /// No description provided for @inStockQty.
  ///
  /// In kk, this message translates to:
  /// **'Қалдық: {qty}'**
  String inStockQty(String qty);

  /// No description provided for @stock.
  ///
  /// In kk, this message translates to:
  /// **'Қалдық: {qty}'**
  String stock(String qty);

  /// No description provided for @minQty.
  ///
  /// In kk, this message translates to:
  /// **'Ең азы: {qty}'**
  String minQty(String qty);

  /// No description provided for @stepQty.
  ///
  /// In kk, this message translates to:
  /// **'Қадамы: {qty}'**
  String stepQty(String qty);

  /// No description provided for @packPrice.
  ///
  /// In kk, this message translates to:
  /// **'Қаптама бағасы: {price}'**
  String packPrice(String price);

  /// No description provided for @minTotal.
  ///
  /// In kk, this message translates to:
  /// **'Ең аз тапсырыс сомасы: {price}'**
  String minTotal(String price);

  /// No description provided for @pricePerUnit.
  ///
  /// In kk, this message translates to:
  /// **'Баға, {unit} үшін'**
  String pricePerUnit(String unit);

  /// No description provided for @deliveryDays.
  ///
  /// In kk, this message translates to:
  /// **'Жеткізу: {min}–{max} күн'**
  String deliveryDays(int min, int max);

  /// No description provided for @cardCreated.
  ///
  /// In kk, this message translates to:
  /// **'Карта құрылды: {catalogNo}'**
  String cardCreated(String catalogNo);

  /// No description provided for @lastActive.
  ///
  /// In kk, this message translates to:
  /// **'Соңғы белсенділік: {when}'**
  String lastActive(String when);

  /// No description provided for @expiresAt.
  ///
  /// In kk, this message translates to:
  /// **'{when} дейін жарамды'**
  String expiresAt(String when);

  /// No description provided for @codeSent.
  ///
  /// In kk, this message translates to:
  /// **'{contact} контактісіне 6 таңбалы код жіберілді. Ол 15 минут жарамды.'**
  String codeSent(String contact);

  /// No description provided for @invitedBy.
  ///
  /// In kk, this message translates to:
  /// **'Шақырған: {name}'**
  String invitedBy(String name);

  /// No description provided for @errInvalidField.
  ///
  /// In kk, this message translates to:
  /// **'Өрісті тексеріңіз: {field}'**
  String errInvalidField(String field);

  /// No description provided for @unsavedTitle.
  ///
  /// In kk, this message translates to:
  /// **'Сақталмаған өзгерістер'**
  String get unsavedTitle;

  /// No description provided for @unsavedBody.
  ///
  /// In kk, this message translates to:
  /// **'Сақтамай шығасыз ба? Енгізілген өзгерістер жоғалады.'**
  String get unsavedBody;

  /// No description provided for @stay.
  ///
  /// In kk, this message translates to:
  /// **'Қалу'**
  String get stay;

  /// No description provided for @leaveWithoutSaving.
  ///
  /// In kk, this message translates to:
  /// **'Сақтамай шығу'**
  String get leaveWithoutSaving;

  /// No description provided for @resetAll.
  ///
  /// In kk, this message translates to:
  /// **'Барлығын тазалау'**
  String get resetAll;

  /// No description provided for @characteristicsMore.
  ///
  /// In kk, this message translates to:
  /// **'Тағы сипаттамалар ({count})'**
  String characteristicsMore(int count);

  /// No description provided for @characteristicsLess.
  ///
  /// In kk, this message translates to:
  /// **'Жасыру'**
  String get characteristicsLess;

  /// No description provided for @valuesMore.
  ///
  /// In kk, this message translates to:
  /// **'Тағы {count} көрсету'**
  String valuesMore(int count);

  /// No description provided for @valuesLess.
  ///
  /// In kk, this message translates to:
  /// **'Жасыру'**
  String get valuesLess;

  /// No description provided for @rangeMin.
  ///
  /// In kk, this message translates to:
  /// **'Бастап'**
  String get rangeMin;

  /// No description provided for @rangeMax.
  ///
  /// In kk, this message translates to:
  /// **'Дейін'**
  String get rangeMax;

  /// No description provided for @rangeFrom.
  ///
  /// In kk, this message translates to:
  /// **'{value} бастап'**
  String rangeFrom(String value);

  /// No description provided for @rangeTo.
  ///
  /// In kk, this message translates to:
  /// **'{value} дейін'**
  String rangeTo(String value);

  /// No description provided for @rangeInvalid.
  ///
  /// In kk, this message translates to:
  /// **'Сандарды енгізіңіз: төменгі мән жоғарғысынан аспауы керек.'**
  String get rangeInvalid;

  /// No description provided for @facetsNone.
  ///
  /// In kk, this message translates to:
  /// **'Бұл санат үшін сипаттамалар сүзгілері әзірге жоқ.'**
  String get facetsNone;

  /// No description provided for @personalSection.
  ///
  /// In kk, this message translates to:
  /// **'Жеке'**
  String get personalSection;

  /// No description provided for @switchCompany.
  ///
  /// In kk, this message translates to:
  /// **'Ауыстыру'**
  String get switchCompany;

  /// No description provided for @verifNextNone.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныстарды жариялау үшін компанияны тексеруге жіберіңіз.'**
  String get verifNextNone;

  /// No description provided for @verifNextDraft.
  ///
  /// In kk, this message translates to:
  /// **'Өтінімді аяқтап, тексеруге жіберіңіз.'**
  String get verifNextDraft;

  /// No description provided for @verifNextInReview.
  ///
  /// In kk, this message translates to:
  /// **'Өтінім тексерілуде. Шешімді күтіңіз.'**
  String get verifNextInReview;

  /// No description provided for @verifNextNeedsChanges.
  ///
  /// In kk, this message translates to:
  /// **'Тексерушінің ескертулерін түзетіп, өтінімді қайта жіберіңіз.'**
  String get verifNextNeedsChanges;

  /// No description provided for @verifNextRejected.
  ///
  /// In kk, this message translates to:
  /// **'Өтінім қабылданбады. Себебін қарап, жаңа өтінім беріңіз.'**
  String get verifNextRejected;

  /// No description provided for @verifNextReverification.
  ///
  /// In kk, this message translates to:
  /// **'Деректер өзгерді: компанияны қайта тексеруге жіберіңіз.'**
  String get verifNextReverification;

  /// No description provided for @verifNextApproved.
  ///
  /// In kk, this message translates to:
  /// **'Компания тексерілген. Белгі мәмілеге кепілдік бермейді.'**
  String get verifNextApproved;

  /// No description provided for @verifNextOwnerOnly.
  ///
  /// In kk, this message translates to:
  /// **'Өтінімді компания иесі береді.'**
  String get verifNextOwnerOnly;

  /// No description provided for @openVerification.
  ///
  /// In kk, this message translates to:
  /// **'Тексеруді ашу'**
  String get openVerification;

  /// No description provided for @offerBlockCard.
  ///
  /// In kk, this message translates to:
  /// **'Тауар'**
  String get offerBlockCard;

  /// No description provided for @offerBlockMain.
  ///
  /// In kk, this message translates to:
  /// **'Негізгі'**
  String get offerBlockMain;

  /// No description provided for @offerBlockStock.
  ///
  /// In kk, this message translates to:
  /// **'Қалдық және қаптама'**
  String get offerBlockStock;

  /// No description provided for @offerBlockPrices.
  ///
  /// In kk, this message translates to:
  /// **'Бағалар'**
  String get offerBlockPrices;

  /// No description provided for @stockUnitHelp.
  ///
  /// In kk, this message translates to:
  /// **'Қолда бар мөлшер, өлшем бірлігі: {unit}'**
  String stockUnitHelp(String unit);

  /// No description provided for @packSizeUnitHelp.
  ///
  /// In kk, this message translates to:
  /// **'Бір қаптамадағы мөлшер ({unit}). Қаптамамен сатсаңыз толтырыңыз.'**
  String packSizeUnitHelp(String unit);

  /// No description provided for @moreReasons.
  ///
  /// In kk, this message translates to:
  /// **'тағы {count}'**
  String moreReasons(int count);

  /// No description provided for @productDetails.
  ///
  /// In kk, this message translates to:
  /// **'Тауар туралы'**
  String get productDetails;

  /// No description provided for @unitPerPack.
  ///
  /// In kk, this message translates to:
  /// **'1 қаптама = {qty}'**
  String unitPerPack(String qty);

  /// No description provided for @packPriceLabel.
  ///
  /// In kk, this message translates to:
  /// **'Қаптама бағасы'**
  String get packPriceLabel;

  /// No description provided for @minTotalLabel.
  ///
  /// In kk, this message translates to:
  /// **'Ең аз тапсырыс сомасы'**
  String get minTotalLabel;

  /// No description provided for @demoPriceFrom.
  ///
  /// In kk, this message translates to:
  /// **'Демонстрациялық баға: {price} бастап'**
  String demoPriceFrom(String price);

  /// No description provided for @demoPriceLabel.
  ///
  /// In kk, this message translates to:
  /// **'Демонстрациялық баға'**
  String get demoPriceLabel;

  /// No description provided for @demoOffersTitle.
  ///
  /// In kk, this message translates to:
  /// **'Демонстрациялық ұсыныстар'**
  String get demoOffersTitle;

  /// No description provided for @priceLevel.
  ///
  /// In kk, this message translates to:
  /// **'Баға деңгейі'**
  String get priceLevel;

  /// No description provided for @bestPrice.
  ///
  /// In kk, this message translates to:
  /// **'Ең төмен баға'**
  String get bestPrice;

  /// No description provided for @levelUnavailable.
  ///
  /// In kk, this message translates to:
  /// **'Бұл деңгей жоқ'**
  String get levelUnavailable;

  /// No description provided for @verifiedSupplier.
  ///
  /// In kk, this message translates to:
  /// **'Тексерілген жеткізуші'**
  String get verifiedSupplier;

  /// No description provided for @wholesaleGuest.
  ///
  /// In kk, this message translates to:
  /// **'Көтерме бағаларды тексерілген сатып алушы компаниялардың қызметкерлері көреді.'**
  String get wholesaleGuest;

  /// No description provided for @wholesaleNotAllowed.
  ///
  /// In kk, this message translates to:
  /// **'Көтерме бағаларды «Сатып алушы» бағыты бар тексерілген компания көреді. Кабинетте осындай компанияны таңдаңыз немесе тексеруден өтіңіз.'**
  String get wholesaleNotAllowed;

  /// No description provided for @wholesaleFor.
  ///
  /// In kk, this message translates to:
  /// **'{company} компаниясының көтерме бағалары'**
  String wholesaleFor(String company);

  /// No description provided for @deliveryNotIncluded.
  ///
  /// In kk, this message translates to:
  /// **'Жеткізу бағаға кірмейді, сатушымен бөлек келісіледі.'**
  String get deliveryNotIncluded;

  /// No description provided for @assortmentNote.
  ///
  /// In kk, this message translates to:
  /// **'Бағалар — осы жеткізушінің базалық бірлік үшін РРЦ.'**
  String get assortmentNote;

  /// No description provided for @assortmentEmpty.
  ///
  /// In kk, this message translates to:
  /// **'Жарияланған ұсыныстар әзірге жоқ'**
  String get assortmentEmpty;

  /// No description provided for @offerPublicYes.
  ///
  /// In kk, this message translates to:
  /// **'Каталогта көрсетіледі'**
  String get offerPublicYes;

  /// No description provided for @offerPublicNo.
  ///
  /// In kk, this message translates to:
  /// **'Каталогта көрсетілмейді'**
  String get offerPublicNo;

  /// No description provided for @offerPublicNote.
  ///
  /// In kk, this message translates to:
  /// **'Көрсетуді жүйе анықтайды: «Жарияланған» таңдауы, «Жеткізуші» бағыты бар тексерілген компания және расталған, бұғатталмаған карточка. Қалдық тек деңгейдің қолжетімділігіне әсер етеді.'**
  String get offerPublicNote;

  /// No description provided for @supplierRemovalTitle.
  ///
  /// In kk, this message translates to:
  /// **'«Жеткізуші» бағытын алып тастау керек пе?'**
  String get supplierRemovalTitle;

  /// No description provided for @supplierRemovalBody.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныстар мен өтінімдер сақталады, бірақ каталогтан жойылады: жарияланғандары «Жасырылған» күйіне өтеді. Бағытты қайта қосқанда компания қайта тексеруден өтеді, ал ұсыныстарды өзіңіз қайта жариялайсыз.'**
  String get supplierRemovalBody;

  /// No description provided for @cancel.
  ///
  /// In kk, this message translates to:
  /// **'Бас тарту'**
  String get cancel;

  /// No description provided for @demoPriceShort.
  ///
  /// In kk, this message translates to:
  /// **'Демо баға: {price} бастап'**
  String demoPriceShort(String price);

  /// No description provided for @brandNone.
  ///
  /// In kk, this message translates to:
  /// **'Брендсіз'**
  String get brandNone;

  /// No description provided for @brandSaved.
  ///
  /// In kk, this message translates to:
  /// **'{name} (бұрын көрсетілген)'**
  String brandSaved(String name);

  /// No description provided for @brandHint.
  ///
  /// In kk, this message translates to:
  /// **'Тек модератор тексеру кезінде компанияңызға рұқсат еткен брендтер.'**
  String get brandHint;

  /// No description provided for @brandNoneAllowed.
  ///
  /// In kk, this message translates to:
  /// **'Компанияңызға әзірге бірде-бір бренд рұқсат етілмеген. Өтінімді брендсіз жіберуге немесе модератордан брендке рұқсат сұрауға болады.'**
  String get brandNoneAllowed;

  /// No description provided for @errBrandNotAllowed.
  ///
  /// In kk, this message translates to:
  /// **'Бұл бренд сіздің компанияңызға рұқсат етілмеген. Рұқсат етілген брендті таңдаңыз немесе «Брендсіз» қалдырыңыз.'**
  String get errBrandNotAllowed;

  /// No description provided for @pfManufacturer.
  ///
  /// In kk, this message translates to:
  /// **'Өндіруші'**
  String get pfManufacturer;

  /// No description provided for @pfManufacturerHint.
  ///
  /// In kk, this message translates to:
  /// **'Тауарды шығаратын компания. Бренді бар тауар үшін міндетті.'**
  String get pfManufacturerHint;

  /// No description provided for @pfCountry.
  ///
  /// In kk, this message translates to:
  /// **'Өндірілген елі'**
  String get pfCountry;

  /// No description provided for @pfMpn.
  ///
  /// In kk, this message translates to:
  /// **'Өндірушінің артикулы'**
  String get pfMpn;

  /// No description provided for @pfMpnHint.
  ///
  /// In kk, this message translates to:
  /// **'Қаптамадағы немесе өндіруші каталогындағы модель коды. Өз артикулыңызды ұсыныста көрсетесіз.'**
  String get pfMpnHint;

  /// No description provided for @pfModel.
  ///
  /// In kk, this message translates to:
  /// **'Модель'**
  String get pfModel;

  /// No description provided for @pfModelHint.
  ///
  /// In kk, this message translates to:
  /// **'Өндірушідегі модель атауы, мысалы «ПК 300». Толтырмауға болады.'**
  String get pfModelHint;

  /// No description provided for @pfNetWeight.
  ///
  /// In kk, this message translates to:
  /// **'Нетто салмағы'**
  String get pfNetWeight;

  /// No description provided for @pfGrossWeight.
  ///
  /// In kk, this message translates to:
  /// **'Брутто салмағы'**
  String get pfGrossWeight;

  /// No description provided for @pfLength.
  ///
  /// In kk, this message translates to:
  /// **'Ұзындығы'**
  String get pfLength;

  /// No description provided for @pfWidth.
  ///
  /// In kk, this message translates to:
  /// **'Ені'**
  String get pfWidth;

  /// No description provided for @pfHeight.
  ///
  /// In kk, this message translates to:
  /// **'Биіктігі'**
  String get pfHeight;

  /// No description provided for @pfSize.
  ///
  /// In kk, this message translates to:
  /// **'Қаптама өлшемдері (Ұ × Е × Б)'**
  String get pfSize;

  /// No description provided for @pfSizeHint.
  ///
  /// In kk, this message translates to:
  /// **'Қаптамадағы тауардың бір базалық бірлігі үшін. Дерек болмаса, толтырмауға болады.'**
  String get pfSizeHint;

  /// No description provided for @pfKg.
  ///
  /// In kk, this message translates to:
  /// **'кг'**
  String get pfKg;

  /// No description provided for @pfMm.
  ///
  /// In kk, this message translates to:
  /// **'мм'**
  String get pfMm;

  /// No description provided for @pfPhotoHint.
  ///
  /// In kk, this message translates to:
  /// **'1-ден {max}-ке дейін фотосурет, JPEG немесе PNG, 10 МБ-қа дейін. Бірінші фотосурет — басты. Тек өз фотосуреттеріңізді немесе құқығыңыз бар суреттерді пайдаланыңыз.'**
  String pfPhotoHint(Object max);

  /// No description provided for @pfPhotoAdd.
  ///
  /// In kk, this message translates to:
  /// **'Фотосурет қосу'**
  String get pfPhotoAdd;

  /// No description provided for @pfPhotoUploading.
  ///
  /// In kk, this message translates to:
  /// **'Жүктелуде…'**
  String get pfPhotoUploading;

  /// No description provided for @pfPhotoMain.
  ///
  /// In kk, this message translates to:
  /// **'Басты'**
  String get pfPhotoMain;

  /// No description provided for @pfPhotoMakeMain.
  ///
  /// In kk, this message translates to:
  /// **'Басты ету'**
  String get pfPhotoMakeMain;

  /// No description provided for @pfPhotoRemoveLabel.
  ///
  /// In kk, this message translates to:
  /// **'{n}-фотосуретті алып тастау'**
  String pfPhotoRemoveLabel(Object n);

  /// No description provided for @pfPhotoAlt.
  ///
  /// In kk, this message translates to:
  /// **'{n}-фотосурет'**
  String pfPhotoAlt(Object n);

  /// No description provided for @pfPhotoCamera.
  ///
  /// In kk, this message translates to:
  /// **'Камерамен түсіру'**
  String get pfPhotoCamera;

  /// No description provided for @pfPhotoGallery.
  ///
  /// In kk, this message translates to:
  /// **'Галереядан таңдау'**
  String get pfPhotoGallery;

  /// No description provided for @pfPhotoCameraDenied.
  ///
  /// In kk, this message translates to:
  /// **'Камераға рұқсат жоқ. Телефон баптауларында қолданбаға рұқсат беріңіз.'**
  String get pfPhotoCameraDenied;

  /// No description provided for @pfPhotoGalleryDenied.
  ///
  /// In kk, this message translates to:
  /// **'Фотосуреттерге рұқсат жоқ. Телефон баптауларында қолданбаға рұқсат беріңіз.'**
  String get pfPhotoGalleryDenied;

  /// No description provided for @pfPhotoNoCamera.
  ///
  /// In kk, this message translates to:
  /// **'Бұл құрылғыда камера қолжетімсіз. Фотосуретті галереядан таңдаңыз.'**
  String get pfPhotoNoCamera;

  /// No description provided for @pfPhotoRestored.
  ///
  /// In kk, this message translates to:
  /// **'Қолданба қайта іске қосылғанға дейін түсірілген сурет қосылды. Оны тексеріңіз.'**
  String get pfPhotoRestored;

  /// No description provided for @pfNotSet.
  ///
  /// In kk, this message translates to:
  /// **'Көрсетілмеген'**
  String get pfNotSet;

  /// No description provided for @pfChooseCategory.
  ///
  /// In kk, this message translates to:
  /// **'Санатты таңдаңыз: оның сипаттамалары мен өлшем бірліктері шығады.'**
  String get pfChooseCategory;

  /// No description provided for @pfNoTemplate.
  ///
  /// In kk, this message translates to:
  /// **'Бұл санаттың сипаттамалары әлі белгіленбеген. Тауарды оларсыз сақтауға болады.'**
  String get pfNoTemplate;

  /// No description provided for @pfRequiredNote.
  ///
  /// In kk, this message translates to:
  /// **'* — міндетті сипаттамалар'**
  String get pfRequiredNote;

  /// No description provided for @pfYes.
  ///
  /// In kk, this message translates to:
  /// **'Иә'**
  String get pfYes;

  /// No description provided for @pfNo.
  ///
  /// In kk, this message translates to:
  /// **'Жоқ'**
  String get pfNo;

  /// No description provided for @pfFrom.
  ///
  /// In kk, this message translates to:
  /// **'Кемінде {n}.'**
  String pfFrom(Object n);

  /// No description provided for @pfTo.
  ///
  /// In kk, this message translates to:
  /// **'Ең көбі {n}.'**
  String pfTo(Object n);

  /// No description provided for @pfGroupCount.
  ///
  /// In kk, this message translates to:
  /// **'Саны'**
  String get pfGroupCount;

  /// No description provided for @pfGroupSize.
  ///
  /// In kk, this message translates to:
  /// **'Қимасы'**
  String get pfGroupSize;

  /// No description provided for @pfGroupAdd.
  ///
  /// In kk, this message translates to:
  /// **'Топ қосу'**
  String get pfGroupAdd;

  /// No description provided for @pfGroupRemove.
  ///
  /// In kk, this message translates to:
  /// **'Алып тастау'**
  String get pfGroupRemove;

  /// No description provided for @pfSeveral.
  ///
  /// In kk, this message translates to:
  /// **'Бірнешеуін таңдауға болады.'**
  String get pfSeveral;

  /// No description provided for @pfWithoutGtin.
  ///
  /// In kk, this message translates to:
  /// **'GTIN жоқ'**
  String get pfWithoutGtin;

  /// No description provided for @pfNoGtinReason.
  ///
  /// In kk, this message translates to:
  /// **'Тауарда неге GTIN жоқ'**
  String get pfNoGtinReason;

  /// No description provided for @pfNoGtinHint.
  ///
  /// In kk, this message translates to:
  /// **'Мысалы, тауар қаптамасыз, үйіп сатылады. Себебін модератор тексереді. Кодты ойдан шығаруға болмайды.'**
  String get pfNoGtinHint;

  /// No description provided for @pfOfferNow.
  ///
  /// In kk, this message translates to:
  /// **'Баға мен қалдықты қазір толтыру'**
  String get pfOfferNow;

  /// No description provided for @pfOfferNowText.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныс жобасы өтініммен бірге сақталады. Модератор оны көрмейді. Карточка мақұлданғаннан кейін ол «Менің ұсыныстарым» бөлімінде пайда болады, жариялауды өзіңіз шешесіз.'**
  String get pfOfferNowText;

  /// No description provided for @pfOfferLater.
  ///
  /// In kk, this message translates to:
  /// **'Бағаны, қалдықты және көтерме шарттарды модератор карточканы мақұлдағаннан кейін ұсыныста көрсетесіз.'**
  String get pfOfferLater;

  /// No description provided for @pfOfferUnit.
  ///
  /// In kk, this message translates to:
  /// **'Алдымен санат пен өлшем бірлігін таңдаңыз: ұсыныс өрістері соларға байланысты.'**
  String get pfOfferUnit;

  /// No description provided for @pfOfferKept.
  ///
  /// In kk, this message translates to:
  /// **'Өтініммен бірге ұсыныс жобасы сақталды. Модератор оны көрмейді.'**
  String get pfOfferKept;

  /// No description provided for @pfOpenOffer.
  ///
  /// In kk, this message translates to:
  /// **'Ұсынысты ашу'**
  String get pfOpenOffer;

  /// No description provided for @pfNotANumber.
  ///
  /// In kk, this message translates to:
  /// **'Сан енгізіңіз.'**
  String get pfNotANumber;

  /// No description provided for @pfNotAnInteger.
  ///
  /// In kk, this message translates to:
  /// **'Бүтін сан енгізіңіз.'**
  String get pfNotAnInteger;

  /// No description provided for @pfOutOfRange.
  ///
  /// In kk, this message translates to:
  /// **'Мән рұқсат етілмейді.'**
  String get pfOutOfRange;

  /// No description provided for @pfTooLong.
  ///
  /// In kk, this message translates to:
  /// **'Мәтін тым ұзын немесе рұқсат етілмеген таңбалар бар.'**
  String get pfTooLong;

  /// No description provided for @pfInvalidGroups.
  ///
  /// In kk, this message translates to:
  /// **'Әр топта саны мен қимасын көрсетіңіз. Бірдей қималарды біріктіріңіз.'**
  String get pfInvalidGroups;

  /// No description provided for @errImageType.
  ///
  /// In kk, this message translates to:
  /// **'Тек JPEG және PNG фотосуреттері жарайды.'**
  String get errImageType;

  /// No description provided for @errImageTooLarge.
  ///
  /// In kk, this message translates to:
  /// **'Фотосурет 10 МБ-қа және 40 мегапиксельге дейін болуы керек.'**
  String get errImageTooLarge;

  /// No description provided for @errImages.
  ///
  /// In kk, this message translates to:
  /// **'Кемінде бір фотосурет қосыңыз. Фотосурет сақталмаса, оны қайта жүктеңіз.'**
  String get errImages;

  /// No description provided for @errPackGtin.
  ///
  /// In kk, this message translates to:
  /// **'Қаптама штрихкоды қате: 8, 12, 13 немесе 14 сан, бақылау саны дұрыс болуы керек.'**
  String get errPackGtin;

  /// No description provided for @errPackKind.
  ///
  /// In kk, this message translates to:
  /// **'Бұл қаптама түрі санатта қолданылмайды.'**
  String get errPackKind;

  /// No description provided for @errPackSize.
  ///
  /// In kk, this message translates to:
  /// **'Қаптамадағы мөлшер: оң сан; даналық тауар үшін бүтін. Қаптамамен сату үшін міндетті.'**
  String get errPackSize;

  /// No description provided for @errNoGtinReason.
  ///
  /// In kk, this message translates to:
  /// **'Тауарда GTIN жоқ болу себебін көрсетіңіз, 500 таңбаға дейін.'**
  String get errNoGtinReason;

  /// No description provided for @errGtinRequired.
  ///
  /// In kk, this message translates to:
  /// **'Бұл санаттағы тауарға GTIN керек.'**
  String get errGtinRequired;

  /// No description provided for @errCategoryNotLeaf.
  ///
  /// In kk, this message translates to:
  /// **'Ішкі санаттары жоқ санатты таңдаңыз.'**
  String get errCategoryNotLeaf;

  /// No description provided for @errUnitNotAllowed.
  ///
  /// In kk, this message translates to:
  /// **'Осы санатта қолданылатын өлшем бірлігін таңдаңыз.'**
  String get errUnitNotAllowed;

  /// No description provided for @errCharacteristics.
  ///
  /// In kk, this message translates to:
  /// **'Сипаттамаларды тексеріңіз: белгіленген өрістер толтырылмаған немесе қате толтырылған.'**
  String get errCharacteristics;

  /// No description provided for @errUpdateRequired.
  ///
  /// In kk, this message translates to:
  /// **'Бұл санаттағы тауарларды толтыру үшін қолданбаны жаңартыңыз.'**
  String get errUpdateRequired;

  /// No description provided for @errManufacturer.
  ///
  /// In kk, this message translates to:
  /// **'Өндірушіні көрсетіңіз (200 таңбаға дейін). Бренді бар тауар үшін бұл міндетті.'**
  String get errManufacturer;

  /// No description provided for @errDescriptionKk.
  ///
  /// In kk, this message translates to:
  /// **'Қазақша сипаттамасын толтырыңыз (2000 таңбаға дейін).'**
  String get errDescriptionKk;

  /// No description provided for @errDescriptionRu.
  ///
  /// In kk, this message translates to:
  /// **'Орысша сипаттамасын толтырыңыз (2000 таңбаға дейін).'**
  String get errDescriptionRu;

  /// No description provided for @errNetWeight.
  ///
  /// In kk, this message translates to:
  /// **'Нетто салмағы: килограммен оң сан, үтірден кейін 3 таңбаға дейін.'**
  String get errNetWeight;

  /// No description provided for @errGrossWeight.
  ///
  /// In kk, this message translates to:
  /// **'Брутто салмағы: килограммен оң сан, нетто салмағынан кем емес.'**
  String get errGrossWeight;

  /// No description provided for @errCategory.
  ///
  /// In kk, this message translates to:
  /// **'Санатты таңдаңыз.'**
  String get errCategory;

  /// No description provided for @errUnit.
  ///
  /// In kk, this message translates to:
  /// **'Базалық өлшем бірлігін таңдаңыз.'**
  String get errUnit;

  /// No description provided for @errGtinInvalid.
  ///
  /// In kk, this message translates to:
  /// **'GTIN қате: 8, 12, 13 немесе 14 сан, бақылау саны дұрыс болуы керек.'**
  String get errGtinInvalid;

  /// No description provided for @errGtinSourceMissing.
  ///
  /// In kk, this message translates to:
  /// **'GTIN дереккөзін көрсетіңіз.'**
  String get errGtinSourceMissing;

  /// No description provided for @errVatStatus.
  ///
  /// In kk, this message translates to:
  /// **'ҚҚС мәртебесін таңдаңыз.'**
  String get errVatStatus;

  /// No description provided for @errStock.
  ///
  /// In kk, this message translates to:
  /// **'Қалдық қате: теріс емес сан, даналық тауар үшін бүтін.'**
  String get errStock;

  /// No description provided for @errOfferQuantity.
  ///
  /// In kk, this message translates to:
  /// **'РРЦ: минимум қадамға еселі, қаптамамен сатуда қадам қаптамаға еселі болуы керек. Даналап сатуда қадам — 1.'**
  String get errOfferQuantity;

  /// No description provided for @pfSectionCategory.
  ///
  /// In kk, this message translates to:
  /// **'Санат және өлшем бірлігі'**
  String get pfSectionCategory;

  /// No description provided for @pfSectionName.
  ///
  /// In kk, this message translates to:
  /// **'Атауы'**
  String get pfSectionName;

  /// No description provided for @pfSectionBrand.
  ///
  /// In kk, this message translates to:
  /// **'Бренд және өндіруші'**
  String get pfSectionBrand;

  /// No description provided for @pfSectionCharacteristics.
  ///
  /// In kk, this message translates to:
  /// **'Техникалық сипаттамалар'**
  String get pfSectionCharacteristics;

  /// No description provided for @pfSectionPhotos.
  ///
  /// In kk, this message translates to:
  /// **'Фотосуреттер'**
  String get pfSectionPhotos;

  /// No description provided for @pfSectionDescription.
  ///
  /// In kk, this message translates to:
  /// **'Сипаттамасы'**
  String get pfSectionDescription;

  /// No description provided for @pfSectionSize.
  ///
  /// In kk, this message translates to:
  /// **'Қаптаманың салмағы мен өлшемдері'**
  String get pfSectionSize;

  /// No description provided for @pfSectionOffer.
  ///
  /// In kk, this message translates to:
  /// **'Коммерциялық ұсыныс'**
  String get pfSectionOffer;

  /// No description provided for @packCoil.
  ///
  /// In kk, this message translates to:
  /// **'бухта'**
  String get packCoil;

  /// No description provided for @packReel.
  ///
  /// In kk, this message translates to:
  /// **'катушка'**
  String get packReel;

  /// No description provided for @packBox.
  ///
  /// In kk, this message translates to:
  /// **'қорап'**
  String get packBox;

  /// No description provided for @packBalloon.
  ///
  /// In kk, this message translates to:
  /// **'баллон'**
  String get packBalloon;

  /// No description provided for @packBucket.
  ///
  /// In kk, this message translates to:
  /// **'шелек'**
  String get packBucket;

  /// No description provided for @packCanister.
  ///
  /// In kk, this message translates to:
  /// **'канистр'**
  String get packCanister;

  /// No description provided for @packPallet.
  ///
  /// In kk, this message translates to:
  /// **'паллет'**
  String get packPallet;

  /// No description provided for @packBag.
  ///
  /// In kk, this message translates to:
  /// **'қап'**
  String get packBag;

  /// No description provided for @packKind.
  ///
  /// In kk, this message translates to:
  /// **'Қаптама түрі'**
  String get packKind;

  /// No description provided for @packGtin.
  ///
  /// In kk, this message translates to:
  /// **'Қаптама штрихкоды'**
  String get packGtin;

  /// No description provided for @packGtinHint.
  ///
  /// In kk, this message translates to:
  /// **'Қораптағы немесе паллеттегі код, егер болса. Бұл тауардың өз штрихкоды емес.'**
  String get packGtinHint;

  /// No description provided for @errPackageSide.
  ///
  /// In kk, this message translates to:
  /// **'Миллиметрмен бүтін сан енгізіңіз.'**
  String get errPackageSide;

  /// No description provided for @kindChange.
  ///
  /// In kk, this message translates to:
  /// **'Өзгерту'**
  String get kindChange;

  /// No description provided for @changeTitle.
  ///
  /// In kk, this message translates to:
  /// **'{catalogNo} карточкасын өзгерту'**
  String changeTitle(String catalogNo);

  /// No description provided for @changeIntro.
  ///
  /// In kk, this message translates to:
  /// **'Сіз жалпы каталог карточкасын өзгертуді ұсынасыз. Модератор мақұлдағаннан кейін өзгерістерді барлық жеткізушілер көреді.'**
  String get changeIntro;

  /// No description provided for @changeLinked.
  ///
  /// In kk, this message translates to:
  /// **'Карточкада жеткізушілердің ұсыныстары бар: санат, бірлік, бренд және толтырылған мәндер өзгермейді, атаудағы сандар да өзгермейді. Бос өрістерді толтыруға болады.'**
  String get changeLinked;

  /// No description provided for @changeGtin.
  ///
  /// In kk, this message translates to:
  /// **'Карточканың GTIN-і: {gtin}. Оны тек модератор өзгертеді.'**
  String changeGtin(String gtin);

  /// No description provided for @changeGtinNone.
  ///
  /// In kk, this message translates to:
  /// **'Карточкада GTIN жоқ. Оны тек модератор растайды.'**
  String get changeGtinNone;

  /// No description provided for @cardChangedSupplier.
  ///
  /// In kk, this message translates to:
  /// **'Өтінім жазылғаннан кейін карточка өзгерді. Бұл өтінім енді қолданылмайды: жаңа өзгерту өтінімін жасаңыз.'**
  String get cardChangedSupplier;

  /// No description provided for @gtinCardFound.
  ///
  /// In kk, this message translates to:
  /// **'Осы GTIN-мен карточка бар: {catalogNo} · {name}.'**
  String gtinCardFound(String catalogNo, String name);

  /// No description provided for @gtinCardHidden.
  ///
  /// In kk, this message translates to:
  /// **'Осы GTIN-мен карточка бар ({catalogNo}), бірақ қазір оған ұсыныс жасау мүмкін емес.'**
  String gtinCardHidden(String catalogNo);

  /// No description provided for @gtinOwnRequest.
  ///
  /// In kk, this message translates to:
  /// **'Сізде осы GTIN-мен №{id} өтінім бар ({status}).'**
  String gtinOwnRequest(int id, String status);

  /// No description provided for @gtinFree.
  ///
  /// In kk, this message translates to:
  /// **'Осы GTIN-мен карточка жоқ.'**
  String get gtinFree;

  /// No description provided for @openRequest.
  ///
  /// In kk, this message translates to:
  /// **'Өтінімді ашу'**
  String get openRequest;

  /// No description provided for @proposeChange.
  ///
  /// In kk, this message translates to:
  /// **'Өзгертуді ұсыну'**
  String get proposeChange;

  /// No description provided for @changeRequestN.
  ///
  /// In kk, this message translates to:
  /// **'№{id} өзгерту өтінімі'**
  String changeRequestN(int id);

  /// No description provided for @createCard.
  ///
  /// In kk, this message translates to:
  /// **'Жаңа тауар жасау'**
  String get createCard;

  /// No description provided for @pfLeftOverNames.
  ///
  /// In kk, this message translates to:
  /// **'Жаңа санатта мына сипаттамалар жоқ: {names}. Олардың мәндері сақталмайды. Сақтағанға дейін бұрынғы санатқа қайтсаңыз, олар қайта шығады.'**
  String pfLeftOverNames(String names);

  /// No description provided for @errGtinInOwnRequest.
  ///
  /// In kk, this message translates to:
  /// **'Сізде осы GTIN-мен аяқталмаған өтінім бар. Соны аяқтаңыз.'**
  String get errGtinInOwnRequest;

  /// No description provided for @errChangeNotAllowed.
  ///
  /// In kk, this message translates to:
  /// **'Бұл карточканы өзгертуді тек оған ұсынысы бар немесе бренді рұқсат етілген жеткізуші ұсына алады.'**
  String get errChangeNotAllowed;

  /// No description provided for @errChangeRequestOpen.
  ///
  /// In kk, this message translates to:
  /// **'Бұл карточкаға аяқталмаған өзгерту өтініміңіз бар.'**
  String get errChangeRequestOpen;

  /// No description provided for @errCardChanged.
  ///
  /// In kk, this message translates to:
  /// **'Өтінім жазылғаннан кейін карточка өзгерді. Жаңа өзгерту өтінімін жасаңыз.'**
  String get errCardChanged;

  /// No description provided for @errCardLocked.
  ///
  /// In kk, this message translates to:
  /// **'Карточкада жеткізушілердің ұсыныстары бар: санат, бірлік, GTIN, бренд және толтырылған сипаттамалар өзгермейді.'**
  String get errCardLocked;

  /// No description provided for @errCardIdentity.
  ///
  /// In kk, this message translates to:
  /// **'Ұсыныстары бар карточканың атауындағы сандар өзгермейді.'**
  String get errCardIdentity;

  /// No description provided for @errCardUnchanged.
  ///
  /// In kk, this message translates to:
  /// **'Ештеңе өзгермеді.'**
  String get errCardUnchanged;

  /// No description provided for @pfCounter.
  ///
  /// In kk, this message translates to:
  /// **'Сипаттамалар: {total}, міндетті: {required}, толтырылған міндетті: {required} ішінен {filled}'**
  String pfCounter(int total, int required, int filled);

  /// No description provided for @pfCounterMissing.
  ///
  /// In kk, this message translates to:
  /// **'Толтырылмаған міндетті: {count}'**
  String pfCounterMissing(int count);
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['kk', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'kk':
      return AppLocalizationsKk();
    case 'ru':
      return AppLocalizationsRu();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
