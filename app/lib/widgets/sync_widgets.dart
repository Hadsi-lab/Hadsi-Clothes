import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../services/auth/auth_service.dart';
import '../services/sync/sync_service.dart';

String syncStatusText(SyncStatus s, AuthState auth) {
  if (!auth.isCloud) return 'Stored on this device only';
  return switch (s.phase) {
    SyncPhase.syncing => 'Syncing with ${auth.storageLabel}…',
    SyncPhase.needsReconnect => s.message ?? 'Reconnect to keep syncing',
    SyncPhase.error => s.message ?? 'Sync failed',
    _ => s.lastSynced == null ? 'Not synced yet' : 'Synced ${_ago(s.lastSynced!)}',
  };
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

/// Shown when syncing needs the user: expired sign-in or repeated errors.
class SyncBanner extends ConsumerWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncProvider);
    final auth = ref.watch(authProvider);
    if (!auth.isCloud || (s.phase != SyncPhase.needsReconnect && s.phase != SyncPhase.error)) {
      return const SizedBox.shrink();
    }
    final reconnect = s.phase == SyncPhase.needsReconnect;
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: ListTile(
        leading: Icon(reconnect ? Icons.cloud_off : Icons.sync_problem),
        title: Text(reconnect ? 'Reconnect ${auth.storageLabel}' : 'Sync problem'),
        subtitle: Text(syncStatusText(s, auth), maxLines: 3, overflow: TextOverflow.ellipsis),
        trailing: FilledButton(
          onPressed: () => ref.read(syncProvider.notifier).sync(interactive: reconnect),
          child: Text(reconnect ? 'Reconnect' : 'Retry'),
        ),
      ),
    );
  }
}

/// Small status icon for app bars.
class SyncIndicator extends ConsumerWidget {
  const SyncIndicator({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncProvider);
    final auth = ref.watch(authProvider);
    if (!auth.isCloud) return const SizedBox.shrink();
    final icon = switch (s.phase) {
      SyncPhase.syncing => Icons.cloud_sync_outlined,
      SyncPhase.needsReconnect || SyncPhase.error => Icons.cloud_off_outlined,
      _ => Icons.cloud_done_outlined,
    };
    return IconButton(
      tooltip: syncStatusText(s, auth),
      icon: Icon(icon),
      onPressed: () => ref.read(syncProvider.notifier).sync(interactive: s.phase == SyncPhase.needsReconnect),
    );
  }
}
