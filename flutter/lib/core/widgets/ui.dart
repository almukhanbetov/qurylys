import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_providers.dart';
import '../config/env.dart';
import '../l10n.dart';
import '../theme/tokens.dart';

/// Icon for a category, chosen by the words of its slug. The API has no
/// category icons, so this keeps tiles recognisable
/// without inventing images.
IconData categoryIcon(String? slug) {
  final s = slug ?? '';
  bool has(List<String> words) => words.any(s.contains);
  if (has(['cement', 'mix', 'plaster', 'adhesive', 'concrete', 'putty'])) return Icons.format_paint_outlined;
  if (has(['brick', 'block', 'wall', 'stone'])) return Icons.view_module_outlined;
  if (has(['rebar', 'pipe', 'metal', 'steel', 'profile', 'beam'])) return Icons.view_week_outlined;
  if (has(['roof', 'tile', 'sheet', 'slate'])) return Icons.roofing_outlined;
  if (has(['insul', 'wool', 'foam'])) return Icons.layers_outlined;
  if (has(['drywall', 'gypsum', 'board', 'panel'])) return Icons.dashboard_outlined;
  if (has(['wood', 'timber', 'lumber'])) return Icons.forest_outlined;
  if (has(['electr', 'cable', 'light'])) return Icons.electrical_services_outlined;
  if (has(['plumb', 'water', 'sanit'])) return Icons.plumbing_outlined;
  if (has(['tool', 'fastener', 'screw', 'bolt'])) return Icons.handyman_outlined;
  if (has(['paint', 'finish', 'coat'])) return Icons.brush_outlined;
  return Icons.inventory_2_outlined;
}

/// The photo of a product, or a neutral area with the category icon when there
/// is none. Photos of unpublished cards need the session, so the cookie goes
/// along; the address is always the QURYLYS API.
class ProductImage extends StatelessWidget {
  const ProductImage({
    super.key,
    this.categorySlug,
    this.iconSize = 40,
    this.radius = Radii.md,
    this.imageId,
    this.thumb = true,
  });

  final String? categorySlug;
  final double iconSize;
  final double radius;
  final int? imageId;

  /// The small copy; the big one is for the product screen.
  final bool thumb;

  @override
  Widget build(BuildContext context) {
    if (imageId == null) return _placeholder();
    return Consumer(
      builder: (context, ref, _) {
        final cookie = ref.watch(sessionStoreProvider).cookie;
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: ColoredBox(
            color: Colors.white,
            child: Image.network(
              '${Env.apiBaseUrl}/product-images/$imageId${thumb ? '?size=thumb' : ''}',
              headers: {'Cookie': ?cookie},
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => _placeholder(),
            ),
          ),
        );
      },
    );
  }

  Widget _placeholder() {
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(color: Surfaces.field, borderRadius: BorderRadius.circular(radius)),
        child: Center(
          child: Icon(categoryIcon(categorySlug), size: iconSize, color: Brand.c400),
        ),
      ),
    );
  }
}

/// A field-looking button that opens search.
class SearchEntry extends StatelessWidget {
  const SearchEntry({super.key, required this.onTap, this.filled = true});

  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Semantics(
      button: true,
      label: l.searchHint,
      excludeSemantics: true,
      child: Material(
        color: filled ? Surfaces.field : Colors.white,
        borderRadius: BorderRadius.circular(Radii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.md),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: minTap),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: Space.sm),
              child: Row(
                children: [
                  const Icon(Icons.search_rounded, color: Neutral.c600),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      l.searchHint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: Neutral.c500),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A real search field with a clear button.
class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        autofocus: autofocus,
        textInputAction: TextInputAction.search,
        maxLength: 100,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        decoration: InputDecoration(
          hintText: hint,
          counterText: '',
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 12),
          prefixIcon: const Icon(Icons.search_rounded, color: Neutral.c600),
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  tooltip: context.l.clear,
                  icon: const Icon(Icons.cancel_rounded, color: Neutral.c400),
                  onPressed: () {
                    controller.clear();
                    onClear?.call();
                  },
                ),
        ),
      ),
    );
  }
}

