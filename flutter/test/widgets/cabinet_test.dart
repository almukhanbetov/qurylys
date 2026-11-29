import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qurylys_mobile/features/account/ui/cabinet_screen.dart';
import 'package:qurylys_mobile/features/catalog_requests/ui/request_screens.dart';
import 'package:qurylys_mobile/features/seller_offers/ui/offer_screens.dart';

import '../support/harness.dart';

/// The cabinet lists only what `GET /me` allows. The server checks again;
/// these tests make sure the app does not offer what the user cannot do.
void main() {
  Future<void> scrollTo(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(find.text(text), 200, scrollable: find.byType(Scrollable).first);
  }

  testWidgets('guest sees sign in and register, no company sections', (tester) async {
    await pumpApp(tester, child: const CabinetScreen());
    expect(find.text(ru.signIn), findsOneWidget);
    expect(find.text(ru.register), findsOneWidget);
    expect(find.text(ru.myOffers), findsNothing);
  });

  testWidgets('owner of a supplier sees offers and catalogue requests', (tester) async {
    await pumpApp(
      tester,
      child: const CabinetScreen(),
      me: meWith(companies: [membership()], active: 10),
    );
    await scrollTo(tester, ru.catalogRequests);
    expect(find.text(ru.myOffers), findsOneWidget);
    expect(find.text(ru.catalogRequests), findsOneWidget);
  });

  testWidgets('employee of a supplier sees offers but not catalogue requests', (tester) async {
    await pumpApp(
      tester,
      child: const CabinetScreen(),
      me: meWith(companies: [membership(role: 'employee')], active: 10),
    );
    await scrollTo(tester, ru.myOffers);
    expect(find.text(ru.myOffers), findsOneWidget);
    expect(find.text(ru.catalogRequests), findsNothing);
  });

  testWidgets('buyer-only company has no supplier sections and says orders are not ready', (tester) async {
    await pumpApp(
      tester,
      child: const CabinetScreen(),
      me: meWith(companies: [membership(supplier: false, buyer: true)], active: 10),
    );
    await scrollTo(tester, ru.ordersSoon);
    expect(find.text(ru.myOffers), findsNothing);
    expect(find.text(ru.ordersSoon), findsOneWidget);
  });

  testWidgets('member without an active company is asked to choose one', (tester) async {
    await pumpApp(
      tester,
      child: const CabinetScreen(),
      me: meWith(companies: [membership()], active: null),
    );
    expect(find.text(ru.chooseCompanyBody), findsOneWidget);
    expect(find.text(ru.companySections), findsNothing);
  });

  testWidgets('platform staff is told the staff tools are on the web', (tester) async {
    await pumpApp(
      tester,
      child: const CabinetScreen(),
      me: meWith(roles: ['mrx'], permissions: ['catalog.moderate']),
    );
    await scrollTo(tester, ru.staffWebOnly);
    expect(find.text(ru.roleMrx), findsOneWidget);
    expect(find.text(ru.permModerate), findsOneWidget);
  });

  testWidgets('an employee opening the request form directly gets "no access"', (tester) async {
    await pumpApp(
      tester,
      routes: [GoRoute(path: '/', builder: (_, _) => const RequestFormScreen())],
      me: meWith(companies: [membership(role: 'employee')], active: 10),
    );
    expect(find.text(ru.forbiddenTitle), findsOneWidget);
  });

  testWidgets('a buyer-only company cannot open "my offers"', (tester) async {
    await pumpApp(
      tester,
      routes: [GoRoute(path: '/', builder: (_, _) => const OffersScreen())],
      me: meWith(companies: [membership(supplier: false, buyer: true)], active: 10),
    );
    expect(find.text(ru.forbiddenTitle), findsOneWidget);
  });

  testWidgets('a signed-out user opening a company screen is asked to sign in', (tester) async {
    await pumpApp(
      tester,
      routes: [GoRoute(path: '/', builder: (_, _) => const OffersScreen())],
    );
    expect(find.text(ru.sessionExpiredTitle), findsOneWidget);
    expect(find.widgetWithText(FilledButton, ru.signIn), findsOneWidget);
  });
}
