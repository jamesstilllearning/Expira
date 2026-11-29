import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod/riverpod.dart';

import 'package:expira/controllers/inventory_controller.dart';
import 'package:expira/screens/analytics_screen.dart';
import 'package:expira/screens/barcode_scanner_screen.dart';
import 'package:expira/screens/friends_screen.dart';
import 'package:expira/screens/home_screen.dart';
import 'package:expira/screens/inventory_screen.dart';
import 'package:expira/screens/item_form_screen.dart';
import 'package:expira/screens/notification_center_screen.dart';
import 'package:expira/screens/product_review_screen.dart';
import 'package:expira/screens/settings_screen.dart';
import 'package:expira/services/item_storage.dart';

/// Application shell that hosts the stateful navigation shell (the primary
/// tabs) together with the restored bottom navigation bar.
///
/// The shell persists while the user switches between the primary tabs, and
/// each [StatefulShellBranch] keeps its tab's state (scroll position, filters,
/// controllers, ...) alive across switches. Secondary screens are routed
/// outside the shell so they never show a duplicate bottom navigation bar.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: navigationShell.goBranch,
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: '',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: '',
          ),
          NavigationDestination(
            icon: Icon(Icons.analytics_outlined),
            selectedIcon: Icon(Icons.analytics),
            label: '',
          ),
          NavigationDestination(
            icon: Icon(Icons.groups_outlined),
            selectedIcon: Icon(Icons.groups),
            label: '',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_outlined),
            selectedIcon: Icon(Icons.notifications),
            label: '',
          ),
        ],
      ),
    );
  }
}

/// Manual router provider to avoid riverpod_generator analyzer bug with go_router inline builders.
final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                name: 'home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/inventory',
                name: 'inventory',
                builder: (context, state) => const InventoryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/analytics',
                name: 'analytics',
                builder: (context, state) => AnalyticsScreen(
                  controller: InventoryController(ItemStorage()),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/friends',
                name: 'friends',
                builder: (context, state) =>
                    FriendsScreen(onOpenSettings: () => context.go('/settings')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/notifications',
                name: 'notifications',
                builder: (context, state) => NotificationCenterScreen(
                  controller: InventoryController(ItemStorage()),
                ),
              ),
            ],
          ),
        ],
      ),
      // Secondary screens are routed outside the shell so they do not show a
      // duplicate bottom navigation bar (matches the original behaviour where
      // settings, scanning, item forms and product reviews were presented
      // modally on top of the shell).
      GoRoute(
        path: '/settings',
        name: 'settings',
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/scan',
        name: 'scan',
        builder: (context, state) => const BarcodeScannerScreen(),
      ),
      GoRoute(
        path: '/item/new',
        name: 'item-form-new',
        builder: (context, state) => ItemFormScreen(
          controller: InventoryController(ItemStorage()),
        ),
      ),
      GoRoute(
        path: '/item/:id',
        name: 'item-form-edit',
        builder: (context, state) => ItemFormScreen(
          controller: InventoryController(ItemStorage()),
        ),
      ),
      GoRoute(
        path: '/product-review/:barcode',
        name: 'product-review',
        builder: (context, state) {
          final barcode = state.pathParameters['barcode']!;
          return ProductReviewScreen(
            controller: InventoryController(ItemStorage()),
            barcode: barcode,
          );
        },
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Text('Page not found: ${state.uri}'),
      ),
    ),
  );
});
