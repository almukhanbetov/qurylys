import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/app_providers.dart';
import '../../../core/l10n.dart';
import '../../../core/labels.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/common.dart';
import '../../../core/widgets/ui.dart';
import '../data/catalog_models.dart';

/// Product tile of the two-column grid: the main photo (or a neutral
/// placeholder), name, catalogue article, the lowest real retail
/// price per unit and the number of offers; a demo price only apart. Nothing is shown that the API does not
/// return: no ratings, discounts or "buy" buttons.
class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product});

  final ProductListItem product;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final t = Theme.of(context).textTheme;
    final name = pick(context.locale, product.nameKk, product.nameRu);
    final price = product.minPrice;
    final unit = unitLabel(l, product.unit);

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodyMedium?.copyWith(height: 1.3)),
        const SizedBox(height: 2),
        Text(
          product.catalogNo,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.bodySmall?.copyWith(color: Neutral.c500),
        ),
      ],
    );

    final priceBlock = price != null
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.fromPrice,
                style: t.labelSmall?.copyWith(color: Neutral.c500, fontWeight: FontWeight.w500),
              ),
              Text(
                '${price.format()} / $unit',
                maxLines: 2,
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: Neutral.c900, height: 1.2),
              ),
              if (product.offerCount > 0)
                Text(
                  l.offerCount(product.offerCount),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySmall?.copyWith(color: Brand.c700),
                ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.noPublicPrice, style: t.bodySmall?.copyWith(color: Neutral.c500)),
              // Demo price apart and labelled: never a real "from" price (R7).
              if (product.demoMinPrice != null)
                Text(
                  l.demoPriceShort(product.demoMinPrice!.format()),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySmall?.copyWith(color: Gold.goldInk, fontWeight: FontWeight.w600),
                ),
            ],
          );

    return Semantics(
      container: true,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Radii.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push('/product/${product.id}'),
          child: Padding(
            padding: const EdgeInsets.all(Space.sm),
            // In a fixed-height grid tile the text area flexes; in a one-column
            // list (very large text) the tile takes its natural height.
            child: LayoutBuilder(
              builder: (context, box) {
                final fixed = box.hasBoundedHeight;
                final image = Stack(
                  children: [
                    Positioned.fill(
                      child: ProductImage(categorySlug: product.category.slug, imageId: product.imageId),
                    ),
                    if (product.isDemo) const Positioned(left: 6, top: 6, child: DemoBadge()),
                  ],
                );
                return Column(
                  mainAxisSize: fixed ? MainAxisSize.max : MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(aspectRatio: fixed ? 4 / 3 : 16 / 9, child: image),
                    const SizedBox(height: Space.sm),
                    if (fixed)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // The name is clipped when very large text leaves too
                            // little room; the price always stays visible.
                            Flexible(
                              child: SingleChildScrollView(
                                physics: const NeverScrollableScrollPhysics(),
                                child: details,
                              ),
                            ),
                            const SizedBox(height: Space.xs),
                            priceBlock,
                          ],
                        ),
                      )
                    else ...[
                      details,
                      const SizedBox(height: Space.sm),
                      priceBlock,
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Columns for the product grid: two on phones (also with enlarged system
/// text), one only with very large text, more on tablets.
int productColumns(BuildContext context, double width) {
  final scale = MediaQuery.textScalerOf(context).scale(1);
  // Very large text or a very narrow screen: one tile per row. Otherwise at
  // least two; the tile grows in height with the text (productTileExtent).
  if (scale > 1.6 || width < 300) return 1;
  return (width / 160).floor().clamp(2, 4);
}

/// Tile height: the 4:3 image plus room for two lines of name, the article and
/// the price at the current text size.
double productTileExtent(BuildContext context, [double tileWidth = 172]) {
  final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
  final image = (tileWidth - Space.sm * 2) * 3 / 4;
  return image + Space.sm * 3 + 136 * scale;
}
