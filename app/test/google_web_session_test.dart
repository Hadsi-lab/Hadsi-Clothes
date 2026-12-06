import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wearwise/services/auth/cloud_account.dart';
import 'package:wearwise/services/auth/google_web_session.dart';

class MemoryVault implements SessionVault {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String? v) async => value = v;
}

void main() {
  final requests = <http.Request>[];
  late MemoryVault vault;
  late http.Response Function(http.Request) answer;
  late GoogleWebSession web;

  setUp(() {
    requests.clear();
    vault = MemoryVault();
    web = GoogleWebSession('https://wearwise.test', vault: vault, client: MockClient((r) async {
      requests.add(r);
      return answer(r);
    }));
  });

  http.Response ok(Map<String, Object?> body) => http.Response(jsonEncode(body), 200);

  test('exchange keeps the session and returns the token and who signed in', () async {
    answer = (_) => ok({'access_token': 'at1', 'expires_in': 3599, 'email': 'a@b.au', 'name': 'A', 'session': 's1'});
    final t = await web.exchange('code123');
    expect(t.accessToken, 'at1');
    expect(t.email, 'a@b.au');
    expect(t.expiresAt.isAfter(DateTime.now().add(const Duration(minutes: 59))), isTrue);
    expect(vault.value, 's1');
    expect(requests.single.url.path, '/v1/auth/google/exchange');
    expect(jsonDecode(requests.single.body), {'code': 'code123'});
  });

  test('refresh trades the session for a new token and renews it', () async {
    vault.value = 's1';
    answer = (_) => ok({'access_token': 'at2', 'expires_in': 3600, 'session': 's2'});
    expect((await web.refresh())!.accessToken, 'at2');
    expect(jsonDecode(requests.single.body), {'session': 's1'});
    expect(vault.value, 's2');
  });

  test('refresh without a session asks nothing; a refused session is forgotten', () async {
    answer = (_) => http.Response('{"detail":"Sign in with Google again."}', 401);
    expect(await web.refresh(), isNull);
    expect(requests, isEmpty);
    vault.value = 'old';
    expect(await web.refresh(), isNull);
    expect(vault.value, isNull);
  });

  test('a server without Google set up says so; other failures are reported', () async {
    answer = (_) => http.Response('{"detail":"not set up"}', 503);
    await expectLater(() => web.exchange('code123'), throwsA(isA<ServerSignInUnavailable>()));
    answer = (_) => http.Response('{"detail":"Google sign-in didn\'t complete. Try again."}', 401);
    await expectLater(() => web.exchange('code123'), throwsA(isA<SignInFailed>()));
  });

  test('sign out forgets the session and tells the server', () async {
    vault.value = 's1';
    answer = (_) => ok({'ok': true});
    await web.signOut();
    expect(vault.value, isNull);
    expect(requests.single.url.path, '/v1/auth/google/signout');
  });
}
