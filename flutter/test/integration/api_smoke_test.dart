// End-to-end check of the app's API layer against a real QURYLYS backend.
//
// Runs only when QURYLYS_API_BASE_URL is set; otherwise every test is skipped.
// It creates users and companies, so point it at a local or test backend
// only — never production. Required:
//   QURYLYS_API_BASE_URL  e.g. http://127.0.0.1:8081/api/v1
//   QURYLYS_OUTBOX        directory of CONTACT_DELIVERY=local (outbox.jsonl)
//   QURYLYS_ADMIN_CONTACT and QURYLYS_ADMIN_PASSWORD_FILE  a super administrator
//     (SA) created with `make admin-create`; it signs in with the SA code and
//     the one-time code from the outbox, as SA rights need that session
//
//   flutter test test/integration/api_smoke_test.dart
@Tags(['integration'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/core/format/bin.dart';
import 'package:qurylys_mobile/core/network/api_client.dart';
import 'package:qurylys_mobile/core/network/api_exception.dart';
import 'package:qurylys_mobile/core/network/session_store.dart';
import 'package:qurylys_mobile/features/account/data/account_models.dart';
import 'package:qurylys_mobile/features/account/data/account_repository.dart';
import 'package:qurylys_mobile/features/catalog/data/catalog_models.dart';
import 'package:qurylys_mobile/features/catalog/data/catalog_repository.dart';
import 'package:qurylys_mobile/features/catalog_requests/data/catalog_request_models.dart';
import 'package:qurylys_mobile/features/catalog_requests/data/catalog_request_repository.dart';
import 'package:qurylys_mobile/features/product_form/data/product_details.dart';
import 'package:qurylys_mobile/features/product_form/data/product_form_repository.dart';
import 'package:qurylys_mobile/features/seller_offers/data/seller_offer_models.dart';
import 'package:qurylys_mobile/features/seller_offers/data/seller_offer_repository.dart';

import '../support/fakes.dart';

final env = Platform.environment;
final base = env['QURYLYS_API_BASE_URL'];
final skip = base == null ? 'set QURYLYS_API_BASE_URL to run against a backend' : null;

/// One device: its own secure storage and API client, like one installed app.
class Device {
  Device() : session = memorySession() {
    api = ApiClient(baseUrl: base!, session: session, locale: () => 'kk');
  }

  final SessionStore session;
  late final ApiClient api;
  late final account = AccountRepository(api);
  late final catalog = CatalogRepository(api);
  late final offers = SellerOfferRepository(api);
  late final requests = CatalogRequestRepository(api);
  late final form = ProductFormRepository(api);
}

/// A plain 64×48 PNG: no real product is shown.
final photo = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAEAAAAAwCAIAAAAuKetIAAAARElEQVR42u3PQQkAAAgEsItjEuPY/2kFv8JgBZaafi0CAgICAgIC'
  'AgICAgICAgICAgICAgICAgICAgICAgICAgICAlcLK59Qlw1vGPEAAAAASUVORK5CYII=',
);

final runId = DateTime.now().millisecondsSinceEpoch;
var seq = 0;
String email(String who) => 'm$runId.${seq++}.$who@example.kz';

/// A БИН that the server accepts: 11 digits from [seed] with the first digit
/// [lead], then the control digit (some bases have none — the next one is taken).
String validBin(int seed, int lead) {
  for (var n = seed; ; n++) {
    final base = '$lead${(n % 10000000000).toString().padLeft(10, '0')}';
    for (var d = 0; d <= 9; d++) {
      if (binChecksum('$base$d')) return '$base$d';
    }
  }
}

const password = 'mobile horse battery 2026';

String lastCode(String contact) {
  final f = File('${env['QURYLYS_OUTBOX']}/outbox.jsonl');
  final lines = f.readAsLinesSync().reversed;
  for (final l in lines) {
    final m = jsonDecode(l) as Map<String, Object?>;
    if (m['to'] == contact) return m['code'] as String;
  }
  throw StateError('no code for $contact');
}

Future<Device> registered(String contact, {String name = 'Мобиль Тест'}) async {
  final d = Device();
  final challenge = await d.account.register(fullName: name, contact: contact, password: password);
  await d.account.confirmRegistration(challenge, lastCode(contact));
  return d;
}

/// Signs in as SA: password with the SA role code, then the one-time code.
/// SA rights act only in a session opened this way (migration 00019); the
/// mobile app itself has no SA sign-in.
Future<Device> signedInSA(String contact, String password) async {
  final d = Device();
  final challenge = await d.api.post(
    '/auth/login',
    body: {'contact': contact, 'password': password, 'role_code': 'SA'},
    parse: (x) => (x as Map)['challenge'] as String,
  );
  await d.api.post('/auth/login/confirm', body: {'challenge': challenge, 'code': lastCode(contact)});
  return d;
}

Matcher apiFailure(ApiFailure f, [String? code]) =>
    isA<ApiException>().having((e) => e.failure, 'failure', f).having((e) => e.code, 'code', code ?? anything);

/// Stable 14-digit GTIN with a valid check digit.
String gtin(int n) {
  final body = n.toString().padLeft(13, '0');
  var sum = 0;
  for (var i = 0; i < 13; i++) {
    final d = int.parse(body[i]);
    sum += i.isEven ? d * 3 : d;
  }
  return '$body${(10 - sum % 10) % 10}';
}

void main() {
  late Device admin;
  late Device owner;
  late int companyId;
  late int cardId;
  late int categoryId;
  late String childSlug;
  late int brandId;
  // The reviewer of the company's verification request (MRX).
  late Device mrx;
  late Map verificationRequest;

  setUpAll(() async {
    if (skip != null) return;
    admin = await signedInSA(
      env['QURYLYS_ADMIN_CONTACT']!,
      File(env['QURYLYS_ADMIN_PASSWORD_FILE']!).readAsStringSync().trim(),
    );
    final adminMe = await admin.account.me();
    for (final p in ['catalog.moderate', 'catalog.categories', 'catalog.brands']) {
      await admin.api.put('/admin/users/${adminMe.id}/permissions/$p', body: {'enabled': true});
    }
    // A nested category, a brand and a real card with a confirmed GTIN.
    final roots = await admin.catalog.categoryTree();
    categoryId = await admin.api.post(
      '/admin/categories',
      body: {
        'parent_id': roots.first.id,
        'slug': 'mob-$runId',
        'name_kk': 'Мобиль санат',
        'name_ru': 'Мобильная категория',
        'sort_order': 0,
      },
      parse: (d) => ((d as Map)['id'] as num).toInt(),
    );
    childSlug = 'mob-$runId';
    brandId = await admin.api.post(
      '/admin/brands',
      body: {'name': 'Mobile Brand $runId'},
      parse: (d) => ((d as Map)['id'] as num).toInt(),
    );
    cardId = await admin.api.post(
      '/admin/products',
      body: {
        'image_ids': [await admin.form.uploadPhoto(photo)],
        'details': const ProductDetails(manufacturer: 'Mobile Brand').toJson(),
        'category_id': categoryId,
        'name_kk': 'Мобиль цемент М500 $runId',
        'name_ru': 'Мобильный цемент М500 $runId',
        'description_kk': 'Тест',
        'description_ru': 'Тест',
        'brand_id': brandId,
        'unit': 'bag',
        'gtin': {'gtin': gtin(runId % 10000000000000), 'source_kind': 'manufacturer', 'source': 'Тест'},
      },
      parse: (d) => ((d as Map)['id'] as num).toInt(),
    );
  });

  group('public catalogue', skip: skip, () {
    test('tree, nested category, search, filters, brand and product', () async {
      final d = Device();
      final roots = await d.catalog.categoryTree();
      expect(roots, isNotEmpty);
      final child = findCategory(roots, childSlug);
      expect(child, isNotNull, reason: 'nested category is in the tree');
      expect(child!.depth, 1);

      final inChild = await d.catalog.products(ProductQuery(category: childSlug));
      expect(inChild.items.map((p) => p.id), contains(cardId));
      // The parent includes its subcategories.
      final inParent = await d.catalog.products(ProductQuery(category: roots.first.slug), pageSize: 48);
      expect(inParent.items.map((p) => p.id), contains(cardId));

      final found = await d.catalog.products(ProductQuery(q: 'М500 $runId'));
      expect(found.items.single.id, cardId);
      final byBrand = await d.catalog.products(ProductQuery(brandId: brandId));
      expect(byBrand.items.single.brandId, brandId);

      final cheapFirst = await d.catalog.products(const ProductQuery(sort: ProductSort.priceAsc), pageSize: 48);
      final prices = cheapFirst.items.where((p) => p.minPrice != null).map((p) => p.minPrice!.amountTiyn).toList();
      expect(prices, orderedEquals([...prices]..sort()));

      final p = await d.catalog.product(cardId);
      expect(p.categoryPath.map((c) => c.slug), [roots.first.slug, childSlug]);
      expect(p.gtin, hasLength(14));

      final brands = await d.catalog.brands(q: 'Mobile Brand $runId');
      expect(brands.items.single.id, brandId);
      expect((await d.catalog.brand(brandId)).productCount, 1);
    });

    test('demo offers are labelled, kept apart and carry no wholesale data', () async {
      final d = Device();
      final page = await d.catalog.products(const ProductQuery(sort: ProductSort.offers, q: 'цемент'));
      final withOffers = page.items.firstWhere((p) => p.demoOfferCount > 0);
      expect(withOffers.minPrice, isNull, reason: 'demo prices never make a real price "from" (R7)');
      final raw = await d.api.get('/products/${withOffers.id}/offers', parse: (x) => x as List);
      expect(raw, isNotEmpty);
      for (final o in raw.cast<Map>()) {
        expect(o['is_demo'], isTrue);
        expect(o.keys, isNot(contains('wholesale')));
        expect(o.keys, isNot(contains('seller_sku')));
      }
      final offers = await d.catalog.offers(withOffers.id);
      final available = offers.where((o) => o.retail.inStock).map((o) => o.retail.price.amountTiyn).toList();
      expect(available, orderedEquals([...available]..sort()), reason: 'cheapest available first (MP-01)');
    });

    test('hidden companies are not revealed by direct links', () async {
      final d = Device();
      // Demo supplier no. 1 exists in seed data but is not a public supplier.
      await expectLater(d.catalog.supplier(1), throwsA(apiFailure(ApiFailure.notFound, 'supplier_not_found')));
      await expectLater(d.catalog.supplier(999999), throwsA(apiFailure(ApiFailure.notFound, 'supplier_not_found')));
      await expectLater(d.catalog.product(99999999), throwsA(apiFailure(ApiFailure.notFound)));
    });
  });

  group('accounts and sessions', skip: skip, () {
    test('register, sign in on two devices, end the other session', () async {
      final contact = email('owner');
      owner = await registered(contact);
      expect(owner.session.hasSession, isTrue);
      final me = await owner.account.me();
      expect(me.companies, isEmpty);

      final phone = Device();
      await phone.account.login(contact, password);
      final sessions = await owner.account.sessions();
      expect(sessions.length, 2);
      expect(sessions.where((s) => s.current), hasLength(1));

      final expired = expectLater(phone.api.sessionExpired, emits(null));
      await owner.account.endOtherSessions();
      await expectLater(phone.account.me(), throwsA(apiFailure(ApiFailure.unauthorized)));
      await expired;
      expect(phone.session.hasSession, isFalse, reason: 'the ended session is forgotten on the device');
    });

    test('wrong password and a used code are refused', () async {
      final d = Device();
      await expectLater(
        d.account.login(email('nobody'), 'wrong password 123'),
        throwsA(apiFailure(ApiFailure.unauthorized, 'invalid_credentials')),
      );
      final contact = email('reg');
      final ch = await d.account.register(fullName: 'Тест', contact: contact, password: password);
      final code = lastCode(contact);
      await d.account.confirmRegistration(ch, code);
      final again = Device();
      await expectLater(
        again.account.confirmRegistration(ch, code),
        throwsA(apiFailure(ApiFailure.invalid, 'invalid_code')),
      );
    });

    test('password recovery ends every session', () async {
      final contact = email('forgot');
      final d = await registered(contact);
      final other = Device();
      final ch = await other.account.forgot(contact);
      await other.account.reset(ch, lastCode(contact), 'new mobile password 2026');
      await expectLater(d.account.me(), throwsA(apiFailure(ApiFailure.unauthorized)));
      await other.account.login(contact, 'new mobile password 2026');
      expect((await other.account.me()).id, isPositive);
    });

    test('logout forgets the session on the device and on the server', () async {
      final d = await registered(email('logout'));
      final stolen = d.session.cookie!;
      await d.account.logout();
      expect(d.session.hasSession, isFalse);
      final thief = Device();
      await thief.session.save(stolen);
      await expectLater(thief.account.me(), throwsA(apiFailure(ApiFailure.unauthorized)));
    });
  });

  group('company, verification and supplier work', skip: skip, () {
    test('create a company, switch context, isolation from strangers', () async {
      companyId = await owner.account.createCompany(
        CompanyDetails(
          name: 'ТОО Мобиль $runId',
          bin: validBin(runId, 7),
          city: 'Алматы',
          legalAddress: 'ул. Абая, 1',
          actualAddress: 'ул. Абая, 1',
          workPhone: '+7 701 000 00 01',
          representativeName: 'Директор',
          isBuyer: true,
          isSupplier: true,
        ),
      );
      final second = await owner.account.createCompany(
        CompanyDetails(
          name: 'ТОО Второй $runId',
          bin: validBin(runId + 1, 8),
          city: 'Астана',
          legalAddress: 'пр. 1',
          actualAddress: 'пр. 1',
          workPhone: '+7 701 000 00 02',
          representativeName: 'Директор',
          isBuyer: true,
          isSupplier: false,
        ),
      );
      await owner.account.setActiveCompany(second);
      // Data of a company that is not the active one: 409, the app refreshes /me.
      await expectLater(
        owner.offers.list(companyId),
        throwsA(apiFailure(ApiFailure.conflict, 'company_context_mismatch')),
      );
      await owner.account.setActiveCompany(companyId);
      expect((await owner.account.me()).activeCompanyId, companyId);
      expect((await owner.account.company(companyId)).role, CompanyRole.owner);

      final stranger = await registered(email('stranger'));
      await expectLater(stranger.account.company(companyId), throwsA(apiFailure(ApiFailure.notFound)));
      await expectLater(stranger.offers.list(companyId), throwsA(apiFailure(ApiFailure.notFound)));
    });

    test('unverified supplier cannot publish; the reason says why', () async {
      final cards = await owner.offers.cards(companyId, 'М500 $runId');
      expect(cards.single.id, cardId);
      final id = await owner.offers.create(
        companyId,
        cardId,
        const SellerOfferInput(
          sellerSku: 'SKU-1',
          vatStatus: 'with_vat',
          packSize: '',
          stockQuantity: '120',
          city: 'Алматы',
          retail: OfferLevel(priceTiyn: 275050, saleMode: 'piece', minQuantity: '10', stepQuantity: '1'),
          wholesale: OfferLevel(priceTiyn: 250000, saleMode: 'piece', minQuantity: '50', stepQuantity: '1'),
        ),
      );
      final o = await owner.offers.get(companyId, id);
      expect(o.retail.priceTiyn, 275050, reason: 'exact tiyn, no float');
      expect(o.retail.minTotalTiyn, 2750500);
      expect(o.wholesale!.priceTiyn, 250000);
      expect(o.reasons, contains('company_not_verified'));
      await expectLater(owner.offers.publish(companyId, id, o.version), throwsA(apiFailure(ApiFailure.conflict)));
    });

    test('catalogue request: draft, edit, submit; employee may not', () async {
      final fields = CatalogRequestFields(
        categoryId: categoryId,
        nameKk: 'Жаңа тауар $runId',
        nameRu: 'Новый товар $runId',
        brand: 'Mobile Brand $runId',
        brandId: brandId,
        unit: 'bag',
        descriptionKk: 'Сипаттама',
        descriptionRu: 'Описание',
        noGtinReason: '',
        characteristics: const {},
        details: const ProductDetails(
          manufacturer: 'Mobile Brand',
          countryCode: 'KZ',
          mpn: 'MB-1',
          netWeightG: 25000,
          lengthMm: 600,
        ),
        imageIds: [await owner.form.uploadPhoto(photo)],
        offer: const SellerOfferInput(
          sellerSku: 'SKU-DRAFT',
          vatStatus: 'with_vat',
          packSize: '40',
          packGtin: '4870000000012',
          stockQuantity: '80',
          city: 'Алматы',
          retail: OfferLevel(priceTiyn: 199900, saleMode: 'piece', minQuantity: '1', stepQuantity: '1'),
        ),
        gtin: gtin(runId % 1000000000000 + 7),
        gtinSourceKind: 'packaging',
        gtinSource: 'Фото упаковки',
      );
      // A directory brand that is not permitted to the company is refused.
      await expectLater(
        owner.requests.create(companyId, fields),
        throwsA(apiFailure(ApiFailure.forbidden, 'brand_not_allowed')),
      );
      expect(await owner.requests.allowedBrands(companyId), isEmpty);

      // The owner sends the company for verification; the reviewer (MRX)
      // allows the brand from the request card. The decision comes later.
      await owner.account.createVerification(companyId);
      final pdf = MultipartFile.fromBytes(utf8.encode('%PDF-1.4\n% mobile test\n%%EOF\n'), filename: 'reg.pdf');
      await owner.api.post(
        '/companies/$companyId/verification/documents?kind=registration',
        body: FormData.fromMap({'file': pdf}),
      );
      await owner.account.submitVerification(companyId);
      expect((await owner.account.verification(companyId)).status, 'in_review');
      mrx = await registered(email('mrx'), name: 'MRX');
      final mrxId = (await mrx.account.me()).id;
      await admin.api.put('/admin/users/$mrxId/mrx', body: {'enabled': true});
      final list = await mrx.api.get(
        '/mrx/requests',
        query: {'status': 'in_review'},
        parse: (d) => (d as Map)['items'] as List,
      );
      verificationRequest = list.cast<Map>().firstWhere((x) => x['company_name'] == 'ТОО Мобиль $runId');
      await mrx.api.post(
        '/mrx/requests/${verificationRequest['id']}/brands',
        body: {
          'brand_ids': [brandId],
        },
      );
      expect((await owner.requests.allowedBrands(companyId)).map((b) => b.id), [brandId]);

      final id = await owner.requests.create(companyId, fields);
      var r = await owner.requests.get(companyId, id);
      expect(r.status, 'draft');
      expect(r.brandId, brandId);
      expect((r.details.countryCode, r.details.netWeightG, r.details.lengthMm), ('KZ', 25000, 600));
      expect(r.imageIds, fields.imageIds);
      expect(
        (r.offer!.sellerSku, r.offer!.packGtin, r.offer!.retail.priceTiyn),
        ('SKU-DRAFT', '04870000000012', 199900),
      );
      expect((await owner.form.countries()).where((c) => c.code == 'KZ').single.nameRu, 'Казахстан');
      expect(await owner.form.template(categoryId), isNull);
      await owner.requests.update(
        companyId,
        id,
        CatalogRequestFields(
          categoryId: fields.categoryId,
          nameKk: fields.nameKk,
          nameRu: '${fields.nameRu} (изм.)',
          brand: fields.brand,
          brandId: fields.brandId,
          unit: fields.unit,
          descriptionKk: fields.descriptionKk,
          descriptionRu: fields.descriptionRu,
          noGtinReason: '',
          characteristics: const {},
          details: r.details,
          imageIds: r.imageIds,
          offer: r.offer,
          gtin: fields.gtin,
          gtinSourceKind: fields.gtinSourceKind,
          gtinSource: fields.gtinSource,
        ),
      );
      await owner.requests.submit(companyId, id);
      r = await owner.requests.get(companyId, id);
      expect(r.status, 'in_review');
      expect(r.events.map((e) => e.action), containsAll(['created', 'submitted']));
      await expectLater(owner.requests.update(companyId, id, fields), throwsA(isA<ApiException>()));
    });

    test('employee sees offers read-only and cannot change them or file requests', () async {
      final contact = email('employee');
      await owner.api.post('/companies/$companyId/invitations', body: {'contact': contact});
      final employee = await registered(contact, name: 'Қызметкер');
      final inv = await employee.account.invitations();
      await employee.account.answerInvitation(inv.single.id, accept: true);
      final me = await employee.account.me();
      final m = me.companies.singleWhere((c) => c.id == companyId);
      expect(m.role, CompanyRole.employee);
      await employee.account.setActiveCompany(companyId);

      final list = await employee.offers.list(companyId);
      expect(list.canManage, isFalse);
      expect(list.canCreate, isFalse);
      final o = list.items.single;
      await expectLater(employee.offers.hide(companyId, o.id, o.version), throwsA(apiFailure(ApiFailure.forbidden)));
      await expectLater(employee.requests.list(companyId), throwsA(apiFailure(ApiFailure.forbidden)));
      final members = await employee.account.members(companyId);
      expect(members.where((x) => x.email != null), isEmpty, reason: 'contacts only for owners');
    });

    test('verified by MRX: supplier becomes public and the offer can be published', () async {
      // Submitted in the catalogue request test (the upload is web-only in the app).
      expect((await owner.account.verification(companyId)).status, 'in_review');
      final req = verificationRequest;
      await mrx.api.post(
        '/mrx/requests/${req['id']}/decision',
        body: {'submission_no': req['submission_no'], 'decision': 'approve', 'comment': ''},
      );

      final anon = Device();
      final suppliers = await anon.catalog.suppliers(q: 'Мобиль $runId');
      expect(suppliers.items.single.verified, isTrue);
      final s = await anon.catalog.supplier(suppliers.items.single.id);
      expect(s.name, 'ТОО Мобиль $runId');

      final offers = await owner.offers.list(companyId);
      final o = offers.items.single;
      expect(o.reasons, isEmpty);
      await owner.offers.publish(companyId, o.id, o.version);
      final published = await owner.offers.get(companyId, o.id);
      expect(published.state, OfferState.published);
      // Step 3.4: verified supplier + published + confirmed card = public, retail only.
      final pub = await anon.catalog.offers(cardId);
      expect(pub.single.isDemo, isFalse);
      expect(pub.single.supplierVerified, isTrue);
      expect(pub.single.retail.price.amountTiyn, 275050);
      expect(pub.single.vatStatus, 'with_vat');
      final raw = await anon.api.get('/products/$cardId/offers', parse: (x) => x as List);
      expect(raw.toString(), isNot(contains('250000')), reason: 'wholesale never in public answers (N1)');
      expect((await anon.catalog.product(cardId)).minPrice?.amountTiyn, 275050);
      // Wholesale: the owner's company is a verified buyer too; a guest is refused.
      final closed = await owner.catalog.closedPrices(companyId, cardId);
      expect(closed.offers[o.id]?.wholesale?.price.amountTiyn, 250000);
      await expectLater(anon.catalog.closedPrices(companyId, cardId), throwsA(apiFailure(ApiFailure.unauthorized)));
      // A stale version is refused.
      await expectLater(owner.offers.hide(companyId, o.id, o.version), throwsA(apiFailure(ApiFailure.conflict)));
    });
  });
}
