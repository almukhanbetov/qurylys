import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/account/data/session_controller.dart';
import '../../features/account/ui/cabinet_screen.dart';
import '../../features/account/ui/company_screens.dart';
import '../../features/account/ui/profile_screens.dart';
import '../../features/auth/auth_screens.dart';
import '../../features/brands/brands_screens.dart';
import '../../features/cart/cart_screen.dart';
import '../../features/catalog/data/catalog_models.dart';
import '../../features/catalog/ui/catalog_screen.dart';
import '../../features/catalog/ui/product_detail_screen.dart';
import '../../features/catalog/ui/product_list_screen.dart';
import '../../features/catalog_requests/ui/request_screens.dart';
import '../../features/home/home_screen.dart';
import '../../features/seller_offers/ui/offer_screens.dart';
import '../../features/suppliers/suppliers_screens.dart';
import '../l10n.dart';
import '../network/auth_trace.dart';

final _rootKey = GlobalKey<NavigatorState>();

int? _id(GoRouterState s, [String name = 'id']) => int.tryParse(s.pathParameters[name] ?? '');

String? _gtinParam(GoRouterState s) {
  final g = s.uri.queryParameters['gtin'] ?? '';
  return RegExp(r'^\d{8,14}$').hasMatch(g) ? g : null;
}

Widget _badId(BuildContext context) => Scaffold(
  appBar: AppBar(),
  body: Center(child: Text(context.l.notFoundTitle)),
);

ProductSort _sort(String? v) => ProductSort.values.firstWhere((s) => s.api == v, orElse: () => ProductSort.newest);

final routerProvider = Provider<GoRouter>((ref) {
  // Auth screens are pointless once signed in; send the user to the cabinet.
  final signedIn = ValueNotifier<bool>(ref.read(sessionProvider).value != null);
  ref.listen(sessionProvider, (_, next) {
    authTrace(
      'session state: ${next.isLoading ? 'loading ' : ''}${next.hasError ? 'error ${next.error.runtimeType} ' : ''}'
      '${next.value == null ? 'guest' : 'signed in'}',
    );
    signedIn.value = next.value != null;
  });
  ref.onDispose(signedIn.dispose);

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: '/home',
    refreshListenable: signedIn,
    redirect: (context, state) {
      const authPaths = {'/login', '/register', '/forgot'};
      if (signedIn.value && authPaths.contains(state.matchedLocation)) return '/account';
      return null;
    },
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => MainShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/home', builder: (_, _) => const HomeScreen())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/catalog',
                builder: (_, _) => const CatalogScreen(),
                routes: [
                  GoRoute(
                    path: 'category/:slug',
                    builder: (_, s) => CategoryScreen(slug: s.pathParameters['slug']!),
                  ),
                  GoRoute(
                    path: 'products',
                    builder: (_, s) {
                      final q = s.uri.queryParameters;
                      return ProductListScreen(
                        key: ValueKey(s.uri.toString()),
                        autofocus: q['focus'] == '1',
                        initial: ProductQuery(
                          q: q['q'] ?? '',
                          category: q['category'],
                          brandId: int.tryParse(q['brand'] ?? ''),
                          sort: _sort(q['sort']),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/cart', builder: (_, _) => const CartScreen())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/account',
                builder: (_, _) => const CabinetScreen(),
                routes: [
                  GoRoute(path: 'profile', builder: (_, _) => const ProfileScreen()),
                  GoRoute(path: 'sessions', builder: (_, _) => const SessionsScreen()),
                  GoRoute(path: 'invitations', builder: (_, _) => const InvitationsScreen()),
                  GoRoute(
                    path: 'company',
                    builder: (_, _) => const CompanyScreen(),
                    routes: [
                      GoRoute(path: 'edit', builder: (_, _) => const CompanyFormScreen(edit: true)),
                      GoRoute(path: 'new', builder: (_, _) => const CompanyFormScreen(edit: false)),
                    ],
                  ),
                  GoRoute(path: 'members', builder: (_, _) => const MembersScreen()),
                  GoRoute(path: 'verification', builder: (_, _) => const VerificationScreen()),
                  GoRoute(
                    path: 'offers',
                    builder: (_, _) => const OffersScreen(),
                    routes: [
                      GoRoute(path: 'new', builder: (_, _) => const OfferFormScreen()),
                      GoRoute(
                        path: ':id',
                        builder: (c, s) => _id(s) == null ? _badId(c) : OfferDetailScreen(id: _id(s)!),
                        routes: [
                          GoRoute(
                            path: 'edit',
                            builder: (c, s) => _id(s) == null ? _badId(c) : OfferFormScreen(offerId: _id(s)),
                          ),
                        ],
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'requests',
                    builder: (_, _) => const RequestsScreen(),
                    routes: [
                      GoRoute(
                        path: 'new',
                        // «Добавить товар» carries over a GTIN that found no card.
                        builder: (_, s) => RequestFormScreen(gtin: _gtinParam(s)),
                      ),
                      GoRoute(
                        path: ':id',
                        builder: (c, s) => _id(s) == null ? _badId(c) : RequestDetailScreen(id: _id(s)!),
                        routes: [
                          GoRoute(
                            path: 'edit',
                            builder: (c, s) => _id(s) == null ? _badId(c) : RequestFormScreen(id: _id(s)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/product/:id',
        builder: (c, s) => _id(s) == null ? _badId(c) : ProductDetailScreen(id: _id(s)!),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: '/brands', builder: (_, _) => const BrandsScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/brands/:id',
        builder: (c, s) => _id(s) == null ? _badId(c) : BrandScreen(id: _id(s)!),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: '/suppliers', builder: (_, _) => const SuppliersScreen()),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/suppliers/:id',
        builder: (c, s) => _id(s) == null ? _badId(c) : SupplierScreen(id: _id(s)!),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/suppliers/:id/products',
        builder: (c, s) => _id(s) == null ? _badId(c) : SupplierProductsScreen(id: _id(s)!),
      ),
      GoRoute(
        parentNavigatorKey: _rootKey,
        path: '/login',
        builder: (_, s) => LoginScreen(from: s.uri.queryParameters['from']),
      ),
      GoRoute(parentNavigatorKey: _rootKey, path: '/register', builder: (_, _) => const RegisterScreen()),
      GoRoute(parentNavigatorKey: _rootKey, path: '/forgot', builder: (_, _) => const ForgotScreen()),
    ],
    errorBuilder: (context, state) => _badId(context),
  );
});

/// Bottom navigation: Home, Catalogue, Cart, Cabinet.
class MainShell extends StatelessWidget {
  const MainShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    final l = context.l;
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home_rounded),
            label: l.home,
          ),
          NavigationDestination(
            icon: const Icon(Icons.grid_view_outlined),
            selectedIcon: const Icon(Icons.grid_view_rounded),
            label: l.catalog,
          ),
          NavigationDestination(
            icon: const Icon(Icons.shopping_cart_outlined),
            selectedIcon: const Icon(Icons.shopping_cart),
            label: l.cart,
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline_rounded),
            selectedIcon: const Icon(Icons.person_rounded),
            label: l.cabinet,
          ),
        ],
      ),
    );
  }
}
