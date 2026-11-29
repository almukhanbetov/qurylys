import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n.dart';
import '../network/api_exception.dart';
import '../network/error_text.dart';
import '../theme/tokens.dart';

/// Centered icon, title, text and an optional action: the base of every
/// empty, error and "not allowed" state.
class MessageView extends StatelessWidget {
  const MessageView({super.key, required this.icon, required this.title, this.body, this.action, this.compact = false});

  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: Space.xl, vertical: compact ? Space.lg : Space.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(color: Brand.c50, shape: BoxShape.circle),
            child: Icon(icon, size: 30, color: Brand.c700),
          ),
          const SizedBox(height: Space.lg),
          Text(title, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
          if (body != null) ...[
            const SizedBox(height: Space.sm),
            Text(
              body!,
              style: theme.textTheme.bodyMedium?.copyWith(color: Neutral.c600),
              textAlign: TextAlign.center,
            ),
          ],
          if (action != null) ...[const SizedBox(height: Space.xl), action!],
        ],
      ),
    );
    if (compact) return Center(child: content);
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight.isFinite ? c.maxHeight : 0),
          child: Center(child: content),
        ),
      ),
    );
  }
}

class LoadingView extends StatelessWidget {
  const LoadingView({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(label: context.l.loading, child: const CircularProgressIndicator()),
  );
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.title, this.body, this.icon = Icons.inbox_outlined, this.action});

  final String title;
  final String? body;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => MessageView(icon: icon, title: title, body: body, action: action);
}

/// Picks the right state for a failure: no network, session ended, no right,
/// not found, or a generic error. Each offers the way out that fits.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.error, this.onRetry, this.compact = false});

  final Object error;
  final VoidCallback? onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    final failure = error is ApiException ? (error as ApiException).failure : ApiFailure.server;
    final retry = onRetry == null
        ? null
        : FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: Text(l.retry));
    return switch (failure) {
      ApiFailure.offline => MessageView(
        icon: Icons.wifi_off_rounded,
        title: l.offlineTitle,
        body: l.offlineBody,
        action: retry,
        compact: compact,
      ),
      ApiFailure.unauthorized => MessageView(
        icon: Icons.lock_clock_outlined,
        title: l.sessionExpiredTitle,
        body: l.sessionExpiredBody,
        compact: compact,
        action: FilledButton(onPressed: () => context.push('/login'), child: Text(l.signIn)),
      ),
      ApiFailure.forbidden => MessageView(
        icon: Icons.block_outlined,
        title: l.forbiddenTitle,
        body: l.forbiddenBody,
        compact: compact,
      ),
      ApiFailure.notFound => MessageView(
        icon: Icons.search_off_rounded,
        title: l.notFoundTitle,
        body: l.notFoundBody,
        compact: compact,
      ),
      _ => MessageView(
        icon: Icons.error_outline_rounded,
        title: l.errorTitle,
        body: errorText(l, error),
        action: retry,
        compact: compact,
      ),
    };
  }
}

/// Loading / error / data for an [AsyncValue], with an empty state.
class AsyncView<T> extends StatelessWidget {
  const AsyncView({super.key, required this.value, required this.data, this.onRetry, this.isEmpty, this.empty});

  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback? onRetry;
  final bool Function(T data)? isEmpty;
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    return switch (value) {
      AsyncData(:final value) => (isEmpty?.call(value) ?? false) && empty != null ? empty! : data(value),
      AsyncError(:final error) => ErrorView(error: error, onRetry: onRetry),
      _ => const LoadingView(),
    };
  }
}

void showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(errorText(context.l, error))));
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}
