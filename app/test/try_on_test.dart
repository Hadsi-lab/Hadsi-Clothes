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
import 'package:wearwise/features/try_on/try_on_screen.dart';
import 'package:wearwise/models/body_profile.dart';
import 'package:wearwise/models/catalog.dart';
import 'package:wearwise/models/outfit.dart';
import 'package:wearwise/models/outfit_context.dart';
import 'package:wearwise/models/wardrobe_item.dart';
import 'package:wearwise/services/ai/ai_provider.dart';
import 'package:wearwise/services/ai/backend_ai.dart';
import 'package:wearwise/services/ideas/idea_catalogue.dart';
import 'package:wearwise/services/providers.dart';
import 'package:wearwise/services/try_on.dart';

final pixel = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

final outfit = Outfit(
  id: 'o1',
  items: {OutfitSlot.top: 'shirt'},
  missing: const [MissingPiece(slot: OutfitSlot.shoes, description: 'Tan suede loafers', colour: 'tan')],
  context: const OutfitContext(event: EventType.lunch),
);

Future<MemoryLocalStore> seededStore({bool ready = true}) async {
  final store = MemoryLocalStore();
  await store.putPhoto('shirt-photo', pixel);
  final shirt = WardrobeItem(
    id: 'shirt',
    name: 'Navy linen shirt',
    category: ItemCategory.top,
    colours: ['navy'],
    photoIds: ['shirt-photo'],
  );
  await store.put(Collection.items, shirt.id, shirt.toJson());
  if (ready) {
    await store.putPhoto('face', pixel);
    await store.putPhoto('body', pixel);
    final p = BodyProfile(
      style: StyleAudience.menswear,
      heightCm: 180,
      tryOnConsentAt: DateTime.utc(2026, 12, 1),
      photos: const [
        ProfilePhoto(id: 'face', kind: ProfilePhotoKind.face),
        ProfilePhoto(id: 'body', kind: ProfilePhotoKind.body),
      ],
    );
    await store.put(Collection.profile, BodyProfile.id, p.toJson());
  }
  return store;
}

class FakeTryOn implements AiProvider {
  final requests = <TryOnRequest>[];
  @override
  String get name => 'fake';
  @override
  bool get canTagPhotos => false;
  @override
  bool get canTryOn => true;
  @override
  Future<OutfitContext> parseRequest(String text, {DateTime? now}) async => const OutfitContext();
  @override
  Future<ItemTags?> tagItem(List<Uint8List> photos) async => null;
  @override
  Future<Uint8List> tryOn(TryOnRequest request) async {
    requests.add(request);
    return pixel;
  }
}

