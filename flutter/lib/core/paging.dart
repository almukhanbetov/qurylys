import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Loaded pages of a list plus the state of loading the next one.
class PagedData<T> {
  const PagedData({
    required this.items,
    required this.page,
    required this.totalPages,
    required this.total,
    this.loadingMore = false,
    this.moreError,
  });

  final List<T> items;
  final int page;
  final int totalPages;
  final int total;
  final bool loadingMore;

  /// Failure of the last "load more"; the loaded items stay on screen.
  final Object? moreError;

  bool get hasMore => page < totalPages;

  PagedData<T> copyWith({
    List<T>? items,
    int? page,
    int? totalPages,
    int? total,
    bool? loadingMore,
    Object? Function()? moreError,
  }) => PagedData(
    items: items ?? this.items,
    page: page ?? this.page,
    totalPages: totalPages ?? this.totalPages,
    total: total ?? this.total,
    loadingMore: loadingMore ?? this.loadingMore,
    moreError: moreError != null ? moreError() : this.moreError,
  );
}

typedef PageResult<T> = ({List<T> items, int page, int totalPages, int total});

/// First page as an AsyncValue (loading / error / data), next pages appended.
abstract class PagedNotifier<T> extends Notifier<AsyncValue<PagedData<T>>> {
  Future<PageResult<T>> fetch(int page);

  @override
  AsyncValue<PagedData<T>> build() {
    _loadFirst();
    return const AsyncLoading();
  }

  Future<void> _loadFirst() async {
    try {
      final r = await fetch(1);
      if (!ref.mounted) return;
      state = AsyncData(PagedData(items: r.items, page: r.page, totalPages: r.totalPages, total: r.total));
    } catch (e, st) {
      if (!ref.mounted) return;
      state = AsyncError(e, st);
    }
  }

  /// Pull to refresh keeps the loaded items on screen until the first page
  /// arrives; a retry after an error shows the loading state again.
  Future<void> refresh() async {
    if (state.value == null) state = const AsyncLoading();
    await _loadFirst();
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.loadingMore || !current.hasMore) return;
    state = AsyncData(current.copyWith(loadingMore: true, moreError: () => null));
    try {
      final r = await fetch(current.page + 1);
      if (!ref.mounted) return;
      state = AsyncData(
        current.copyWith(
          items: [...current.items, ...r.items],
          page: r.page,
          totalPages: r.totalPages,
          total: r.total,
          loadingMore: false,
        ),
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(loadingMore: false, moreError: () => e));
    }
  }
}
