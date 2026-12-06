import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wearwise/data/local_store.dart';
import 'package:wearwise/data/repositories.dart';
import 'package:wearwise/features/wardrobe/item_edit_screen.dart';
import 'package:wearwise/models/catalog.dart';
import 'package:wearwise/models/outfit_context.dart';
import 'package:wearwise/models/wardrobe_item.dart';
import 'package:wearwise/services/ai/ai_provider.dart';
import 'package:wearwise/services/ai/backend_ai.dart';
import 'package:wearwise/services/providers.dart';

const apiTags = {
  'is_clothing': true,
  'name': 'Navy short sleeve shirt',
  'category': 'top',
  'colours': ['navy', 'teal'],
  'pattern': 'plain',
  'formality': 2,
  'warmth': 2,
  'waterproof': false,
  'activewear': false,
  'seasons': ['summer', 'spring'],
  'brand': 'Taylor Stitch',
  'size': '40',
  'material': null,
  'confidence': 'high',
};

// 1x1 transparent PNG.
final pixel = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

class FakeAi implements AiProvider {
  FakeAi(this.result);
  Object result; // ItemTags or TaggingException
  int calls = 0;

  @override
  String get name => 'fake';
  @override
  bool get canTagPhotos => true;
  @override
  bool get canTryOn => false;
  @override
  Future<Uint8List> tryOn(TryOnRequest request) => throw UnimplementedError();
  @override
  Future<OutfitContext> parseRequest(String text, {DateTime? now}) async => const OutfitContext();
  @override
  Future<ItemTags?> tagItem(List<Uint8List> photos) async {
    calls++;
    if (result is TaggingException) throw result;
    return result as ItemTags;
  }
}

