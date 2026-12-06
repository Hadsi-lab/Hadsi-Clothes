import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'cloud_account.dart';

/// Where the sealed Google session is kept between visits.
abstract class SessionVault {
  Future<String?> read();
  Future<void> write(String? value);
}

class SecureSessionVault implements SessionVault {
  const SecureSessionVault();
  static const _key = 'wearwise.google.session';
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _key);

  @override
  Future<void> write(String? value) => value == null ? _storage.delete(key: _key) : _storage.write(key: _key, value: value);
}

/// A Google access token from the Wearwise server.
class GoogleTokens {
  const GoogleTokens(this.accessToken, this.expiresAt, {this.email, this.name});
  final String accessToken;
  final DateTime expiresAt;
  final String? email;
  final String? name;
}

/// The server can't keep Google sessions (not set up there); use the browser-only flow.
class ServerSignInUnavailable implements Exception {
  const ServerSignInUnavailable();
}

/// Keeps Google signed in on the web. Browsers only get one-hour Google tokens,
/// so the Wearwise server swaps a one-time sign-in code for a long-lived
/// refresh token it keeps (encrypted), and gives back a sealed session that this
/// class trades for fresh access tokens. See worker/src/google.ts.
class GoogleWebSession {
  GoogleWebSession(this.apiUrl, {http.Client? client, SessionVault? vault})
      : _http = client ?? http.Client(),
        _vault = vault ?? const SecureSessionVault();

  final String apiUrl;
  final http.Client _http;
  final SessionVault _vault;

  Future<bool> get hasSession async => (await _vault.read()) != null;

  /// Trades the code from Google's sign-in popup for a token, and keeps the session.
  Future<GoogleTokens> exchange(String code) async {
    final res = await _post('exchange', {'code': code});
    if (res.statusCode == 503) throw const ServerSignInUnavailable();
    final body = _json(res);
    if (res.statusCode != 200) throw SignInFailed(body['detail'] as String? ?? 'Google sign-in didn\'t complete.');
    await _vault.write(body['session'] as String?); // null when Google gave no long-lived access
    return _tokens(body);
  }

  /// A fresh token, or null if there's no session or Google ended it (sign in again).
  Future<GoogleTokens?> refresh() async {
    final session = await _vault.read();
    if (session == null) return null;
    final res = await _post('refresh', {'session': session});
    if (res.statusCode == 401) {
      await _vault.write(null);
      return null;
    }
    if (res.statusCode == 503) throw const ServerSignInUnavailable();
    if (res.statusCode != 200) throw http.ClientException('Google refresh failed (${res.statusCode})');
    final body = _json(res);
    await _vault.write(body['session'] as String? ?? session);
    return _tokens(body);
  }

  Future<void> signOut() async {
    final session = await _vault.read();
    await _vault.write(null);
    if (session != null) {
      try {
        await _post('signout', {'session': session});
      } catch (_) {
        // Forgetting it here is what matters.
      }
    }
  }

  Future<http.Response> _post(String action, Map<String, Object?> body) => _http.post(
        Uri.parse('$apiUrl/v1/auth/google/$action'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      );

  static Map<String, dynamic> _json(http.Response res) {
    try {
      return jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      return const {};
    }
  }

  static GoogleTokens _tokens(Map<String, dynamic> body) => GoogleTokens(
        body['access_token'] as String,
        DateTime.now().add(Duration(seconds: (body['expires_in'] as num?)?.toInt() ?? 3600)),
        email: body['email'] as String?,
        name: body['name'] as String?,
      );
}
