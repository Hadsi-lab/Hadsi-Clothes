import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local_store.dart';
import '../../data/repositories.dart';
import '../auth/auth_service.dart';
import '../auth/cloud_account.dart';
import '../providers.dart';
import 'remote_drive.dart';
import 'sync_engine.dart';

enum SyncPhase { off, idle, syncing, needsReconnect, error }

class SyncStatus {
  const SyncStatus({this.phase = SyncPhase.off, this.lastSynced, this.message});
  final SyncPhase phase;
  final DateTime? lastSynced;
  final String? message;

  SyncStatus copyWith({SyncPhase? phase, DateTime? lastSynced, String? message}) =>
      SyncStatus(phase: phase ?? this.phase, lastSynced: lastSynced ?? this.lastSynced, message: message);
}

/// Keeps the device copy and the cloud copy in step.
///
/// Syncs when the user signs in, when the app starts or comes back to the
/// foreground, a few seconds after any change, and on request.
class SyncService extends Notifier<SyncStatus> {
  static const _key = 'sync';
  static const debounce = Duration(seconds: 4);

  LocalStore get _store => ref.read(localStoreProvider);
  Timer? _timer;
  bool _running = false;
  bool _again = false;

  @override
  SyncStatus build() {
    final sub = _store.changes.listen((_) => _schedule());
    ref.onDispose(() {
      sub.cancel();
      _timer?.cancel();
    });
    ref.listen(authProvider, (prev, next) {
      if (next.isCloud && prev?.provider != next.provider) {
        Future.microtask(sync);
      }
    });

    final auth = ref.read(authProvider);
    final saved = _store.get(Collection.settings, _key);
    final last = DateTime.tryParse(saved?['lastSynced'] as String? ?? '');
    if (!auth.isCloud) return SyncStatus(lastSynced: last);
    Future.microtask(sync);
    return SyncStatus(phase: SyncPhase.idle, lastSynced: last);
  }

  void _schedule() {
    if (!ref.read(authProvider).isCloud) return;
    _timer?.cancel();
    _timer = Timer(debounce, sync);
  }

  /// Runs a sync now. With [interactive], the user may be asked to sign in again
  /// (call it from a button press so browsers allow the popup).
  Future<void> sync({bool interactive = false}) async {
    final auth = ref.read(authProvider);
    if (!auth.isCloud) {
      state = SyncStatus(lastSynced: state.lastSynced);
      return;
    }
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _timer?.cancel();
    state = state.copyWith(phase: SyncPhase.syncing);
    try {
      final notifier = ref.read(authProvider.notifier);
      final CloudAccount? account = interactive ? await notifier.reconnect() : await notifier.account();
      if (account == null) throw const ReauthRequired();
      // Fail fast (and without a popup) if the token can't be had silently.
      await account.accessToken(interactive: interactive);

      final report = await SyncEngine(_store, ref.read(remoteDriveFactoryProvider)(account)).run();
      if (report.localChanged) {
        ref
          ..invalidate(wardrobeProvider)
          ..invalidate(outfitsProvider)
          ..invalidate(shoppingProvider)
          ..invalidate(profileProvider);
      }
      final now = DateTime.now();
      await _store.put(Collection.settings, _key, {'lastSynced': now.toUtc().toIso8601String()});
      state = SyncStatus(phase: SyncPhase.idle, lastSynced: now);
    } on ReauthRequired catch (e) {
      state = state.copyWith(phase: SyncPhase.needsReconnect, message: e.message);
    } on SignInFailed catch (e) {
      state = state.copyWith(phase: SyncPhase.needsReconnect, message: e.message);
    } catch (e) {
      state = state.copyWith(phase: SyncPhase.error, message: 'Sync failed. Your changes are safe on this device. ($e)');
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        _schedule();
      }
    }
  }

  /// Deletes Wearwise's files from the user's cloud folder.
  Future<void> wipeCloud() async {
    final account = await ref.read(authProvider.notifier).account();
    if (account == null) throw const ReauthRequired();
    await SyncEngine(_store, ref.read(remoteDriveFactoryProvider)(account)).wipeRemote();
  }

  /// Forgets the last-sync time (after signing out or clearing data).
  Future<void> reset() async {
    _timer?.cancel();
    await _store.rawDelete(Collection.settings, _key);
    state = const SyncStatus();
  }
}

/// Builds the cloud folder client for an account. Tests override this.
final remoteDriveFactoryProvider = Provider<RemoteDrive Function(CloudAccount)>((ref) => (a) => a.drive());

final syncProvider = NotifierProvider<SyncService, SyncStatus>(SyncService.new);

/// Signs out. For a cloud account, syncs first and then removes that account's
/// data from this device (it stays in the user's cloud storage).
///
/// Returns false, without signing out, if the final sync failed and [force]
/// is false, so the caller can warn that unsynced changes would be lost.
Future<bool> signOutAndClear(WidgetRef ref, {bool force = false}) async {
  final auth = ref.read(authProvider);
  if (auth.isCloud) {
    final sync = ref.read(syncProvider.notifier);
    await sync.sync();
    if (!force && ref.read(syncProvider).phase != SyncPhase.idle) return false;
    await ref.read(localStoreProvider).clearAll();
    ref
      ..invalidate(wardrobeProvider)
      ..invalidate(outfitsProvider)
      ..invalidate(shoppingProvider)
      ..invalidate(profileProvider)
      ..invalidate(outfitRequestProvider);
  }
  await ref.read(syncProvider.notifier).reset();
  await ref.read(authProvider.notifier).signOut();
  return true;
}