void main() {
  group('ItemTags.fromJson', () {
    test('maps the API vocabulary and drops unknown colours', () {
      final t = ItemTags.fromJson(apiTags);
      expect(t.category, ItemCategory.top);
      expect(t.colours, ['navy']);
      expect(t.seasons, [Season.summer, Season.spring]);
      expect(t.brand, 'Taylor Stitch');
      expect(t.material, isNull);
      expect(t.confidence, TagConfidence.high);
    });

    test('tolerates missing fields', () {
      final t = ItemTags.fromJson({'is_clothing': false});
      expect(t.isClothing, isFalse);
      expect(t.category, isNull);
      expect(t.seasons, isNull);
    });
  });

  group('BackendAi', () {
    BackendAi make(MockClient client, {String? token = 'tok'}) => BackendAi(
          baseUrl: 'https://api.test',
          client: client,
          credentials: ({bool forceRefresh = false}) async =>
              token == null ? null : (token: forceRefresh ? 'fresh' : token, provider: 'google'),
        );

    test('posts photos with the sign-in token', () async {
      late http.Request sent;
      final ai = make(MockClient((r) async {
        sent = r;
        return http.Response(jsonEncode({'tags': apiTags, 'provider': 'openai', 'model': 'm'}), 200);
      }));
      final tags = await ai.tagItem([Uint8List.fromList([1, 2, 3])]);
      expect(tags!.name, 'Navy short sleeve shirt');
      expect(sent.url.toString(), 'https://api.test/v1/tag-item');
      expect(sent.headers['Authorization'], 'Bearer tok');
      expect(sent.headers['X-Wearwise-Provider'], 'google');
      expect(jsonDecode(sent.body)['photos'], ['AQID']);
    });

    test('retries once with a refreshed token after a 401', () async {
      final seen = <String?>[];
      final ai = make(MockClient((r) async {
        seen.add(r.headers['Authorization']);
        return r.headers['Authorization'] == 'Bearer fresh'
            ? http.Response(jsonEncode({'tags': apiTags}), 200)
            : http.Response('{"detail":"expired"}', 401);
      }));
      expect(await ai.tagItem([pixel]), isNotNull);
      expect(seen, ['Bearer tok', 'Bearer fresh']);
    });

    test('sends at most five photos', () async {
      late http.Request sent;
      final ai = make(MockClient((r) async {
        sent = r;
        return http.Response(jsonEncode({'tags': apiTags}), 200);
      }));
      await ai.tagItem(List.filled(8, pixel));
      expect((jsonDecode(sent.body)['photos'] as List), hasLength(5));
    });

    test('guests send no token and get the sign-in message on 401', () async {
      late http.Request sent;
      var calls = 0;
      final ai = make(MockClient((r) async {
        sent = r;
        calls++;
        return http.Response('{"detail":"server text"}', 401);
      }), token: null);
      await expectLater(
          ai.tagItem([pixel]),
          throwsA(isA<TaggingException>()
              .having((e) => e.reason, 'reason', TaggingFailure.signInRequired)
              .having((e) => e.message, 'message', contains('Sign in with Google'))));
      expect(sent.headers.containsKey('Authorization'), isFalse);
      expect(calls, 1, reason: 'no token refresh retry for guests');
    });

    test('maps server errors to user messages', () async {
      Future<TaggingException> fail(int code) async {
        final ai = make(MockClient((r) async => http.Response('{"detail":"server says $code"}', code)));
        try {
          await ai.tagItem([pixel]);
        } on TaggingException catch (e) {
          return e;
        }
        throw StateError('no error');
      }

      expect((await fail(429)).reason, TaggingFailure.limitReached);
      expect((await fail(400)).reason, TaggingFailure.badPhoto);
      expect((await fail(502)).reason, TaggingFailure.failed);
      expect((await fail(502)).message, 'server says 502');
    });

    test('network failure is reported as offline', () async {
      final ai = make(MockClient((r) async => throw http.ClientException('no route')));
      await expectLater(ai.tagItem([pixel]),
          throwsA(isA<TaggingException>().having((e) => e.reason, 'reason', TaggingFailure.offline)));
    });
  });

  group('Item edit screen', () {
    Future<(MemoryLocalStore, FakeAi)> open(WidgetTester tester, Object result, {String brand = ''}) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = MemoryLocalStore();
      await store.putPhoto('p1', pixel);
      final item = WardrobeItem(
        id: 'i1',
        name: 'Shirt',
        category: ItemCategory.top,
        colours: ['white'],
        brand: brand.isEmpty ? null : brand,
        photoIds: ['p1'],
      );
      await store.put(Collection.items, item.id, item.toJson());
      final ai = FakeAi(result);
      await tester.pumpWidget(ProviderScope(
        overrides: [localStoreProvider.overrideWithValue(store), aiProvider.overrideWithValue(ai)],
        child: MaterialApp.router(
          routerConfig: GoRouter(initialLocation: '/edit', routes: [
            GoRoute(path: '/', builder: (_, _) => const Text('Wardrobe'), routes: [
              GoRoute(path: 'edit', builder: (_, _) => const ItemEditScreen(itemId: 'i1')),
            ]),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
      return (store, ai);
    }

    String field(WidgetTester tester, String label) => tester
        .widget<TextField>(find.descendant(of: find.widgetWithText(TextFormField, label), matching: find.byType(TextField)))
        .controller!
        .text;

    testWidgets('fills in from photos, keeps what the user typed, and can undo', (tester) async {
      final (_, ai) = await open(tester, ItemTags.fromJson(apiTags));

      await tester.enterText(find.widgetWithText(TextFormField, 'Brand'), 'My brand');
      await tester.tap(find.text('Fill in from photos'));
      await tester.pumpAndSettle();

      expect(ai.calls, 1);
      expect(find.text('Filled in from your photos — please check'), findsOneWidget);
      expect(field(tester, 'Name'), 'Navy short sleeve shirt');
      expect(field(tester, 'Size'), '40');
      expect(field(tester, 'Brand'), 'My brand', reason: 'user-typed fields are left alone');
      expect(find.text('navy (main)'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(field(tester, 'Name'), 'Shirt');
      expect(field(tester, 'Size'), '');
      expect(find.text('white (main)'), findsOneWidget);
    });

    testWidgets('says so when the photo is not clothing', (tester) async {
      await open(tester, const ItemTags(isClothing: false, name: 'Cat'));
      await tester.tap(find.text('Fill in from photos'));
      await tester.pumpAndSettle();
      expect(find.text('This doesn\'t look like clothing'), findsOneWidget);
      expect(field(tester, 'Name'), 'Shirt');
    });

    testWidgets('shows the sign-in message for guests', (tester) async {
      await open(tester, const TaggingException(TaggingFailure.signInRequired, 'Sign in to use this.'));
      await tester.tap(find.text('Fill in from photos'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to use this.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('saves material and clears a removed brand', (tester) async {
      final (store, _) = await open(tester, ItemTags.fromJson(apiTags), brand: 'Old brand');
      await tester.enterText(find.widgetWithText(TextFormField, 'Brand'), '');
      await tester.enterText(find.widgetWithText(TextFormField, 'Material'), '100% linen');
      final save = find.text('Save item');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Wardrobe'), findsOneWidget);
      final saved = WardrobeItem.fromJson(store.get(Collection.items, 'i1')!);
      expect(saved.brand, isNull);
      expect(saved.material, '100% linen');
    });
  });
}
