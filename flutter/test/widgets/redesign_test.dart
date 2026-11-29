import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:qurylys_mobile/core/widgets/ui.dart';

import '../support/harness.dart';

void main() {
  testWidgets('a form with unsaved changes asks before leaving', (tester) async {
    await pumpApp(
      tester,
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => context.push('/form'), child: const Text('open')),
            ),
          ),
        ),
        GoRoute(
          path: '/form',
          builder: (_, _) => UnsavedGuard(
            dirty: true,
            child: Scaffold(appBar: AppBar(), body: const Text('form')),
          ),
        ),
      ],
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    // System back: stays after "stay", leaves after "leave".
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(ru.unsavedTitle), findsOneWidget);
    await tester.tap(find.text(ru.stay));
    await tester.pumpAndSettle();
    expect(find.text('form'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text(ru.leaveWithoutSaving));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a clean form leaves without asking', (tester) async {
    await pumpApp(
      tester,
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(onPressed: () => context.push('/form'), child: const Text('open')),
            ),
          ),
        ),
        GoRoute(
          path: '/form',
          builder: (_, _) => UnsavedGuard(
            dirty: false,
            child: Scaffold(appBar: AppBar(), body: const Text('form')),
          ),
        ),
      ],
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(ru.unsavedTitle), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  test('Kazakh and Russian have the same strings', () {
    Set<String> keys(String f) =>
        (jsonDecode(File(f).readAsStringSync()) as Map<String, dynamic>).keys.where((k) => !k.startsWith('@')).toSet();
    final kk = keys('lib/l10n/app_kk.arb');
    final ru = keys('lib/l10n/app_ru.arb');
    expect(kk.difference(ru), isEmpty);
    expect(ru.difference(kk), isEmpty);
  });

  test('category icons follow the slug and fall back to a neutral box', () {
    expect(categoryIcon('cement-dry-mixes'), isNot(Icons.inventory_2_outlined));
    expect(categoryIcon('roofing'), Icons.roofing_outlined);
    expect(categoryIcon('something-else'), Icons.inventory_2_outlined);
  });
}
