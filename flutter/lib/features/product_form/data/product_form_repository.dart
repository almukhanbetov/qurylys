import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/app_providers.dart';
import '../../../core/json.dart';
import '../../../core/network/api_client.dart';
import 'characteristics.dart';
import 'product_details.dart';

/// At most this many photos (`backend/internal/images`).
const maxPhotos = 5;

class ProductFormRepository {
  ProductFormRepository(this._api);

  final ApiClient _api;

  Future<List<Country>> countries() =>
      _api.get('/countries', parse: (d) => asJsonList(d).map(Country.fromJson).toList());

  /// null: the category has no characteristics template yet.
  Future<CategoryTemplate?> template(int categoryId) => _api.get(
    '/categories/$categoryId/template',
    parse: (d) => d == null ? null : CategoryTemplate.fromJson(asJson(d)),
  );

  /// Stores one photo and returns its number for `image_ids`.
  Future<int> uploadPhoto(Uint8List bytes) =>
      _api.upload('/product-images', bytes, parse: (d) => integer(asJson(d), 'id'));
}

final productFormRepositoryProvider = Provider((ref) => ProductFormRepository(ref.watch(apiClientProvider)));

final countriesProvider = FutureProvider<List<Country>>((ref) => ref.watch(productFormRepositoryProvider).countries());

final categoryTemplateProvider = FutureProvider.autoDispose.family<CategoryTemplate?, int>(
  (ref, id) => ref.watch(productFormRepositoryProvider).template(id),
);

enum PhotoSource { camera, gallery }

/// Why the phone gave no photo; a cancelled choice is not an error (no photos).
enum PhotoProblem { cameraDenied, galleryDenied, noCamera, failed }

class PhotoPickException implements Exception {
  const PhotoPickException(this.problem);

  final PhotoProblem problem;

  static PhotoPickException of(PlatformException e) => PhotoPickException(switch (e.code) {
    'camera_access_denied' => PhotoProblem.cameraDenied,
    'photo_access_denied' => PhotoProblem.galleryDenied,
    'no_available_camera' => PhotoProblem.noCamera,
    _ => PhotoProblem.failed,
  });
}

// Photos are made smaller and saved as JPEG by the phone, so HEIC pictures,
// big camera shots and slow connections are not a problem.
const _side = 2000.0;
const _quality = 90;

Future<List<Uint8List>> _bytes(Iterable<XFile> files) async => [for (final f in files) await f.readAsBytes()];

/// Takes a photo with the camera (one) or opens the gallery (up to [left]).
/// An empty list: the person cancelled.
final photoPickerProvider = Provider<Future<List<Uint8List>> Function(PhotoSource source, int left)>((ref) {
  return (source, left) async {
    final picker = ImagePicker();
    try {
      final files = source == PhotoSource.camera || left == 1
          ? [
              ?await picker.pickImage(
                source: source == PhotoSource.camera ? ImageSource.camera : ImageSource.gallery,
                preferredCameraDevice: CameraDevice.rear,
                maxWidth: _side,
                maxHeight: _side,
                imageQuality: _quality,
              ),
            ]
          : await picker.pickMultiImage(maxWidth: _side, maxHeight: _side, imageQuality: _quality, limit: left);
      return _bytes(files.take(left));
    } on PlatformException catch (e) {
      throw PhotoPickException.of(e);
    }
  };
});

/// Android may stop the app while the camera is open; the shot then comes back
/// on the next start and is picked up here when a photo field opens again.
final lostPhotosProvider = Provider<Future<List<Uint8List>> Function()>((ref) {
  return () async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const [];
    final LostDataResponse lost;
    try {
      lost = await ImagePicker().retrieveLostData();
    } on MissingPluginException {
      return const []; // tests and platforms without the plugin
    }
    if (lost.isEmpty) return const [];
    if (lost.exception case final e?) throw PhotoPickException.of(e);
    return _bytes(lost.files ?? const []);
  };
});
