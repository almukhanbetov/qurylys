import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qurylys_mobile/core/app_providers.dart';
import 'package:qurylys_mobile/core/network/api_client.dart';
import 'package:qurylys_mobile/features/product_form/data/product_form_repository.dart';
import 'package:qurylys_mobile/features/product_form/ui/photo_field.dart';

import '../support/fakes.dart';
import '../support/harness.dart';

final _photo = Uint8List.fromList(const [1, 2, 3]);

/// The photo field with a fake phone: [pick] stands for the camera and the
/// gallery, [lost] for a shot Android kept while the app was stopped.
Future<({FakeAdapter adapter, List<int> ids, List<(PhotoSource, int)> asked})> _pump(
  WidgetTester tester, {
  List<int> initial = const [],
  Future<List<Uint8List>> Function(PhotoSource source, int left)? pick,
  Future<List<Uint8List>> Function()? lost,
}) async {
  var next = 20;
  final adapter = FakeAdapter(
    (r) => FakeReply(201, {
      'data': {'id': next++, 'width': 10, 'height': 10},
    }),
  );
  final api = ApiClient(baseUrl: 'http://test/api/v1', session: memorySession(), locale: () => 'ru', adapter: adapter);
  final ids = [...initial];
  final asked = <(PhotoSource, int)>[];
  await pumpApp(
    tester,
    child: Scaffold(
      body: SingleChildScrollView(
        child: PhotoField(
          initial: initial,
          onChanged: (v) => ids
            ..clear()
            ..addAll(v),
          onBusy: (_) {},
        ),
      ),
    ),
    overrides: [
      apiClientProvider.overrideWithValue(api),
      photoPickerProvider.overrideWithValue((source, left) {
        asked.add((source, left));
        return pick?.call(source, left) ?? Future.value(const <Uint8List>[]);
      }),
      lostPhotosProvider.overrideWithValue(lost ?? () async => const []),
    ],
  );
  await tester.pumpAndSettle();
  return (adapter: adapter, ids: ids, asked: asked);
}

int _uploads(FakeAdapter a) => a.requests.where((r) => r.path == '/product-images').length;