/// Grey block that gently pulses while the first data loads.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = Radii.xs});

  final double? width;
  final double height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    final box = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(color: Neutral.c100, borderRadius: BorderRadius.circular(widget.radius)),
    );
    if (reduce) return box;
    return FadeTransition(opacity: Tween(begin: 0.55, end: 1.0).animate(_c), child: box);
  }
}

/// Skeleton of one product tile, same layout as the real one.
class ProductTileSkeleton extends StatelessWidget {
  const ProductTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Radii.lg)),
      padding: const EdgeInsets.all(Space.sm),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: SkeletonBox(height: double.infinity, radius: Radii.md),
          ),
          SizedBox(height: Space.sm),
          SkeletonBox(width: double.infinity),
          SizedBox(height: 6),
          SkeletonBox(width: 90),
          SizedBox(height: Space.md),
          SkeletonBox(width: 110, height: 18),
        ],
      ),
    );
  }
}

/// Skeleton of a list row.
class RowSkeleton extends StatelessWidget {
  const RowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.md),
      child: Row(
        children: [
          SkeletonBox(width: 40, height: 40, radius: Radii.sm),
          SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: double.infinity),
                SizedBox(height: 6),
                SkeletonBox(width: 120, height: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A white block of rows separated by hairlines.
class RowGroup extends StatelessWidget {
  const RowGroup({super.key, required this.children, this.margin = const EdgeInsets.symmetric(horizontal: Space.page)});

  final List<Widget> children;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final visible = children.whereType<Widget>().toList();
    return Padding(
      padding: margin,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.lg),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < visible.length; i++) ...[if (i > 0) const Divider(indent: 64), visible[i]],
          ],
        ),
      ),
    );
  }
}

/// One navigable row: icon in a tinted square, title, optional subtitle and
/// trailing value, chevron. At least 56 dp high.
class NavRow extends StatelessWidget {
  const NavRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.iconColor = Brand.c700,
    this.iconBackground = Brand.c50,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color iconColor;
  final Color iconBackground;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: Space.sm),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: iconBackground, borderRadius: BorderRadius.circular(Radii.sm)),
                child: Icon(icon, size: 20, color: iconColor),
              ),
              const SizedBox(width: Space.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w500)),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(subtitle!, style: t.bodySmall?.copyWith(color: Neutral.c600)),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: Space.sm), trailing!],
              if (showChevron && onTap != null) ...[
                const SizedBox(width: Space.xs),
                const Icon(Icons.chevron_right_rounded, color: Neutral.c400),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Title of a block on a grey page, with an optional action on the right.
class BlockTitle extends StatelessWidget {
  const BlockTitle({super.key, required this.title, this.action, this.onAction, this.padding});

  final String title;
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(Space.page, Space.lg, Space.xs, Space.xs),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

/// Fixed area under a form or detail screen for its main action. It sits above
/// the keyboard (the scaffold resizes) and above the system navigation bar.
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Surfaces.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, Space.sm), child: child),
      ),
    );
  }
}

/// Asks before leaving a form with unsaved changes. Returns true to leave.
Future<bool> confirmDiscard(BuildContext context) async {
  final l = context.l;
  final leave = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l.unsavedTitle),
      content: Text(l.unsavedBody),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l.stay)),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Danger.ink),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l.leaveWithoutSaving),
        ),
      ],
    ),
  );
  return leave ?? false;
}

/// Wraps a form: system back and the app bar back ask first when [dirty].
class UnsavedGuard extends StatelessWidget {
  const UnsavedGuard({super.key, required this.dirty, required this.child});

  final bool dirty;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await confirmDiscard(context) && context.mounted) Navigator.of(context).pop();
      },
      child: child,
    );
  }
}
