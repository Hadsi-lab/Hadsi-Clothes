import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/local_store.dart';
import '../../data/repositories.dart';

enum AuthProvider { none, guest, google, microsoft }

class AuthState {
  const AuthState({this.provider = AuthProvider.none, this.displayName});
  final AuthProvider provider;
  final String? displayName;

  bool get signedIn => provider != AuthProvider.none;

  String get storageLabel => switch (provider) {
        AuthProvider.google => 'Google Drive',
        AuthProvider.microsoft => 'OneDrive',
        AuthProvider.guest => 'This device only',
        AuthProvider.none => 'Not signed in',
      };
}

/// Thrown when OAuth client IDs haven't been set up yet (see docs/SETUP.md).
class SignInNotConfigured implements Exception {
  const SignInNotConfigured(this.provider);
  final AuthProvider provider;

  @override
  String toString() =>
      '${provider == AuthProvider.google ? 'Google' : 'Microsoft'} sign-in isn\'t set up yet. '
      'Use "Continue without an account" for now.';
}

/// OAuth client IDs, passed at build time:
/// flutter run --dart-define=GOOGLE_CLIENT_ID=... --dart-define=MS_CLIENT_ID=...
const googleClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');
const microsoftClientId = String.fromEnvironment('MS_CLIENT_ID');

class AuthNotifier extends Notifier<AuthState> {
  static const _key = 'auth';
  LocalStore get _store => ref.read(localStoreProvider);

  @override
  AuthState build() {
    final doc = _store.get(Collection.settings, _key);
    if (doc == null) return const AuthState();
    return AuthState(
      provider: AuthProvider.values.byName(doc['provider'] as String),
      displayName: doc['displayName'] as String?,
    );
  }

  Future<void> continueAsGuest() => _set(const AuthState(provider: AuthProvider.guest, displayName: 'Guest'));

  Future<void> signInWithGoogle() async {
    if (googleClientId.isEmpty) throw const SignInNotConfigured(AuthProvider.google);
    // TODO(auth): google_sign_in with scopes openid, email, drive.appdata.
    throw const SignInNotConfigured(AuthProvider.google);
  }

  Future<void> signInWithMicrosoft() async {
    if (microsoftClientId.isEmpty) throw const SignInNotConfigured(AuthProvider.microsoft);
    // TODO(auth): MSAL with scopes openid, User.Read, Files.ReadWrite.AppFolder.
    throw const SignInNotConfigured(AuthProvider.microsoft);
  }

  Future<void> signOut() => _set(const AuthState());

  Future<void> _set(AuthState s) async {
    await _store.put(Collection.settings, _key, {'provider': s.provider.name, 'displayName': s.displayName});
    state = s;
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);
