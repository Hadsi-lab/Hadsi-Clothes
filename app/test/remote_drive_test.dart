import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wearwise/services/sync/remote_drive.dart';

void main() {
  group('Google Drive app data', () {
    test('lists every page of the app data folder', () async {
      final seen = <Uri>[];
      final client = MockClient((req) async {
        seen.add(req.url);
        expect(req.headers['Authorization'], 'Bearer tok');
        final page = req.url.queryParameters['pageToken'];
        return http.Response(
          jsonEncode(page == null
              ? {'nextPageToken': 'p2', 'files': [{'id': '1', 'name': 'a', 'size': '3'}]}
              : {'files': [{'id': '2', 'name': 'b'}]}),
          200,
        );
      });
      final files = await GoogleDriveAppData(({bool forceRefresh = false}) async => 'tok', client).list();
      expect(files.map((f) => f.name), ['a', 'b']);
      expect(files.first.size, 3);
      expect(seen.first.queryParameters['spaces'], 'appDataFolder');
    });

    test('creates new files in appDataFolder and patches existing ones', () async {
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        return http.Response('{}', 200);
      });
      final drive = GoogleDriveAppData(({bool forceRefresh = false}) async => 't', client);
      await drive.upload('photo-1.jpg', Uint8List.fromList([1, 2]), contentType: 'image/jpeg');
      await drive.upload('wearwise-data.json', Uint8List.fromList(utf8.encode('{}')),
          existing: const RemoteFile(id: 'abc', name: 'wearwise-data.json'));

      expect(requests[0].method, 'POST');
      expect(requests[0].url.queryParameters['uploadType'], 'multipart');
      final body = latin1.decode(requests[0].bodyBytes);
      expect(body, contains('"parents":["appDataFolder"]'));
      expect(body, contains('"name":"photo-1.jpg"'));

      expect(requests[1].method, 'PATCH');
      expect(requests[1].url.path, endsWith('/files/abc'));
    });

    test('refreshes the token once on 401, then asks to reconnect', () async {
      var calls = 0;
      final refreshes = <bool>[];
      final client = MockClient((req) async {
        calls++;
        return http.Response('', req.headers['Authorization'] == 'Bearer fresh' ? 200 : 401);
      });
      Future<String> token({bool forceRefresh = false}) async {
        refreshes.add(forceRefresh);
        return forceRefresh ? 'fresh' : 'stale';
      }

      await GoogleDriveAppData(token, client).delete(const RemoteFile(id: 'x', name: 'x'));
      expect(calls, 2);
      expect(refreshes, [false, true]);

      final always401 = MockClient((_) async => http.Response('', 401));
      expect(
        () => GoogleDriveAppData(token, always401).delete(const RemoteFile(id: 'x', name: 'x')),
        throwsA(isA<ReauthRequired>()),
      );
    });
  });

  group('OneDrive app folder', () {
    test('follows nextLink and skips folders', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/children')) {
          return http.Response(
            jsonEncode({
              'value': [
                {'id': '1', 'name': 'wearwise-data.json', 'size': 10, 'file': {}},
                {'id': '2', 'name': 'folder', 'folder': {}},
              ],
              '@odata.nextLink': 'https://graph.microsoft.com/v1.0/next',
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'value': [{'id': '3', 'name': 'photo-x.jpg', 'file': {}}]}), 200);
      });
      final files = await OneDriveAppFolder(({bool forceRefresh = false}) async => 't', client).list();
      expect(files.map((f) => f.name), ['wearwise-data.json', 'photo-x.jpg']);
    });

    test('uploads by path and tolerates deleting a missing file', () async {
      final requests = <http.Request>[];
      final client = MockClient((req) async {
        requests.add(req);
        return http.Response('{}', req.method == 'DELETE' ? 404 : 201);
      });
      final drive = OneDriveAppFolder(({bool forceRefresh = false}) async => 't', client);
      await drive.upload('photo-a b.jpg', Uint8List(4));
      await drive.delete(const RemoteFile(id: '1', name: 'gone.jpg'));
      expect(requests[0].method, 'PUT');
      expect(requests[0].url.toString(), contains('approot:/photo-a%20b.jpg:/content'));
    });

    test('refuses files over the simple-upload limit', () {
      final drive = OneDriveAppFolder(({bool forceRefresh = false}) async => 't', MockClient((_) async => http.Response('', 200)));
      expect(
        () => drive.upload('big.jpg', Uint8List(OneDriveAppFolder.maxSimpleUpload + 1)),
        throwsA(isA<RemoteDriveException>()),
      );
    });
  });
}
