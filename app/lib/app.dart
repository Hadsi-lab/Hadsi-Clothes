import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'features/auth/sign_in_screen.dart';
import 'features/create/create_screen.dart';
import 'features/outfits/outfits_screen.dart';
import 'features/profile/profile_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/shop/shop_screen.dart';
import 'features/today/today_screen.dart';
import 'features/try_on/try_on_screen.dart';
import 'features/wardrobe/item_detail_screen.dart';
import 'features/welcome/welcome_screen.dart';
import 'features/wardrobe/item_edit_screen.dart';
import 'features/wardrobe/product_import_screen.dart';
import 'features/wardrobe/wardrobe_screen.dart';
import 'models/catalog.dart';
import 'models/outfit.dart';
import 'data/repositories.dart';
import 'services/auth/auth_service.dart';
import 'services/onboarding.dart';
import 'services/sync/sync_service.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final authChanges = ValueNotifier(ref.read(authProvider));
  ref.listen(authProvider, (_, next) => authChanges.value = next);
  ref.onDispose(authChanges.dispose);
  final welcomed = ValueNotifier(ref.read(onboardingProvider).welcomed);
  ref.listen(onboardingProvider, (_, next) => welcomed.value = next.welcomed);
  ref.onDispose(welcomed.dispose);

  return GoRouter(
    initialLocation: '/today',
    refreshListenable: Listenable.merge([authChanges, welcomed]),
    redirect: (context, state) {
      final signedIn = authChanges.value.signedIn;
      final at = state.matchedLocation;
      if (!signedIn) return at == '/signin' ? null : '/signin';
      // New here: offer to set up the profile first (unless it already is, e.g. synced from another device).
      final needsWelcome = !welcomed.value && !ref.read(profileProvider).readyForTryOn;
      if (needsWelcome && at != '/welcome') return '/welcome';
      if (at == '/signin' || (at == '/welcome' && !needsWelcome)) return '/today';
      return null;
    },
    routes: [
      GoRoute(path: '/signin', builder: (_, _) => const SignInScreen()),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
      GoRoute(
        path: '/try-on',
        builder: (_, s) => TryOnScreen(outfit: s.extra! as Outfit, makeNow: s.uri.queryParameters['make'] == '1'),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(path: '/today', builder: (_, _) => const TodayScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/wardrobe',
              builder: (_, _) => const WardrobeScreen(),
              routes: [
                GoRoute(
                  path: 'import',
                  builder: (_, s) => ProductImportScreen(initialUrl: s.uri.queryParameters['url']),
                ),
                GoRoute(
                  path: 'add',
                  builder: (_, s) => ItemEditScreen(
                    key: ValueKey(s.uri.toString()),
                    prefillName: s.uri.queryParameters['name'],
                    prefillCategory: s.uri.queryParameters['category'] == null
                        ? null
                        : ItemCategory.fromName(s.uri.queryParameters['category']!),
                    prefillColour: s.uri.queryParameters['colour'],
                  ),
                ),
                GoRoute(
                  path: 'item/:id',
                  builder: (_, s) => ItemDetailScreen(itemId: s.pathParameters['id']!),
                  routes: [
                    GoRoute(path: 'edit', builder: (_, s) => ItemEditScreen(itemId: s.pathParameters['id'])),
                  ],
                ),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/create',
              builder: (_, s) => CreateScreen(
                key: ValueKey(s.uri.toString()),
                initialQuery: s.uri.queryParameters['q'],
                withItemId: s.uri.queryParameters['with'],
              ),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/outfits',
              builder: (_, _) => const OutfitsScreen(),
              routes: [
                GoRoute(path: ':id', builder: (_, s) => OutfitDetailScreen(outfitId: s.pathParameters['id']!)),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/shop',
              builder: (_, s) => ShopScreen(
                key: ValueKey(s.uri.toString()),
                initialTab: s.uri.queryParameters['tab'] == 'nearby' ? 1 : 0,
                initialQuery: s.uri.queryParameters['q'],
              ),
            ),
          ]),
        ],
      ),
    ],
  );
});

class WearwiseApp extends ConsumerWidget {
  const WearwiseApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const seed = Color(0xFF3E5C76);
    return MaterialApp.router(
      title: 'Wearwise',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed)),
      darkTheme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark)),
      routerConfig: ref.watch(routerProvider),
    );
  }
}

/// Bottom navigation on phones, side rail on wide screens.
/// Also starts syncing, and syncs again when the app returns to the foreground.
class _Shell extends ConsumerStatefulWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> {
  late final AppLifecycleListener _lifecycle;

  StatefulNavigationShell get shell => widget.shell;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => ref.read(syncProvider.notifier).sync());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  static const _destinations = [
    (Icons.wb_sunny_outlined, Icons.wb_sunny, 'Today'),
    (Icons.checkroom_outlined, Icons.checkroom, 'Wardrobe'),
    (Icons.add_circle_outline, Icons.add_circle, 'Create'),
    (Icons.bookmark_border, Icons.bookmark, 'Outfits'),
    (Icons.shopping_bag_outlined, Icons.shopping_bag, 'Shop'),
  ];

  void _go(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);

  @override
  Widget build(BuildContext context) {
    ref.watch(syncProvider);
    final wide = MediaQuery.sizeOf(context).width >= 800;
    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: _go,
            labelType: NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Icon(Icons.checkroom, color: Theme.of(context).colorScheme.primary, size: 32),
            ),
            destinations: [
              for (final d in _destinations)
                NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: shell),
        ]),
      );
    }
    return Scaffold(
      body: shell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: _go,
        destinations: [
          for (final d in _destinations)
            NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
        ],
      ),
    );
  }
}
