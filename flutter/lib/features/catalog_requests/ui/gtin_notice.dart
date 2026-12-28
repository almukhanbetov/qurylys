import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/labels.dart';
import '../../../core/theme/tokens.dart';
import '../data/catalog_request_models.dart';
import '../data/catalog_request_repository.dart';

/// A warning in the existing gold style of the cabinet.
class WarnNote extends StatelessWidget {
  const WarnNote({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(Space.md),
    decoration: BoxDecoration(color: Gold.c100, borderRadius: BorderRadius.circular(Radii.lg)),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: Color(0xFF4A3205)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    ),
  );
}

/// Where a whole GTIN already is (K2A.2), asked as soon as it is typed. The
/// server checks again on saving and on submission. `self`: the request being
/// edited is not a duplicate of itself.
class GtinNotice extends ConsumerWidget {
  const GtinNotice({super.key, required this.raw, this.self, this.onOpenRequest});

  final String raw;
  final int? self;

  /// Opens the company's other request; by default pushes its screen.
  final void Function(int id)? onOpenRequest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gtin = gtinOf(raw);
    if (gtin == null) return const SizedBox.shrink();
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final check = ref.watch(gtinCheckProvider(gtin)).value;
    if (check == null) return const SizedBox.shrink();
    final own = check.requestId != null && check.requestId != self ? check.requestId : null;
    if (check.cardId == null && own == null) {
      return Text(l.gtinFree, style: t.bodySmall?.copyWith(color: Neutral.c600));
    }
    return Semantics(
      liveRegion: true,
      child: WarnNote(
        children: [
          if (check.cardId != null)
            Text(
              check.cardUsable || check.cardHasOffer
                  ? l.gtinCardFound(check.cardNo, pick(context.locale, check.cardNameKk, check.cardNameRu))
                  : l.gtinCardHidden(check.cardNo),
              style: t.bodyMedium?.copyWith(color: const Color(0xFF4A3205)),
            ),
          if (own != null) ...[
            if (check.cardId != null) const SizedBox(height: Space.sm),
            Text(
              l.gtinOwnRequest(own, requestStatusLabel(l, check.requestStatus)),
              style: t.bodyMedium?.copyWith(color: const Color(0xFF4A3205)),
            ),
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, foregroundColor: Gold.goldInk),
              onPressed: () => onOpenRequest != null ? onOpenRequest!(own) : context.push('/account/requests/$own'),
              child: Text(l.openRequest),
            ),
          ],
        ],
      ),
    );
  }
}