Future<void> _choose(WidgetTester tester, String option) async {
  await tester.tap(find.text(ru.pfPhotoAdd));
  await tester.pumpAndSettle();
  expect(find.text(ru.pfPhotoCamera), findsOneWidget);
  expect(find.text(ru.pfPhotoGallery), findsOneWidget);
  await tester.tap(find.text(option));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('closing the choice asks the phone nothing', (tester) async {
    final f = await _pump(tester);
    await tester.tap(find.text(ru.pfPhotoAdd));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20)); // outside the sheet
    await tester.pumpAndSettle();
    expect(find.text(ru.pfPhotoCamera), findsNothing);
    expect(f.asked, isEmpty);
  });

  testWidgets('the camera takes one shot to the end of the list', (tester) async {
    final f = await _pump(tester, initial: [7], pick: (_, _) async => [_photo]);
    await _choose(tester, ru.pfPhotoCamera);
    expect(f.asked, [(PhotoSource.camera, 4)]);
    expect(f.ids, [7, 20]);
    expect(find.text(ru.pfPhotoMakeMain), findsOneWidget);
  });

  testWidgets('a cancelled shot changes nothing and says nothing', (tester) async {
    final f = await _pump(tester, initial: [7]);
    await _choose(tester, ru.pfPhotoCamera);
    expect(_uploads(f.adapter), 0);
    expect(f.ids, [7]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('no access to the camera or photos is named', (tester) async {
    var problem = PhotoProblem.cameraDenied;
    final f = await _pump(tester, pick: (_, _) => throw PhotoPickException(problem));
    await _choose(tester, ru.pfPhotoCamera);
    expect(find.text(ru.pfPhotoCameraDenied), findsOneWidget);
    problem = PhotoProblem.galleryDenied;
    await _choose(tester, ru.pfPhotoGallery);
    expect(find.text(ru.pfPhotoGalleryDenied), findsOneWidget);
    problem = PhotoProblem.noCamera;
    await _choose(tester, ru.pfPhotoCamera);
    expect(find.text(ru.pfPhotoNoCamera), findsOneWidget);
    expect(_uploads(f.adapter), 0);
  });

  testWidgets('the gallery adds several photos up to the limit', (tester) async {
    final f = await _pump(tester, initial: [1, 2], pick: (_, left) async => List.filled(left + 2, _photo));
    await _choose(tester, ru.pfPhotoGallery);
    expect(f.asked, [(PhotoSource.gallery, 3)]);
    expect(f.ids, [1, 2, 20, 21, 22]);
    expect(find.text(ru.pfPhotoAdd), findsNothing);
  });

  testWidgets('a shot kept by Android while the app was stopped is added on return', (tester) async {
    final f = await _pump(tester, initial: [7], lost: () async => [_photo]);
    expect(f.ids, [7, 20]);
    expect(find.text(ru.pfPhotoRestored), findsOneWidget);
    expect(f.asked, isEmpty);
  });

  testWidgets('a kept shot does not go over the limit', (tester) async {
    final f = await _pump(tester, initial: [1, 2, 3, 4, 5], lost: () async => [_photo]);
    expect(_uploads(f.adapter), 0);
    expect(find.text(ru.pfPhotoRestored), findsNothing);
  });

  // F-5 (27.12): the form is a lazy list. Right after a restart the field may be
  // built, start the restore and leave the built part of the list (the form
  // grows when categories load) before the upload answers; the shot must still
  // reach the form and the message must still be shown.
  testWidgets('a kept shot reaches the form when the field leaves the list during the upload', (tester) async {
    final kept = Completer<List<Uint8List>>();
    var calls = 0;
    var next = 20;
    final adapter = FakeAdapter(
      (r) => FakeReply(201, {
        'data': {'id': next++, 'width': 10, 'height': 10},
      }),
    );
    final api = ApiClient(
      baseUrl: 'http://test/api/v1',
      session: memorySession(),
      locale: () => 'ru',
      adapter: adapter,
    );
    var ids = <int>[];
    final scroll = ScrollController();
    await pumpApp(
      tester,
      child: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) => ListView(
            controller: scroll,
            children: [
              const SizedBox(height: 3000),
              PhotoField(initial: ids, onChanged: (v) => setState(() => ids = v), onBusy: (_) {}),
              const SizedBox(height: 5000),
            ],
          ),
        ),
      ),
      overrides: [
        apiClientProvider.overrideWithValue(api),
        photoPickerProvider.overrideWithValue((_, _) async => const <Uint8List>[]),
        // Android gives a kept shot once.
        lostPhotosProvider.overrideWithValue(() => calls++ == 0 ? kept.future : Future.value(const <Uint8List>[])),
      ],
    );
    expect(calls, 0); // not built yet
    scroll.jumpTo(2900); // the field is built and starts the restore
    await tester.pump();
    await tester.pump();
    expect(calls, 1);
    scroll.jumpTo(7000); // and leaves the visible part of the list
    await tester.pump();
    kept.complete([_photo]);
    await tester.pumpAndSettle();
    expect(_uploads(adapter), 1);
    expect(ids, [20]);
    expect(find.text(ru.pfPhotoRestored), findsOneWidget);
    scroll.jumpTo(2900);
    await tester.pumpAndSettle();
    expect(find.text(ru.pfPhotoMain), findsOneWidget);
    expect(_uploads(adapter), 1);
  });

  testWidgets('a kept shot reaches the form even if the field is gone before the upload answers', (tester) async {
    final kept = Completer<List<Uint8List>>();
    var next = 20;
    final adapter = FakeAdapter(
      (r) => FakeReply(201, {
        'data': {'id': next++, 'width': 10, 'height': 10},
      }),
    );
    final api = ApiClient(
      baseUrl: 'http://test/api/v1',
      session: memorySession(),
      locale: () => 'ru',
      adapter: adapter,
    );
    var ids = <int>[];
    var shown = false;
    late StateSetter rebuild;
    await pumpApp(
      tester,
      child: Scaffold(
        body: StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return shown
                ? PhotoField(initial: ids, onChanged: (v) => setState(() => ids = v), onBusy: (_) {})
                : const SizedBox();
          },
        ),
      ),
      overrides: [
        apiClientProvider.overrideWithValue(api),
        photoPickerProvider.overrideWithValue((_, _) async => const <Uint8List>[]),
        lostPhotosProvider.overrideWithValue(() => kept.future),
      ],
    );
    rebuild(() => shown = true);
    await tester.pump();
    await tester.pump();
    rebuild(() => shown = false); // the field is removed while the shot is on its way
    await tester.pump();
    expect(find.byType(PhotoField), findsNothing);
    kept.complete([_photo]);
    await tester.pumpAndSettle();
    expect(_uploads(adapter), 1);
    expect(ids, [20]);
    expect(find.text(ru.pfPhotoRestored), findsOneWidget);
  });

  test('phone errors map to the reasons shown', () {
    PhotoProblem of(String code) => PhotoPickException.of(PlatformException(code: code)).problem;
    expect(of('camera_access_denied'), PhotoProblem.cameraDenied);
    expect(of('photo_access_denied'), PhotoProblem.galleryDenied);
    expect(of('no_available_camera'), PhotoProblem.noCamera);
    expect(of('something_else'), PhotoProblem.failed);
  });
}
