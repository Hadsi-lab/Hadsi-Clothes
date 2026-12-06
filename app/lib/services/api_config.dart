import 'package:flutter/foundation.dart';

/// Wearwise server address (--dart-define=WEARWISE_API_URL=...).
///
/// - Not set, on the web: the site's own address. The Cloudflare Worker serves
///   the web app and the API together (see worker/).
/// - Not set, on phones: no server; photo tagging and Show on me are off.
/// - `none`: no server, on any platform (e.g. a static preview build).
const _apiDefine = String.fromEnvironment('WEARWISE_API_URL');

/// The API base URL without a trailing slash, or null when there's no server.
final String? wearwiseApiUrl = () {
  if (_apiDefine == 'none') return null;
  final url = _apiDefine.isNotEmpty ? _apiDefine : (kIsWeb ? Uri.base.origin : '');
  if (url.isEmpty) return null;
  return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
}();
