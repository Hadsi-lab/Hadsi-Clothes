import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../models/shopping_item.dart';
import '../../services/auth/auth_service.dart';
import '../../widgets/common.dart';
import '../../widgets/sync_widgets.dart';
import '../welcome/welcome_screen.dart';

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  final _ctrl = TextEditingController();

  static const _examples = [
    'Picnic on Saturday afternoon, indoors, 20 degrees, no rain',
    'Wedding next Saturday evening, outdoors, 18°C',
    'Work tomorrow, rain',
    'Run this morning, 12 degrees',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _ask(String text) {
    if (text.trim().isEmpty) return;
    context.go('/create?q=${Uri.encodeQueryComponent(text.trim())}');
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final items = ref.watch(wardrobeProvider);
    final saved = ref.watch(outfitsProvider).where((o) => o.saved).toList();
    final toBuy = ref.watch(shoppingProvider).where((s) => s.status == ShoppingStatus.toBuy).length;
    final t = Theme.of(context).textTheme;
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Wearwise'),
        actions: [
          const SyncIndicator(),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 800,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SyncBanner(),
            ProfileReminder(ready: ref.watch(profileProvider).readyForTryOn),
            Text('$greeting${auth.displayName == null || auth.displayName == 'Guest' ? '' : ', ${auth.displayName}'}',
                style: t.headlineSmall),
            const SizedBox(height: 16),
            TextField(
              controller: _ctrl,
              textInputAction: TextInputAction.search,
              onSubmitted: _ask,
              decoration: InputDecoration(
                hintText: 'What are you dressing for?',
                prefixIcon: const Icon(Icons.auto_awesome),
                suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward), onPressed: () => _ask(_ctrl.text)),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final e in _examples) ActionChip(label: Text(e), onPressed: () => _ask(e))],
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                _Stat(label: 'Items', value: '${items.length}', onTap: () => context.go('/wardrobe')),
                _Stat(label: 'Saved outfits', value: '${saved.length}', onTap: () => context.go('/outfits')),
                _Stat(label: 'To buy', value: '$toBuy', onTap: () => context.go('/shop')),
              ],
            ),
            const SizedBox(height: 24),
            if (items.isEmpty)
              EmptyState(
                icon: Icons.add_a_photo_outlined,
                title: 'Start by adding your clothes',
                message: 'Photograph a few tops, bottoms and shoes and Wearwise can start suggesting outfits.',
                action: FilledButton(onPressed: () => context.go('/wardrobe/add'), child: const Text('Add an item')),
              )
            else if (saved.isNotEmpty) ...[
              Text('Recently saved', style: t.titleMedium),
              const SizedBox(height: 8),
              for (final o in saved.take(3))
                ListTile(
                  leading: const Icon(Icons.bookmark),
                  title: Text(o.title),
                  subtitle: Text('${o.items.length} pieces${o.rating == null ? '' : ' · ${o.rating}★'}'),
                  onTap: () => context.go('/outfits/${o.id}'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.onTap});
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Card(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Text(value, style: Theme.of(context).textTheme.headlineSmall),
                Text(label, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
          ),
        ),
      );
}