void main() {
  test('body profile round-trips and knows when try-on is ready', () {
    final p = BodyProfile(
      style: StyleAudience.womenswear,
      heightCm: 165,
      tryOnConsentAt: DateTime.utc(2026, 1, 1),
      photos: const [ProfilePhoto(id: 'a', kind: ProfilePhotoKind.face)],
    );
    final back = BodyProfile.fromJson(p.toJson());
    expect(back.style, StyleAudience.womenswear);
    expect(back.heightCm, 165);
    expect(back.readyForTryOn, isFalse, reason: 'needs a body photo too');
    final full = back.copyWith(photos: [...back.photos, const ProfilePhoto(id: 'b', kind: ProfilePhotoKind.body)]);
    expect(full.readyForTryOn, isTrue);
    expect(full.copyWith(withdrawConsent: true).readyForTryOn, isFalse);
  });

  group('TryOnService', () {
    test('sends owned pieces with their photo and missing pieces as descriptions', () async {
      final store = await seededStore();
      final svc = TryOnService(store);
      final wardrobe = [WardrobeItem.fromJson(store.get(Collection.items, 'shirt')!)];
      final pieces = svc.pieces(outfit, wardrobe);
      expect(pieces.map((p) => p.description), ['Navy linen shirt', 'Tan suede loafers']);
      expect(pieces.first.photo, isNotNull);
      expect(pieces.last.photo, isNull);
      final profile = BodyProfile.fromJson(store.get(Collection.profile, 'me')!);
      expect(svc.personPhotos(profile), hasLength(2));
    });

    test('keys change with pose, scene and angle; pictures are kept and capped', () async {
      final store = await seededStore();
      final svc = TryOnService(store);
      final p = BodyProfile.fromJson(store.get(Collection.profile, 'me')!);
      final a = svc.key(outfit, p, TryOnPose.standing, TryOnScene.studio, TryOnAngle.front);
      expect(a, svc.key(outfit, p, TryOnPose.standing, TryOnScene.studio, TryOnAngle.front));
      expect(a, isNot(svc.key(outfit, p, TryOnPose.sitting, TryOnScene.studio, TryOnAngle.front)));
      expect(a, isNot(svc.key(outfit, p, TryOnPose.standing, TryOnScene.park, TryOnAngle.front)));
      expect(a, isNot(svc.key(outfit, p, TryOnPose.standing, TryOnScene.studio, TryOnAngle.back)));

      for (var i = 0; i < TryOnService.maxKept + 5; i++) {
        await svc.keep('render-$i', pixel);
      }
      expect(svc.cached('render-0'), isNull);
      expect(svc.cached('render-${TryOnService.maxKept + 4}'), isNotNull);
      await svc.clear();
      expect(store.photoIds().where((id) => id.startsWith('render-')), isEmpty);
    });
  });

  test('BackendAi.tryOn uploads photos as files with the outfit, pose, scene and angle', () async {
    late http.Request sent;
    final ai = BackendAi(
      baseUrl: 'https://api.test',
      credentials: ({bool forceRefresh = false}) async => (token: 't', provider: 'google'),
      client: MockClient((r) async {
        sent = r;
        return http.Response(jsonEncode({'image': base64Encode([1, 2]), 'model': 'm'}), 200);
      }),
    );
    final img = await ai.tryOn(TryOnRequest(
      personPhotos: [pixel],
      pieces: [TryOnPiece(slot: 'Top', description: 'Navy shirt', colour: 'navy', photo: pixel)],
      pose: TryOnPose.walking,
      scene: TryOnScene.cafe,
      angle: TryOnAngle.threeQuarter,
      reference: pixel,
      heightCm: 170,
    ));
    expect(img, [1, 2]);
    expect(sent.url.path, '/v1/try-on');
    expect(sent.headers['content-type'], startsWith('multipart/form-data'));
    expect(sent.headers['authorization'], 'Bearer t');
    final form = latin1.decode(sent.bodyBytes);
    final meta = jsonDecode(RegExp(r'name="meta"\r\n(?:.*\r\n)*?\r\n(.*)\r\n').firstMatch(form)!.group(1)!) as Map;
    expect(meta['pose'], 'walking');
    expect(meta['scene'], 'cafe');
    expect(meta['angle'], 'three_quarter');
    expect(meta['consent'], isTrue);
    expect(meta['height_cm'], 170);
    expect((meta['pieces'] as List).single, {'slot': 'Top', 'description': 'Navy shirt', 'colour': 'navy', 'hasPhoto': true});
    for (final field in ['person', 'piece_0', 'reference']) {
      expect(form, contains('name="$field"; filename="$field.jpg"'));
    }
    expect(form, isNot(contains(base64Encode(pixel))), reason: 'photos go as bytes, not base64');
  });

  group('Show on me screen', () {
    Future<FakeTryOn> open(WidgetTester tester, {bool ready = true}) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = await seededStore(ready: ready);
      final ai = FakeTryOn();
      await tester.pumpWidget(ProviderScope(
        overrides: [localStoreProvider.overrideWithValue(store), aiProvider.overrideWithValue(ai)],
        child: MaterialApp.router(
          routerConfig: GoRouter(routes: [
            GoRoute(path: '/', builder: (_, _) => TryOnScreen(outfit: outfit)),
            GoRoute(path: '/profile', builder: (_, _) => const Text('Profile')),
          ]),
        ),
      ));
      await tester.pumpAndSettle();
      return ai;
    }

    testWidgets('makes the front, then other angles match it', (tester) async {
      final ai = await open(tester);
      await tester.tap(find.text('Sitting'));
      await tester.tap(find.text('Café'));
      await tester.pump();
      await tester.tap(find.text('Make picture').first);
      await tester.pumpAndSettle();
      expect(ai.requests, hasLength(1));
      final first = ai.requests.single;
      expect(first.pose, TryOnPose.sitting);
      expect(first.scene, TryOnScene.cafe);
      expect(first.angle, TryOnAngle.front);
      expect(first.reference, isNull);
      expect(first.heightCm, 180);
      expect(first.pieces.map((p) => p.description), contains('Tan suede loafers'));

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(ai.requests, hasLength(2), reason: 'turning makes the new angle straight away');
      expect(ai.requests.last.angle, TryOnAngle.back);
      expect(ai.requests.last.reference, isNotNull);

      // Pictures are kept: turning back to the front costs nothing.
      await tester.tap(find.text('Front'));
      await tester.pumpAndSettle();
      expect(ai.requests, hasLength(2));
    });

    testWidgets('asks for photos when the profile is not ready', (tester) async {
      final ai = await open(tester, ready: false);
      expect(find.text('Add my photos'), findsOneWidget);
      final make = tester.widget<FilledButton>(find.ancestor(of: find.text('Make picture').first, matching: find.byWidgetPredicate((w) => w is FilledButton)));
      expect(make.onPressed, isNull);
      await tester.tap(find.text('Add my photos'));
      await tester.pumpAndSettle();
      expect(find.text('Profile'), findsOneWidget);
      expect(ai.requests, isEmpty);
    });
  });
}
