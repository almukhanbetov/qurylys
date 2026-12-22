import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ui.dart';
import '../data/product_form_repository.dart';

/// Photos of the product: the first one is the main one. They are uploaded at
/// once and attached when the form is saved.
class PhotoField extends ConsumerStatefulWidget {
  const PhotoField({super.key, required this.initial, required this.onChanged, required this.onBusy});

  final List<int> initial;
  final ValueChanged<List<int>> onChanged;
  final ValueChanged<bool> onBusy;

  @override
  ConsumerState<PhotoField> createState() => _PhotoFieldState();
}

class _PhotoFieldState extends ConsumerState<PhotoField> {
  late List<int> _ids = [...widget.initial];
  bool _busy = false;

  void _set(List<int> ids) {
    setState(() => _ids = ids);
    widget.onChanged(ids);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _upload(ref.read(lostPhotosProvider), restored: true);
    });
  }

  Future<void> _add() async {
    final l = context.l;
    final source = await showModalBottomSheet<PhotoSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(l.pfPhotoCamera),
              onTap: () => Navigator.pop(context, PhotoSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(l.pfPhotoGallery),
              onTap: () => Navigator.pop(context, PhotoSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final left = maxPhotos - _ids.length;
    await _upload(() => ref.read(photoPickerProvider)(source, left));
  }

  /// Uploads what [pick] gives, one by one: what is uploaded stays when a later photo fails.
  Future<void> _upload(Future<List<Uint8List>> Function() pick, {bool restored = false}) async {
    setState(() => _busy = true);
    widget.onBusy(true);
    try {
      final repo = ref.read(productFormRepositoryProvider);
      final photos = await pick();
      for (final bytes in photos.take(maxPhotos - _ids.length)) {
        final id = await repo.uploadPhoto(bytes);
        if (!mounted) return;
        _set([..._ids, id]);
        if (restored) showMessage(context, context.l.pfPhotoRestored);
      }
    } on PhotoPickException catch (e) {
      if (mounted) showMessage(context, _problem(context.l, e.problem));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        widget.onBusy(false);
      }
    }
  }

  static String _problem(AppLocalizations l, PhotoProblem p) => switch (p) {
    PhotoProblem.cameraDenied => l.pfPhotoCameraDenied,
    PhotoProblem.galleryDenied => l.pfPhotoGalleryDenied,
    PhotoProblem.noCamera => l.pfPhotoNoCamera,
    PhotoProblem.failed => l.errorGeneric,
  };

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l.pfPhotoHint(maxPhotos), style: t.bodySmall?.copyWith(color: Neutral.c600)),
        const SizedBox(height: Space.sm),
        for (final (i, id) in _ids.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.sm),
            child: Row(
              children: [
                Semantics(
                  label: l.pfPhotoAlt(i + 1),
                  image: true,
                  child: SizedBox(width: 88, height: 88, child: ProductImage(imageId: id)),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: i == 0
                      ? Text(l.pfPhotoMain, style: t.titleSmall)
                      : Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: _busy ? null : () => _set([id, ..._ids.where((x) => x != id)]),
                            child: Text(l.pfPhotoMakeMain),
                          ),
                        ),
                ),
                IconButton(
                  tooltip: l.pfPhotoRemoveLabel(i + 1),
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _busy ? null : () => _set([..._ids.where((x) => x != id)]),
                ),
              ],
            ),
          ),
        if (_ids.length < maxPhotos)
          OutlinedButton.icon(
            onPressed: _busy ? null : _add,
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.add_photo_alternate_outlined),
            label: Text(_busy ? l.pfPhotoUploading : l.pfPhotoAdd),
          ),
      ],
    );
  }
}
