import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/state_views.dart';
import '../data/account_models.dart';
import '../data/session_controller.dart';

/// Shows [builder] only to a signed-in user; otherwise the "sign in" or
/// "session ended" state. The server enforces the same with 401.
class SignedIn extends ConsumerWidget {
  const SignedIn({super.key, required this.title, required this.builder});

  final String title;
  final Widget Function(BuildContext context, Me me) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return switch (session) {
      AsyncData(value: final me?) => builder(context, me),
      AsyncData() => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ErrorView(error: ApiException(ApiFailure.unauthorized)),
      ),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ErrorView(error: error, onRetry: () => ref.invalidate(sessionProvider)),
      ),
      _ => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const LoadingView(),
      ),
    };
  }
}

/// Company screens need an active company; without one, ask to choose it.
class WithCompany extends StatelessWidget {
  const WithCompany({
    super.key,
    required this.title,
    required this.builder,
    this.supplierOnly = false,
    this.ownerOnly = false,
  });

  final String title;
  final bool supplierOnly;
  final bool ownerOnly;
  final Widget Function(BuildContext context, Me me, Membership company) builder;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return SignedIn(
      title: title,
      builder: (context, me) {
        final company = me.activeCompany;
        Widget? blocked;
        if (company == null) {
          blocked = MessageView(
            icon: Icons.apartment_outlined,
            title: l.chooseCompany,
            body: l.chooseCompanyBody,
            action: FilledButton(onPressed: () => context.go('/account'), child: Text(l.toCabinet)),
          );
        } else if ((supplierOnly && !company.isSupplier) || (ownerOnly && !company.isOwner)) {
          blocked = MessageView(icon: Icons.block_outlined, title: l.forbiddenTitle, body: l.forbiddenBody);
        }
        if (blocked != null) {
          return Scaffold(
            appBar: AppBar(title: Text(title)),
            body: blocked,
          );
        }
        return builder(context, me, company!);
      },
    );
  }
}
