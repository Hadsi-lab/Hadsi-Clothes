import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local_store.dart';
import '../../data/repositories.dart';
import 'cloud_account.dart';
import 'google_account.dart';
import 'microsoft_account.dart';

enum AuthProvider { none, guest, google, microsoft }

class AuthState {
  const AuthState({this.provider = AuthProvider.none, this.displayName, this.email});
  final AuthProvider provider;
  final String? displayName;
  final String? email;

  bool get signedIn => provider != AuthProvider.none;
  bool get isCloud => provider == AuthProvider.google || provider == AuthProvider.microsoft;

  String get storageLabel => switch (provider) {
        AuthProvider.google => 'Google Drive',
        AuthProvider.microsoft => 'OneDrive',
        AuthProvider.guest => 'This device only',
        AuthProvider.none => 'Not signed in',
      };

  String get providerLabel => switch (provider) {
        AuthProvider.google => 'Google',
        AuthProvider.microsoft => 'Microsoft',
        AuthProvider.guest => 'No account',
        AuthProvider.none => 'Not signed in',
      };
}

/// Thrown when OAuth client IDs haven't been set up (see app/README.md).
class SignInNotConfigured implements Exception {
  const SignInNotConfigured(this.provider);
  final AuthProvider provider;

  @override
  String toString() =>
      '${provider == AuthProvider.google ? 'Google' : 'Microsoft'} sign-in isn\'t set up in this build yet. '
      'Use "Continue without an account" for now.';
}

/// Signs users in and out, and remembers who is signed in on this device.
abstract class AccountBackend {
  bool configured(AuthProvider p);
  Future<CloudAccount> signIn(AuthProvider p);
  Future<CloudAccount?> restore(AuthProvider p, {required String email, String? displayName});
}

class RealAccountBackend implements AccountBackend {
  final _microsoft = MicrosoftAuth();

  @override
  bool configured(AuthProvider p) => switch (p) {
        AuthProvider.google => AuthConfig.googleConfigured,
        AuthProvider.microsoft => AuthConfig.microsoftConfigured,
        _ => true,
      };

  @override
  Future<CloudAccount> signIn(AuthProvider p) => switch (p) {
        AuthProvider.google => GoogleAuth.signIn(),
        AuthProvider.microsoft => _microsoft.signIn(),
        _ => throw ArgumentError(p),
      };

  @override
  Future<CloudAccount?> restore(AuthProvider p, {required String email, String? displayName}) => switch (p) {
        AuthProvider.google => GoogleAuth.restore(email: email, displayName: displayName),
        AuthProvider.microsoft => _microsoft.restore(email: email, displayName: displayName),
        _ => Future.value(null),
      };
}

final accountBackendProvider = Provider<AccountBackend>((ref) => RealAccountBackend());

class AuthNotifier extends Notifier<AuthState> {
  static const _key = 'auth';
  LocalStore get _store => ref.read(localStoreProvider);
  AccountBackend get _backend => ref.read(accountBackendProvider);

  CloudAccount? _account;
  Future<CloudAccount?>? _restoring;

  @override
  AuthState build() {
    _account = null;
    _restoring = null;
    final doc = _store.get(Collection.settings, _key);
    if (doc == null) return const AuthState();
    return AuthState(
      provider: AuthProvider.values.byName(doc['provider'] as String),
      displayName: doc['displayName'] as String?,
      email: doc['email'] as String?,
    );
  }

  /// The signed-in cloud account, restoring the session if needed.
  /// Null for guests, or if the user has to sign in again.
  Future<CloudAccount?> account() {
    if (_account != null) return Future.value(_account);
    if (!state.isCloud) return Future.value(null);
    return _restoring ??= () async {
      try {
        _account = await _backend.restore(state.provider, email: state.email ?? '', displayName: state.displayName);
      } catch (_) {
        _account = null;
      }
      _restoring = null;
      return _account;
    }();
  }

  Future<void> continueAsGuest() => _set(const AuthState(provider: AuthProvider.guest, displayName: 'Guest'));

  Future<void> signInWithGoogle() => _signIn(AuthProvider.google);
  Future<void> signInWithMicrosoft() => _signIn(AuthProvider.microsoft);

  Future<void> _signIn(AuthProvider p) async {
    if (!_backend.configured(p)) throw SignInNotConfigured(p);
    final account = await _backend.signIn(p);
    _account = account;
    await _set(AuthState(provider: p, displayName: account.displayName, email: account.email));
  }

  /// Signs in again after a session expired, keeping the same provider.
  Future<CloudAccount> reconnect() async {
    final existing = await account();
    if (existing != null) {
      await existing.accessToken(interactive: true);
      return existing;
    }
    final fresh = await _backend.signIn(state.provider);
    _account = fresh;
    await _set(AuthState(provider: state.provider, displayName: fresh.displayName, email: fresh.email));
    return fresh;
  }

  Future<void> signOut() async {
    final a = _account;
    _account = null;
    if (a != null) {
      try {
        await a.signOut();
      } catch (_) {
        // Signing out locally matters more than telling the provider.
      }
    }
    await _set(const AuthState());
  }

  Future<void> _set(AuthState s) async {
    await _store.put(Collection.settings, _key, {
      'provider': s.provider.name,
      'displayName': s.displayName,
      'email': s.email,
    });
    state = s;
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);
