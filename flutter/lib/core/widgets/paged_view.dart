import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/catalog/ui/product_card.dart';
import '../l10n.dart';
import '../network/error_text.dart';
import '../paging.dart';
import '../theme/tokens.dart';
import 'state_views.dart';
import 'ui.dart';

/// A paged list or grid with skeleton, empty, error and "load more" states.
/// The next page is requested when the end comes into view. It is always
/// scrollable, so pull-to-refresh works in every state.
class PagedView<T> extends StatelessWidget {
  const PagedView({
    super.key,
    required this.state,
    required this.itemBuilder,
    required this.onRetry,
    required this.onLoadMore,
    required this.empty,
    this.grid = false,
    this.header,
    this.storageKey,
    this.separator = Space.sm,
  });

  final AsyncValue<PagedData<T>> state;
  final Widget Function(BuildContext, T) itemBuilder;
  final VoidCallback onRetry;
  final VoidCallback onLoadMore;
  final Widget empty;
  final bool grid;
  final Widget? header;

  /// Keeps the scroll offset when the screen is rebuilt or revisited.
  final PageStorageKey<String>? storageKey;
  final double separator;

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      AsyncData(:final value) => value.items.isEmpty ? empty : _list(context, value),
      AsyncError(:final error) => ErrorView(error: error, onRetry: onRetry),
      _ => _skeleton(context),
    };
  }

  Widget _skeleton(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth - Space.page * 2;
        final columns = grid ? productColumns(context, width) : 1;
        return CustomScrollView(
          physics: const NeverScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(Space.page, Space.sm, Space.page, 0),
              sliver: grid && columns > 1
                  ? SliverGrid(
                      gridDelegate: _gridDelegate(context, width, columns),
                      delegate: SliverChildBuilderDelegate((_, _) => const ProductTileSkeleton(), childCount: 6),
                    )
                  : SliverList.separated(
                      itemCount: 6,
                      separatorBuilder: (_, _) => SizedBox(height: separator),
                      itemBuilder: (_, _) => grid
                          ? const SizedBox(height: 150, child: ProductTileSkeleton())
                          : const Material(
                              color: Colors.white,
                              borderRadius: BorderRadius.all(Radius.circular(Radii.lg)),
                              child: RowSkeleton(),
                            ),
                    ),
            ),
          ],
        );
      },
    );
  }

  SliverGridDelegate _gridDelegate(BuildContext context, double width, int columns) {
    final tile = (width - Space.gap * (columns - 1)) / columns;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisSpacing: Space.gap,
      crossAxisSpacing: Space.gap,
      mainAxisExtent: productTileExtent(context, tile),
    );
  }

  Widget _list(BuildContext context, PagedData<T> data) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.extentAfter < 600 && data.hasMore && !data.loadingMore && data.moreError == null) onLoadMore();
        return false;
      },
      child: LayoutBuilder(
        builder: (context, c) {
          final width = c.maxWidth - Space.page * 2;
          final columns = grid ? productColumns(context, width) : 1;
          return CustomScrollView(
            key: storageKey,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (header != null) SliverToBoxAdapter(child: header),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Space.page),
                sliver: grid && columns > 1
                    ? SliverGrid(
                        gridDelegate: _gridDelegate(context, width, columns),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) => itemBuilder(context, data.items[i]),
                          childCount: data.items.length,
                        ),
                      )
                    : SliverList.separated(
                        itemCount: data.items.length,
                        separatorBuilder: (_, _) => SizedBox(height: separator),
                        itemBuilder: (context, i) => itemBuilder(context, data.items[i]),
                      ),
              ),
              SliverToBoxAdapter(child: _footer(context, data)),
            ],
          );
        },
      ),
    );
  }

  Widget _footer(BuildContext context, PagedData<T> data) {
    final l = context.l;
    if (data.loadingMore) {
      return const Padding(
        padding: EdgeInsets.all(Space.xl),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (data.moreError != null) {
      return Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          children: [
            Text(errorText(l, data.moreError!), textAlign: TextAlign.center),
            const SizedBox(height: Space.sm),
            OutlinedButton.icon(onPressed: onLoadMore, icon: const Icon(Icons.refresh), label: Text(l.retry)),
          ],
        ),
      );
    }
    return const SizedBox(height: Space.xxl);
  }
}
