import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/repositories.dart';
import '../../data/sample_wardrobe.dart';
import '../../services/auth/auth_service.dart';
import '../../services/providers.dart';
import '../../services/sync/sync_service.dart';
import '../../widgets/common.dart';
import '../../widgets/sync_widgets.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
          ],
        ),
      ) ??
      false;

  Future<void> _connect(BuildContext context, Future<void> Function() signIn) async {
    try {
      await signIn();
      if (context.mounted) showSnack(context, 'Connected. Uploading your wardrobe…');
    } catch (e) {
      if (context.mounted) showSnack(context, e.toString());
    }
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final auth = ref.read(authProvider);
    if (auth.isCloud &&
        !await _confirm(
          context,
          'Sign out?',
          'Your wardrobe stays in ${auth.storageLabel} and is removed from this device. '
              'Sign in again to get it back.',
          'Sign out',
        )) {
      return;
    }
    if (await signOutAndClear(ref)) return;
    if (!context.mounted) return;
    final force = await _confirm(
      context,
      'Couldn\'t sync',
      'Some recent changes haven\'t reached ${auth.storageLabel}. Signing out now will lose them.',
      'Sign out anyway',
    );
    if (force) await signOutAndClear(ref, force: true);
  }

  Future<void> _deleteAll(BuildContext context, WidgetRef ref, {required bool cloudToo}) async {
    final auth = ref.read(authProvider);
    final ok = await _confirm(
      context,
      cloudToo ? 'Delete everything?' : 'Delete data on this device?',
      cloudToo
          ? 'Deletes your wardrobe, photos, outfits and shopping list from this device and from '
              '${auth.storageLabel}, then signs you out. This can\'t be undone.'
          : 'Deletes your wardrobe, photos, outfits and shopping list from this device. This can\'t be undone.',
      'Delete',
    );
    if (!ok) return;
    try {
      if (cloudToo) await ref.read(syncProvider.notifier).wipeCloud();
      await ref.read(localStoreProvider).clearAll();
      ref
        ..invalidate(wardrobeProvider)
        ..invalidate(outfitsProvider)
        ..invalidate(shoppingProvider)
        ..invalidate(profileProvider)
        ..invalidate(outfitRequestProvider);
      await ref.read(syncProvider.notifier).reset();
      await ref.read(authProvider.notifier).signOut();
      if (context.mounted) showSnack(context, 'All data deleted');
    } catch (e) {
      if (context.mounted) showSnack(context, 'Couldn\'t delete from ${auth.storageLabel}: $e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final sync = ref.watch(syncProvider);
    final t = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: PageBody(
        maxWidth: 720,
        child: ListView(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text('Account', style: t.titleSmall),
          ),
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: Text(auth.displayName ?? auth.email ?? 'Account'),
            subtitle: Text([auth.providerLabel, if (auth.email != null) auth.email!].join(' · ')),
          ),
          ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: Text(auth.isCloud ? 'Stored in ${auth.storageLabel}' : 'Stored on this device only'),
            subtitle: auth.isCloud ? Text(syncStatusText(sync, auth)) : null,
            trailing: auth.isCloud
                ? TextButton(
                    onPressed: sync.phase == SyncPhase.syncing
                        ? null
                        : () => ref
                            .read(syncProvider.notifier)
                            .sync(interactive: sync.phase == SyncPhase.needsReconnect),
                    child: Text(sync.phase == SyncPhase.needsReconnect ? 'Reconnect' : 'Sync now'),
                  )
                : null,
          ),
          if (!auth.isCloud) ...[
            const ListTile(
              leading: Icon(Icons.backup_outlined),
              title: Text('Back up and sync'),
              subtitle: Text('Sign in to keep your wardrobe in your own cloud storage and use it on other devices. '
                  'Everything on this device is uploaded.'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton.tonal(
                  onPressed: () => _connect(context, ref.read(authProvider.notifier).signInWithGoogle),
                  child: const Text('Google Drive'),
                ),
                FilledButton.tonal(
                  onPressed: () => _connect(context, ref.read(authProvider.notifier).signInWithMicrosoft),
                  child: const Text('OneDrive'),
                ),
              ]),
            ),
          ],
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () => _signOut(context, ref),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('App', style: t.titleSmall),
          ),
          ListTile(
            leading: const Icon(Icons.accessibility_new),
            title: const Text('Your style and photos'),
            subtitle: const Text('Clothes to suggest, and photos to show outfits on you'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/profile'),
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
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('Your data', style: t.titleSmall),
          ),
          if (auth.isCloud)
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined, color: Colors.red),
              title: Text('Delete all my data, including from ${auth.storageLabel}'),
              subtitle: const Text('Wardrobe, photos, outfits and shopping list'),
              onTap: () => _deleteAll(context, ref, cloudToo: true),
            )
          else
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined, color: Colors.red),
              title: const Text('Delete all my data on this device'),
              subtitle: const Text('Wardrobe, photos, outfits and shopping list'),
              onTap: () => _deleteAll(context, ref, cloudToo: false),
            ),
        ]),
      ),
    );
  }
}
