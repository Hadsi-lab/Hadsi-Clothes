import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../api_config.dart';
import '../sync/remote_drive.dart';
import 'cloud_account.dart';
import 'google_web_session.dart';

/// Google sign-in with access to the Drive app data folder.
///
/// iOS/Android: native sign-in, tokens refreshed by the OS.
/// Web: Google Identity Services popup. With the Wearwise server, the user stays
/// signed in (see [GoogleWebSession]); without it, tokens last about an hour and
/// a new one needs a click (see [GoogleCloudAccount.accessToken]).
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
      final api = wearwiseApiUrl;
      if (api != null) {
        final web = GoogleWebSession(api);
        try {
          final t = await _serverSignIn(client, web);
          return GoogleCloudAccount._(t.email ?? 'Google account', t.name, client, t.accessToken, web, t.expiresAt);
        } on ServerSignInUnavailable {
          // Fall through to the browser-only flow.
        }
      }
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

  /// Signs in through the Wearwise server so the user stays signed in.
  static Future<GoogleTokens> _serverSignIn(GoogleSignInAuthorizationClient client, GoogleWebSession web) async {
    final server = await client.authorizeServer(_webScopes);
    if (server == null) throw const SignInFailed('Google sign-in didn\'t complete.');
    return web.exchange(server.serverAuthCode);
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
    final api = wearwiseApiUrl;
    final web = api == null ? null : GoogleWebSession(api);
    return GoogleCloudAccount._(email, displayName, GoogleSignIn.instance.authorizationClient, null, web);
  }
}

class GoogleCloudAccount implements CloudAccount {
  GoogleCloudAccount._(this.email, this.displayName, this._client, this._token, [this._web, this._expiresAt]);

  @override
  final String email;
  @override
  final String? displayName;
  final GoogleSignInAuthorizationClient _client;
  String? _token;

  /// Web with the Wearwise server: keeps the user signed in. Null otherwise.
  GoogleWebSession? _web;
  DateTime? _expiresAt;

  bool get _fresh =>
      _token != null && (_expiresAt == null || DateTime.now().isBefore(_expiresAt!.subtract(const Duration(minutes: 2))));

  String _take(GoogleTokens t) {
    _expiresAt = t.expiresAt;
    return _token = t.accessToken;
  }

  @override
  Future<String> accessToken({bool forceRefresh = false, bool interactive = false}) async {
    if (forceRefresh && _token != null) {
      if (_web == null) await _client.clearAuthorizationToken(accessToken: _token!);
      _token = null;
    }
    if (_fresh) return _token!;
    final web = _web;
    if (web != null) {
      try {
        final t = await web.refresh();
        if (t != null) return _take(t);
        if (!interactive) throw const ReauthRequired('Reconnect Google Drive to keep syncing.');
        try {
          return _take(await GoogleAuth._serverSignIn(_client, web));
        } on GoogleSignInException catch (e) {
          throw SignInFailed('Google Drive access wasn\'t granted (${e.code.name}).');
        }
      } on ServerSignInUnavailable {
        _web = null; // the server can't keep sessions; use the browser-only flow below
      }
    }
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
    await _web?.signOut();
    if (_token != null && _web == null) await _client.clearAuthorizationToken(accessToken: _token!);
    await GoogleSignIn.instance.signOut();
  }
}
