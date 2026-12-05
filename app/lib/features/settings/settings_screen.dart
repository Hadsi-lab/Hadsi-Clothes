import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../data/sample_wardrobe.dart';
import '../../services/auth/auth_service.dart';
import '../../services/providers.dart';
import '../../widgets/common.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: PageBody(
        maxWidth: 720,
        child: ListView(children: [
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(auth.displayName ?? 'Account'),
            subtitle: Text('Signed in with: ${auth.provider.name}'),
          ),
          ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: const Text('Where your data is stored'),
            subtitle: Text(auth.storageLabel),
          ),
          ListTile(
            leading: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Suggestions engine'),
            subtitle: Text(ref.read(aiProvider).name),
          ),
          ListTile(
            leading: const Icon(Icons.storefront_outlined),
            title: const Text('Store data'),
            subtitle: Text(ref.read(storeDirectoryProvider).isDemo ? 'Demo stores' : 'Live'),
          ),
          ListTile(
            leading: const Icon(Icons.checkroom_outlined),
            title: const Text('Load sample wardrobe'),
            subtitle: const Text('Adds 15 example items (no photos) so you can try suggestions'),
            onTap: () async {
              final notifier = ref.read(wardrobeProvider.notifier);
              for (final item in sampleWardrobe()) {
                await notifier.save(item);
              }
              if (context.mounted) showSnack(context, 'Sample wardrobe added');
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () => ref.read(authProvider.notifier).signOut(),
          ),
          ListTile(
            leading: const Icon(Icons.delete_forever_outlined, color: Colors.red),
            title: const Text('Delete all my data on this device'),
            subtitle: const Text('Wardrobe, photos, outfits and shopping list'),
            onTap: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Delete everything?'),
                  content: const Text('This can\'t be undone.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                  ],
                ),
              );
              if (ok != true) return;
              await ref.read(localStoreProvider).clearAll();
              ref
                ..invalidate(wardrobeProvider)
                ..invalidate(outfitsProvider)
                ..invalidate(shoppingProvider)
                ..invalidate(outfitRequestProvider)
                ..invalidate(authProvider);
              if (context.mounted) showSnack(context, 'All data deleted');
            },
          ),
        ]),
      ),
    );
  }
}
