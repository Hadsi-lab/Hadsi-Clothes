import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../models/outfit_context.dart';
import '../product_import.dart';
import 'ai_provider.dart';

/// Who is asking: the user's Google or Microsoft access token, which the
/// Wearwise API checks with the provider. Null when not signed in to a cloud
/// account (guests).
typedef ApiCredentials = Future<({String token, String provider})?> Function({bool forceRefresh});

/// Builds one request to the API; called again for the retry, since a request can be sent only once.
typedef _Request = http.BaseRequest Function(Uri url);

/// Photo tagging and Show on me through the Wearwise API (see worker/). The API holds the
/// model key and talks to OpenAI or Claude; photos are not stored there.
/// Request parsing stays on the device.
class BackendAi implements AiProvider, ProductReader {
  BackendAi({required this.baseUrl, required this.credentials, http.Client? client, AiProvider? local})
      : _http = client ?? http.Client(),
        _local = local ?? const RuleBasedAi();

  final String baseUrl;
  final ApiCredentials credentials;
  final http.Client _http;
  final AiProvider _local;

  static const maxPhotos = 5;
  static const _guestMessage = 'Sign in with Google or Microsoft to use this.';
  bool _signedIn = false;

  @override
  String get name => 'Wearwise AI';

  @override
  bool get canTagPhotos => true;

  @override
  bool get canTryOn => true;

  @override
  Future<OutfitContext> parseRequest(String text, {DateTime? now}) => _local.parseRequest(text, now: now);

  @override
  Future<ItemTags?> tagItem(List<Uint8List> photos) async {
    if (photos.isEmpty) return null;
    final body = jsonEncode({'photos': [for (final p in photos.take(maxPhotos)) base64Encode(p)]});
    final res = await _call('/v1/tag-item', (url) => http.Request('POST', url)
      ..headers['Content-Type'] = 'application/json'
      ..body = body, 'photo tagging');
    final json = jsonDecode(res.body) as Map<String, dynamic>;
    return ItemTags.fromJson(json['tags'] as Map<String, dynamic>);
  }

  @override
  Future<Uint8List> tryOn(TryOnRequest r) async {
    final pieces = r.pieces.take(7).toList();
    final meta = jsonEncode({
      'pieces': [
        for (final p in pieces) {'slot': p.slot, 'description': p.description, 'colour': p.colour, 'hasPhoto': p.photo != null},
      ],
      'pose': r.pose.name,
      'scene': r.scene.name,
      'angle': r.angle.wire,
      'height_cm': r.heightCm,
      'weight_kg': r.weightKg,
      'body_shape': r.bodyShape,
      'quality': r.draft ? 'draft' : 'full',
      if (r.refine) 'refine': true,
      'consent': true,
    });
    // Photos go as files, not base64: smaller, and the server passes them straight on.
    http.MultipartFile jpeg(String field, Uint8List bytes) => http.MultipartFile.fromBytes(field, bytes, filename: '$field.jpg');
    final res = await _call(
      '/v1/try-on',
      (url) => http.MultipartRequest('POST', url)
        ..fields['meta'] = meta
        ..files.addAll([
          for (final p in r.personPhotos.take(4)) jpeg('person', p),
          for (final (i, p) in pieces.indexed)
            if (p.photo != null) jpeg('piece_$i', p.photo!),
          if (r.reference != null) jpeg('reference', r.reference!),
        ]),
      'Show on me',
      timeout: const Duration(seconds: 180),
    );
    return base64Decode((jsonDecode(res.body) as Map<String, dynamic>)['image'] as String);
  }

  @override
  Future<ShopProduct> readProduct(String url) async {
    final res = await _call('/v1/product', (u) => http.Request('POST', u)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({'url': url}), 'adding from a link', timeout: const Duration(seconds: 60));
    return ShopProduct.fromJson((jsonDecode(res.body) as Map<String, dynamic>)['product'] as Map<String, dynamic>);
  }

  @override
  Future<Uint8List> productImage(String url) async {
    final res = await _call('/v1/product-image', (u) => http.Request('POST', u)
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({'url': url}), 'adding from a link', timeout: const Duration(seconds: 30));
    return res.bodyBytes;
  }

  /// POSTs to the API, retrying once with a fresh token, and turns errors into [TaggingException]s.
  Future<http.Response> _call(String path, _Request body, String feature,
      {Duration timeout = const Duration(seconds: 100)}) async {
    var res = await _post(path, body, forceRefresh: false, timeout: timeout);
    if (res.statusCode == 401 && _signedIn) {
      res = await _post(path, body, forceRefresh: true, timeout: timeout); // token may have just expired
    }
    if (res.statusCode == 200) return res;
    final detail = _detail(res.body);
    throw switch (res.statusCode) {
      401 => TaggingException(
          TaggingFailure.signInRequired, _signedIn ? (detail ?? 'Reconnect your account to use $feature.') : _guestMessage),
      429 => TaggingException(TaggingFailure.limitReached, detail ?? 'Daily limit for $feature reached.'),
      400 || 413 || 422 => TaggingException(TaggingFailure.badPhoto, detail ?? 'These photos couldn\'t be read.'),
      _ => TaggingException(TaggingFailure.failed, detail ?? '${feature[0].toUpperCase()}${feature.substring(1)} isn\'t working right now.'),
    };
  }

  Future<http.Response> _post(String path, _Request body, {required bool forceRefresh, required Duration timeout}) async {
    final ({String token, String provider})? who;
    try {
      who = await credentials(forceRefresh: forceRefresh);
      _signedIn = who != null;
    } catch (_) {
      throw const TaggingException(TaggingFailure.signInRequired, 'Reconnect your account to use this.');
    }
    // Guests send no token; the API answers 401 (or tags, on a dev server).
    try {
      final req = body(Uri.parse('$baseUrl$path'));
      if (who != null) req.headers.addAll({'Authorization': 'Bearer ${who.token}', 'X-Wearwise-Provider': who.provider});
      return await http.Response.fromStream(await _http.send(req).timeout(timeout)).timeout(timeout);
    } on TimeoutException {
      throw const TaggingException(TaggingFailure.failed, 'That took too long. Try again.');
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
