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

/// The field keeps its state while the form list scrolls it away, and an upload
/// reaches the form even if the field is gone by then (F-5): the shot kept by
/// Android over a restart is given only once.
class _PhotoFieldState extends ConsumerState<PhotoField> with AutomaticKeepAliveClientMixin {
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
    // Everything the upload needs is taken now: the field may be gone when it answers.
    final l = context.l;
    final messenger = ScaffoldMessenger.of(context);
    final onChanged = widget.onChanged;
    final onBusy = widget.onBusy;
    final repo = ref.read(productFormRepositoryProvider);
    var ids = [..._ids];
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    setState(() => _busy = true);
    onBusy(true);
    try {
      final photos = await pick();
      for (final bytes in photos.take(maxPhotos - ids.length)) {
        final id = await repo.uploadPhoto(bytes);
        ids = [...ids, id];
        if (mounted) setState(() => _ids = ids);
        onChanged(ids);
        if (restored) say(l.pfPhotoRestored);
      }
    } on PhotoPickException catch (e) {
      say(_problem(l, e.problem));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
      onBusy(false);
    }
  }

  static String _problem(AppLocalizations l, PhotoProblem p) => switch (p) {
    PhotoProblem.cameraDenied => l.pfPhotoCameraDenied,
    PhotoProblem.galleryDenied => l.pfPhotoGalleryDenied,
    PhotoProblem.noCamera => l.pfPhotoNoCamera,
    PhotoProblem.failed => l.errorGeneric,
  };

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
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
