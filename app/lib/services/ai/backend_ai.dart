import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../models/outfit_context.dart';
import 'ai_provider.dart';

/// Who is asking: the user's Google or Microsoft access token, which the
/// Wearwise API checks with the provider. Null when not signed in to a cloud
/// account (guests).
typedef ApiCredentials = Future<({String token, String provider})?> Function({bool forceRefresh});

/// Photo tagging through the Wearwise API (see backend/). The API holds the
/// model key and talks to OpenAI or Claude; photos are not stored there.
/// Request parsing stays on the device.
class BackendAi implements AiProvider {
  BackendAi({required this.baseUrl, required this.credentials, http.Client? client, AiProvider? local})
      : _http = client ?? http.Client(),
        _local = local ?? const RuleBasedAi();

  final String baseUrl;
  final ApiCredentials credentials;
  final http.Client _http;
  final AiProvider _local;

  static const maxPhotos = 5;
  static const _guestMessage = 'Sign in with Google or Microsoft to fill in details from photos.';
  bool _signedIn = false;

  @override
  String get name => 'Wearwise AI';

  @override
  bool get canTagPhotos => true;

  @override
  Future<OutfitContext> parseRequest(String text, {DateTime? now}) => _local.parseRequest(text, now: now);

  @override
  Future<ItemTags?> tagItem(List<Uint8List> photos) async {
    if (photos.isEmpty) return null;
    final body = jsonEncode({'photos': [for (final p in photos.take(maxPhotos)) base64Encode(p)]});

    var res = await _post(body, forceRefresh: false);
    if (res.statusCode == 401 && _signedIn) res = await _post(body, forceRefresh: true); // token may have just expired

    if (res.statusCode == 200) {
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      return ItemTags.fromJson(json['tags'] as Map<String, dynamic>);
    }
    final detail = _detail(res.body);
    throw switch (res.statusCode) {
      401 => TaggingException(TaggingFailure.signInRequired,
          _signedIn ? (detail ?? 'Reconnect your account to use photo tagging.') : _guestMessage),
      429 => TaggingException(TaggingFailure.limitReached, detail ?? 'Photo tagging limit reached for today.'),
      400 || 413 || 422 => TaggingException(TaggingFailure.badPhoto, detail ?? 'These photos couldn\'t be read.'),
      _ => TaggingException(TaggingFailure.failed, detail ?? 'Photo tagging isn\'t working right now.'),
    };
  }

  Future<http.Response> _post(String body, {required bool forceRefresh}) async {
    final ({String token, String provider})? who;
    try {
      who = await credentials(forceRefresh: forceRefresh);
      _signedIn = who != null;
    } catch (_) {
      throw const TaggingException(TaggingFailure.signInRequired, 'Reconnect your account to use photo tagging.');
    }
    // Guests send no token; the API answers 401 (or tags, on a dev server).
    try {
      return await _http
          .post(
            Uri.parse('$baseUrl/v1/tag-item'),
            headers: {
              'Content-Type': 'application/json',
              if (who != null) ...{'Authorization': 'Bearer ${who.token}', 'X-Wearwise-Provider': who.provider},
            },
            body: body,
          )
          .timeout(const Duration(seconds: 100));
    } on TimeoutException {
      throw const TaggingException(TaggingFailure.failed, 'Photo tagging took too long. Try again.');
    } on http.ClientException {
      throw const TaggingException(TaggingFailure.offline, 'Couldn\'t reach Wearwise. Check your connection.');
    }
  }

  static String? _detail(String body) {
    try {
      final d = (jsonDecode(body) as Map<String, dynamic>)['detail'];
      return d is String ? d : null;
    } catch (_) {
      return null;
    }
  }
}
