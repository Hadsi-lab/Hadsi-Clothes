import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// A file in the app's private cloud folder.
class RemoteFile {
  const RemoteFile({required this.id, required this.name, this.size});
  final String id;
  final String name;
  final int? size;
}

/// The access token is missing or expired and the user has to sign in again.
class ReauthRequired implements Exception {
  const ReauthRequired([this.message = 'Sign in again to keep syncing.']);
  final String message;

  @override
  String toString() => message;
}

class RemoteDriveException implements Exception {
  RemoteDriveException(this.statusCode, this.body);
  final int statusCode;
  final String body;

  @override
  String toString() => 'Cloud storage error $statusCode: ${body.length > 200 ? body.substring(0, 200) : body}';
}

/// Supplies a valid access token, or throws [ReauthRequired].
/// [forceRefresh] asks for a new token after the old one was rejected.
typedef TokenSource = Future<String> Function({bool forceRefresh});

/// The app's private folder in the user's cloud storage.
///
/// Wearwise keeps a flat folder: `wearwise-data.json` plus one file per photo.
abstract class RemoteDrive {
  String get label;
  Future<List<RemoteFile>> list();
  Future<Uint8List> download(RemoteFile file);

  /// Creates or replaces the file called [name]. [existing] is its current entry, if known.
  Future<void> upload(String name, Uint8List bytes, {RemoteFile? existing, String contentType});
  Future<void> delete(RemoteFile file);
}

/// Shared HTTP handling: auth header, one retry on 401, error mapping.
abstract class _HttpDrive implements RemoteDrive {
  _HttpDrive(this._token, this._http);
  final TokenSource _token;
  final http.Client _http;

  Future<http.Response> send(String method, Uri url, {Map<String, String>? headers, Object? body}) async {
    Future<http.Response> attempt({bool refresh = false}) async {
      final req = http.Request(method, url)
        ..headers['Authorization'] = 'Bearer ${await _token(forceRefresh: refresh)}'
        ..headers.addAll(headers ?? const {});
      if (body is Uint8List) {
        req.bodyBytes = body;
      } else if (body is String) {
        req.body = body;
      }
      return http.Response.fromStream(await _http.send(req));
    }

    var res = await attempt();
    if (res.statusCode == 401) res = await attempt(refresh: true);
    if (res.statusCode == 401) throw const ReauthRequired();
    if (res.statusCode >= 400) throw RemoteDriveException(res.statusCode, res.body);
    return res;
  }
}

/// Google Drive's hidden app data folder (scope `drive.appdata`).
class GoogleDriveAppData extends _HttpDrive {
  GoogleDriveAppData(TokenSource token, [http.Client? client]) : super(token, client ?? http.Client());

  static const _api = 'https://www.googleapis.com/drive/v3/files';
  static const _upload = 'https://www.googleapis.com/upload/drive/v3/files';

  @override
  String get label => 'Google Drive';

  @override
  Future<List<RemoteFile>> list() async {
    final files = <RemoteFile>[];
    String? page;
    do {
      final url = Uri.parse(_api).replace(queryParameters: {
        'spaces': 'appDataFolder',
        'fields': 'nextPageToken,files(id,name,size)',
        'pageSize': '1000',
        'pageToken': ?page,
      });
      final json = jsonDecode((await send('GET', url)).body) as Map<String, dynamic>;
      for (final f in json['files'] as List) {
        final m = f as Map<String, dynamic>;
        files.add(RemoteFile(id: m['id'] as String, name: m['name'] as String, size: int.tryParse('${m['size']}')));
      }
      page = json['nextPageToken'] as String?;
    } while (page != null);
    return files;
  }

  @override
  Future<Uint8List> download(RemoteFile file) async =>
      (await send('GET', Uri.parse('$_api/${file.id}?alt=media'))).bodyBytes;

  @override
  Future<void> upload(String name, Uint8List bytes, {RemoteFile? existing, String contentType = 'application/octet-stream'}) async {
    if (existing != null) {
      await send('PATCH', Uri.parse('$_upload/${existing.id}?uploadType=media'),
          headers: {'Content-Type': contentType}, body: bytes);
      return;
    }
    const boundary = 'wearwise-boundary-7d3c';
    final meta = jsonEncode({'name': name, 'parents': ['appDataFolder']});
    final body = BytesBuilder()
      ..add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$meta\r\n'))
      ..add(utf8.encode('--$boundary\r\nContent-Type: $contentType\r\n\r\n'))
      ..add(bytes)
      ..add(utf8.encode('\r\n--$boundary--'));
    await send('POST', Uri.parse('$_upload?uploadType=multipart'),
        headers: {'Content-Type': 'multipart/related; boundary=$boundary'}, body: body.toBytes());
  }

  @override
  Future<void> delete(RemoteFile file) => send('DELETE', Uri.parse('$_api/${file.id}'));
}

/// OneDrive's app folder (scope `Files.ReadWrite.AppFolder`).
class OneDriveAppFolder extends _HttpDrive {
  OneDriveAppFolder(TokenSource token, [http.Client? client]) : super(token, client ?? http.Client());

  static const _root = 'https://graph.microsoft.com/v1.0/me/drive/special/approot';

  /// Graph's simple upload accepts up to 4 MB.
  static const maxSimpleUpload = 4 * 1024 * 1024;

  @override
  String get label => 'OneDrive';

  @override
  Future<List<RemoteFile>> list() async {
    final files = <RemoteFile>[];
    Uri? next = Uri.parse('$_root/children?\$select=id,name,size,file&\$top=999');
    while (next != null) {
      final json = jsonDecode((await send('GET', next)).body) as Map<String, dynamic>;
      for (final f in json['value'] as List) {
        final m = f as Map<String, dynamic>;
        if (m['file'] == null) continue; // skip folders
        files.add(RemoteFile(id: m['id'] as String, name: m['name'] as String, size: (m['size'] as num?)?.toInt()));
      }
      final link = json['@odata.nextLink'] as String?;
      next = link == null ? null : Uri.parse(link);
    }
    return files;
  }

  @override
  Future<Uint8List> download(RemoteFile file) async =>
      (await send('GET', Uri.parse('$_root:/${Uri.encodeComponent(file.name)}:/content'))).bodyBytes;

  @override
  Future<void> upload(String name, Uint8List bytes, {RemoteFile? existing, String contentType = 'application/octet-stream'}) async {
    if (bytes.length > maxSimpleUpload) {
      throw RemoteDriveException(413, '$name is larger than 4 MB');
    }
    await send('PUT', Uri.parse('$_root:/${Uri.encodeComponent(name)}:/content'),
        headers: {'Content-Type': contentType}, body: bytes);
  }

  @override
  Future<void> delete(RemoteFile file) async {
    try {
      await send('DELETE', Uri.parse('$_root:/${Uri.encodeComponent(file.name)}'));
    } on RemoteDriveException catch (e) {
      if (e.statusCode != 404) rethrow;
    }
  }
}

/// In-memory drive for tests.
class MemoryDrive implements RemoteDrive {
  final Map<String, Uint8List> files = {};
  int uploads = 0;

  @override
  String get label => 'Memory';

  @override
  Future<List<RemoteFile>> list() async =>
      [for (final e in files.entries) RemoteFile(id: e.key, name: e.key, size: e.value.length)];

  @override
  Future<Uint8List> download(RemoteFile file) async => files[file.name]!;

  @override
  Future<void> upload(String name, Uint8List bytes, {RemoteFile? existing, String contentType = ''}) async {
    uploads++;
    files[name] = bytes;
  }

  @override
  Future<void> delete(RemoteFile file) async => files.remove(file.name);
}
