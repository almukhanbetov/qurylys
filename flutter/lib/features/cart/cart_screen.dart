import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/state_views.dart';

/// The cart tab exists because it is part of the app's navigation, but the
/// backend has no cart or order yet (stage 4). Nothing here pretends to work:
/// no local cart, no checkout.
class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Scaffold(
      appBar: AppBar(title: Text(l.cart)),
      body: ListView(
        padding: const EdgeInsets.all(Space.page),
        children: [
          MessageView(compact: true, icon: Icons.shopping_cart_outlined, title: l.cartSoonTitle, body: l.cartSoonBody),
          SoonNote(text: l.cartSoonRules),
          const SizedBox(height: Space.xl),
          FilledButton(onPressed: () => context.go('/catalog'), child: Text(l.toCatalog)),
        ],
      ),
    );
  }
}
