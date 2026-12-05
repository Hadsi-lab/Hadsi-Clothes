import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

import '../sync/remote_drive.dart';
import 'cloud_account.dart';

/// Where the Microsoft refresh token is kept.
abstract class TokenVault {
  Future<String?> read();
  Future<void> write(String? token);
}

class SecureTokenVault implements TokenVault {
  static const _key = 'wearwise.ms.refresh';
  final _storage = const FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String? token) => token == null ? _storage.delete(key: _key) : _storage.write(key: _key, value: token);
}

/// Microsoft sign-in (authorization code + PKCE, no client secret) with
/// access to the OneDrive app folder.
class MicrosoftAuth {
  MicrosoftAuth({http.Client? client, TokenVault? vault})
      : _http = client ?? http.Client(),
        _vault = vault ?? SecureTokenVault();

  final http.Client _http;
  final TokenVault _vault;

  static const scopes = 'openid profile email offline_access User.Read Files.ReadWrite.AppFolder';
  static String get _base => 'https://login.microsoftonline.com/${AuthConfig.microsoftTenant}/oauth2/v2.0';

  static String get redirectUri =>
      kIsWeb ? Uri.base.resolve('auth.html').toString() : '${AuthConfig.appScheme}://auth';

  Future<MicrosoftCloudAccount> signIn() async {
    final verifier = _random(64);
    final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final state = _random(24);
    final url = Uri.parse('$_base/authorize').replace(queryParameters: {
      'client_id': AuthConfig.microsoftClientId,
      'response_type': 'code',
      'redirect_uri': redirectUri,
      'response_mode': 'query',
      'scope': scopes,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'state': state,
      'prompt': 'select_account',
    });

    final String result;
    try {
      result = await FlutterWebAuth2.authenticate(url: url.toString(), callbackUrlScheme: AuthConfig.appScheme);
    } on PlatformException catch (e) {
      throw SignInFailed(e.code == 'CANCELED' ? 'Sign-in was cancelled.' : 'Microsoft sign-in failed: ${e.message}');
    }
    final params = Uri.parse(result).queryParameters;
    if (params['error'] != null) {
      throw SignInFailed('Microsoft sign-in failed: ${params['error_description'] ?? params['error']}');
    }
    if (params['state'] != state || params['code'] == null) {
      throw const SignInFailed('Microsoft sign-in failed: unexpected response.');
    }

    final tokens = await _tokenRequest({
      'grant_type': 'authorization_code',
      'code': params['code']!,
      'redirect_uri': redirectUri,
      'code_verifier': verifier,
    });
    final claims = _claims(tokens['id_token'] as String?);
    final account = MicrosoftCloudAccount._(
      this,
      (claims['email'] ?? claims['preferred_username'] ?? 'Microsoft account') as String,
      claims['name'] as String?,
    ).._take(tokens);
    await _vault.write(tokens['refresh_token'] as String?);
    return account;
  }

  /// Restores a session from the saved refresh token, or null.
  Future<MicrosoftCloudAccount?> restore({required String email, String? displayName}) async {
    if (await _vault.read() == null) return null;
    return MicrosoftCloudAccount._(this, email, displayName);
  }

  Future<Map<String, dynamic>> refresh() async {
    final rt = await _vault.read();
    if (rt == null) throw const ReauthRequired('Sign in to Microsoft again to keep syncing.');
    try {
      final tokens = await _tokenRequest({'grant_type': 'refresh_token', 'refresh_token': rt});
      await _vault.write(tokens['refresh_token'] as String? ?? rt);
      return tokens;
    } on SignInFailed {
      await _vault.write(null);
      throw const ReauthRequired('Sign in to Microsoft again to keep syncing.');
    }
  }

  Future<Map<String, dynamic>> _tokenRequest(Map<String, String> fields) async {
    final res = await _http.post(Uri.parse('$_base/token'), body: {
      'client_id': AuthConfig.microsoftClientId,
      'scope': scopes,
      ...fields,
    });
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    if (res.statusCode != 200) {
      throw SignInFailed('Microsoft sign-in failed: ${json['error_description'] ?? json['error'] ?? res.statusCode}');
    }
    return json;
  }

  Future<void> forget() => _vault.write(null);

  static Map<String, dynamic> _claims(String? jwt) {
    if (jwt == null) return const {};
    final parts = jwt.split('.');
    if (parts.length < 2) return const {};
    try {
      return jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map<String, dynamic>;
    } catch (_) {
      return const {};
    }
  }

  static String _random(int length) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final r = Random.secure();
    return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
  }
}

class MicrosoftCloudAccount implements CloudAccount {
  MicrosoftCloudAccount._(this._auth, this.email, this.displayName);

  final MicrosoftAuth _auth;
  @override
  final String email;
  @override
  final String? displayName;
  String? _token;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);

  void _take(Map<String, dynamic> tokens) {
    _token = tokens['access_token'] as String?;
    final secs = (tokens['expires_in'] as num?)?.toInt() ?? 3600;
    _expires = DateTime.now().add(Duration(seconds: secs - 120));
  }

  @override
  Future<String> accessToken({bool forceRefresh = false, bool interactive = false}) async {
    if (!forceRefresh && _token != null && DateTime.now().isBefore(_expires)) return _token!;
    try {
      _take(await _auth.refresh());
      return _token!;
    } on ReauthRequired {
      if (!interactive) rethrow;
      final fresh = await _auth.signIn();
      _token = fresh._token;
      _expires = fresh._expires;
      return _token!;
    }
  }

  @override
  RemoteDrive drive() => OneDriveAppFolder(({bool forceRefresh = false}) => accessToken(forceRefresh: forceRefresh));

  @override
  Future<void> signOut() => _auth.forget();
}
