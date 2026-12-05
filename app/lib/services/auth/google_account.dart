import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../sync/remote_drive.dart';
import 'cloud_account.dart';

/// Google sign-in with access to the Drive app data folder.
///
/// iOS/Android: native sign-in, tokens refreshed by the OS.
/// Web: Google Identity Services popup; tokens last about an hour and a new
/// one needs a click (see [GoogleCloudAccount.accessToken]).
class GoogleAuth {
  static const driveScopes = ['https://www.googleapis.com/auth/drive.appdata'];
  static const _webScopes = ['openid', 'email', 'profile', ...driveScopes];

  static Future<void>? _init;

  static Future<void> _ensureInit() => _init ??= GoogleSignIn.instance.initialize(
        clientId: kIsWeb
            ? AuthConfig.googleWebClientId
            : (defaultTargetPlatform == TargetPlatform.iOS ? AuthConfig.googleIosClientId : null),
        serverClientId: kIsWeb || AuthConfig.googleWebClientId.isEmpty ? null : AuthConfig.googleWebClientId,
      );

  static Future<GoogleCloudAccount> signIn() async {
    await _ensureInit();
    try {
      if (GoogleSignIn.instance.supportsAuthenticate()) {
        final account = await GoogleSignIn.instance.authenticate(scopeHint: driveScopes);
        final authz = await account.authorizationClient.authorizeScopes(driveScopes);
        return GoogleCloudAccount._(account.email, account.displayName, account.authorizationClient, authz.accessToken);
      }
      // Web: one consent popup for identity and Drive.
      final client = GoogleSignIn.instance.authorizationClient;
      final authz = await client.authorizeScopes(_webScopes);
      final res = await http.get(
        Uri.parse('https://www.googleapis.com/oauth2/v3/userinfo'),
        headers: {'Authorization': 'Bearer ${authz.accessToken}'},
      );
      final info = res.statusCode == 200 ? jsonDecode(res.body) as Map<String, dynamic> : const {};
      return GoogleCloudAccount._(
        info['email'] as String? ?? 'Google account',
        info['name'] as String?,
        client,
        authz.accessToken,
      );
    } on GoogleSignInException catch (e) {
      throw SignInFailed(e.code == GoogleSignInExceptionCode.canceled
          ? 'Sign-in was cancelled.'
          : 'Google sign-in failed: ${e.description ?? e.code.name}');
    }
  }

  /// Restores a session at app start. Returns null if the user must sign in again.
  static Future<GoogleCloudAccount?> restore({required String email, String? displayName}) async {
    await _ensureInit();
    if (GoogleSignIn.instance.supportsAuthenticate()) {
      final account = await GoogleSignIn.instance.attemptLightweightAuthentication();
      if (account == null) return null;
      return GoogleCloudAccount._(account.email, account.displayName, account.authorizationClient, null);
    }
    // Web: the identity is remembered; a Drive token is requested when needed.
    return GoogleCloudAccount._(email, displayName, GoogleSignIn.instance.authorizationClient, null);
  }
}

class GoogleCloudAccount implements CloudAccount {
  GoogleCloudAccount._(this.email, this.displayName, this._client, this._token);

  @override
  final String email;
  @override
  final String? displayName;
  final GoogleSignInAuthorizationClient _client;
  String? _token;

  @override
  Future<String> accessToken({bool forceRefresh = false, bool interactive = false}) async {
    if (forceRefresh && _token != null) {
      await _client.clearAuthorizationToken(accessToken: _token!);
      _token = null;
    }
    if (_token != null && !forceRefresh) return _token!;
    final silent = await _client.authorizationForScopes(GoogleAuth.driveScopes);
    if (silent != null) return _token = silent.accessToken;
    if (!interactive) throw const ReauthRequired('Reconnect Google Drive to keep syncing.');
    try {
      final authz = await _client.authorizeScopes(kIsWeb ? GoogleAuth._webScopes : GoogleAuth.driveScopes);
      return _token = authz.accessToken;
    } on GoogleSignInException catch (e) {
      throw SignInFailed('Google Drive access wasn\'t granted (${e.code.name}).');
    }
  }

  @override
  RemoteDrive drive() => GoogleDriveAppData(({bool forceRefresh = false}) => accessToken(forceRefresh: forceRefresh));

  @override
  Future<void> signOut() async {
    await GoogleAuth._ensureInit();
    if (_token != null) await _client.clearAuthorizationToken(accessToken: _token!);
    await GoogleSignIn.instance.signOut();
  }
}
