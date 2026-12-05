import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wearwise/data/local_store.dart';
import 'package:wearwise/data/repositories.dart';
import 'package:wearwise/models/catalog.dart';
import 'package:wearwise/models/wardrobe_item.dart';
import 'package:wearwise/services/auth/auth_service.dart';
import 'package:wearwise/services/auth/cloud_account.dart';
import 'package:wearwise/services/auth/microsoft_account.dart';
import 'package:wearwise/services/sync/remote_drive.dart';
import 'package:wearwise/services/sync/sync_engine.dart';
import 'package:wearwise/services/sync/sync_service.dart';

class FakeAccount implements CloudAccount {
  FakeAccount(this.drive_);
  final MemoryDrive drive_;
  bool expired = false;
  bool signedOut = false;

  @override
  String get email => 'sam@example.com';
  @override
  String? get displayName => 'Sam';

  @override
  Future<String> accessToken({bool forceRefresh = false, bool interactive = false}) async {
    if (expired && !interactive) throw const ReauthRequired('Reconnect Google Drive to keep syncing.');
    expired = false;
    return 'token';
  }

  @override
  RemoteDrive drive() => drive_;

  @override
  Future<void> signOut() async => signedOut = true;
}

class FakeBackend implements AccountBackend {
  FakeBackend(this.account);
  final FakeAccount account;
  bool restorable = true;

  @override
  bool configured(AuthProvider p) => true;

  @override
  Future<CloudAccount> signIn(AuthProvider p) async => account;

  @override
  Future<CloudAccount?> restore(AuthProvider p, {required String email, String? displayName}) async =>
      restorable ? account : null;
}

class MemoryVault implements TokenVault {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? token) async => value = token;
}

void main() {
  late MemoryLocalStore store;
  late MemoryDrive drive;
  late FakeAccount account;
  late FakeBackend backend;
  late ProviderContainer c;

  ProviderContainer make() => ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(store),
        accountBackendProvider.overrideWithValue(backend),
      ]);

  setUp(() {
    store = MemoryLocalStore();
    drive = MemoryDrive();
    account = FakeAccount(drive);
    backend = FakeBackend(account);
    c = make();
  });
  tearDown(() => c.dispose());

  test('signing in uploads what was added as a guest', () async {
    c.read(syncProvider);
    await c.read(authProvider.notifier).continueAsGuest();
    await c.read(wardrobeProvider.notifier).save(WardrobeItem(id: 'i1', name: 'Tee', category: ItemCategory.top));

    await c.read(authProvider.notifier).signInWithGoogle();
    expect(c.read(authProvider).email, 'sam@example.com');
    await c.read(syncProvider.notifier).sync();

    expect(c.read(syncProvider).phase, SyncPhase.idle);
    final data = jsonDecode(utf8.decode(drive.files[SyncEngine.dataFile]!)) as Map;
    expect((data['collections']['items'] as Map).keys, ['i1']);
  });

  test('a second device signing in gets the wardrobe', () async {
    await c.read(authProvider.notifier).signInWithGoogle();
    await c.read(wardrobeProvider.notifier).save(WardrobeItem(id: 'i1', name: 'Tee', category: ItemCategory.top));
    await c.read(syncProvider.notifier).sync();

    final otherStore = MemoryLocalStore();
    final other = ProviderContainer(overrides: [
      localStoreProvider.overrideWithValue(otherStore),
      accountBackendProvider.overrideWithValue(backend),
    ]);
    addTearDown(other.dispose);
    await other.read(authProvider.notifier).signInWithGoogle();
    await other.read(syncProvider.notifier).sync();
    expect(other.read(wardrobeProvider).map((i) => i.name), ['Tee']);
  });

  test('restores the session after a restart', () async {
    await c.read(authProvider.notifier).signInWithGoogle();
    c.dispose();
    c = make();
    expect(c.read(authProvider).provider, AuthProvider.google);
    await c.read(syncProvider.notifier).sync();
    expect(c.read(syncProvider).phase, SyncPhase.idle);
  });

  test('an expired session asks to reconnect, and reconnecting syncs', () async {
    await c.read(authProvider.notifier).signInWithGoogle();
    account.expired = true;
    await c.read(syncProvider.notifier).sync();
    expect(c.read(syncProvider).phase, SyncPhase.needsReconnect);
    expect(c.read(syncProvider).message, contains('Reconnect'));

    await c.read(syncProvider.notifier).sync(interactive: true);
    expect(c.read(syncProvider).phase, SyncPhase.idle);
  });

  test('a session that cannot be restored asks to reconnect', () async {
    await c.read(authProvider.notifier).signInWithGoogle();
    c.dispose();
    backend.restorable = false;
    c = make();
    await c.read(syncProvider.notifier).sync();
    expect(c.read(syncProvider).phase, SyncPhase.needsReconnect);
  });

  test('changes are synced automatically after a pause', () async {
    await c.read(authProvider.notifier).signInWithGoogle();
    c.read(syncProvider);
    await c.read(syncProvider.notifier).sync();
    final before = drive.uploads;
    await c.read(wardrobeProvider.notifier).save(WardrobeItem(id: 'i9', name: 'Hat', category: ItemCategory.accessory));
    await Future<void>.delayed(SyncService.debounce + const Duration(milliseconds: 300));
    expect(drive.uploads, greaterThan(before));
  }, timeout: const Timeout(Duration(seconds: 15)));

  test('unconfigured sign-in explains itself', () async {
    final unconfigured = ProviderContainer(overrides: [localStoreProvider.overrideWithValue(store)]);
    addTearDown(unconfigured.dispose);
    expect(() => unconfigured.read(authProvider.notifier).signInWithMicrosoft(), throwsA(isA<SignInNotConfigured>()));
  });

  group('Microsoft token refresh', () {
    test('saves the rotated refresh token', () async {
      final vault = MemoryVault()..value = 'rt1';
      final client = MockClient((req) async {
        expect(req.url.path, endsWith('/oauth2/v2.0/token'));
        expect(req.bodyFields['grant_type'], 'refresh_token');
        expect(req.bodyFields['refresh_token'], 'rt1');
        expect(req.bodyFields['scope'], contains('Files.ReadWrite.AppFolder'));
        return http.Response(jsonEncode({'access_token': 'at', 'refresh_token': 'rt2', 'expires_in': 3600}), 200);
      });
      final tokens = await MicrosoftAuth(client: client, vault: vault).refresh();
      expect(tokens['access_token'], 'at');
      expect(vault.value, 'rt2');
    });

    test('an expired refresh token asks to sign in again and is forgotten', () async {
      final vault = MemoryVault()..value = 'old';
      final client = MockClient((_) async => http.Response(jsonEncode({'error': 'invalid_grant'}), 400));
      await expectLater(MicrosoftAuth(client: client, vault: vault).refresh(), throwsA(isA<ReauthRequired>()));
      expect(vault.value, isNull);
    });

    test('no saved session means no restore', () async {
      final auth = MicrosoftAuth(client: MockClient((_) async => http.Response('', 500)), vault: MemoryVault());
      expect(await auth.restore(email: 'x'), isNull);
    });
  });
}
