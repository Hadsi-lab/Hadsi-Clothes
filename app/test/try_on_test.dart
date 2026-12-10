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
      weightKg: 82,
      shape: BodyShape.invertedTriangle,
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
    final sized = BodyProfile.fromJson(p.copyWith(weightKg: 70, shape: BodyShape.hourglass).toJson());
    expect((sized.weightKg, sized.shape), (70, BodyShape.hourglass));
    expect(sized.copyWith(clearWeight: true, clearShape: true).weightKg, isNull);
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

    test('a full-quality picture is preferred over its quick draft', () async {
      final store = await seededStore();
      final svc = TryOnService(store);
      final p = BodyProfile.fromJson(store.get(Collection.profile, 'me')!);
      final k = svc.key(outfit, p, TryOnPose.walking, TryOnScene.park, TryOnAngle.front);
      expect(svc.best(k), isNull);
      await svc.keep(TryOnService.draftKey(k), Uint8List.fromList([1]));
      expect(svc.best(k)!.draft, isTrue);
      expect(svc.latestFront(outfit, p), [1]);
      await svc.keep(k, Uint8List.fromList([2]));
      expect(svc.best(k)!.draft, isFalse);
      expect(svc.best(k)!.image, [2]);
      expect(svc.latestFront(outfit, p), [2]);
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
      weightKg: 65,
      bodyShape: 'pear (hips wider than shoulders)',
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
    expect(meta['weight_kg'], 65);
    expect(meta['body_shape'], startsWith('pear'));
    expect(meta['quality'], 'full');
    expect(meta.containsKey('refine'), isFalse);
    expect((meta['pieces'] as List).single, {'slot': 'Top', 'description': 'Navy shirt', 'colour': 'navy', 'hasPhoto': true});
    for (final field in ['person', 'piece_0', 'reference']) {
      expect(form, contains('name="$field"; filename="$field.jpg"'));
    }
    expect(form, isNot(contains(base64Encode(pixel))), reason: 'photos go as bytes, not base64');
  });

  group('Show on me screen', () {
    Future<FakeTryOn> open(WidgetTester tester, {bool ready = true, bool makeNow = false}) async {
      tester.view.physicalSize = const Size(1200, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = await seededStore(ready: ready);
      final ai = FakeTryOn();
      await tester.pumpWidget(ProviderScope(
        overrides: [localStoreProvider.overrideWithValue(store), aiProvider.overrideWithValue(ai)],
        child: MaterialApp.router(
          routerConfig: GoRouter(routes: [
            GoRoute(path: '/', builder: (_, _) => TryOnScreen(outfit: outfit, makeNow: makeNow)),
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
      expect(first.draft, isTrue, reason: 'a quick draft first');
      expect(first.heightCm, 180);
      expect(first.weightKg, 82);
      expect(first.bodyShape, startsWith('inverted triangle'));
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

      // Sharpen remakes the draft at full quality, matched to it.
      expect(find.text('Quick draft'), findsWidgets);
      await tester.tap(find.text('Sharpen (about 30 s)').first);
      await tester.pumpAndSettle();
      expect(ai.requests, hasLength(3));
      final sharp = ai.requests.last;
      expect((sharp.angle, sharp.draft, sharp.refine), (TryOnAngle.front, false, true));
      expect(sharp.reference, isNotNull);

      // Full screen, with zoom.
      await tester.tap(find.byTooltip('Full screen and zoom').first);
      await tester.pumpAndSettle();
      expect(find.text('Pinch, scroll or double-tap to zoom'), findsOneWidget);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byTooltip('Zoom in or out'));
      await tester.pumpAndSettle();
      final zoom = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer)).transformationController!;
      expect(zoom.value.getMaxScaleOnAxis(), closeTo(2.5, 0.01));
    });

    testWidgets('opened from "See it on you", the front picture starts straight away', (tester) async {
      final ai = await open(tester, makeNow: true);
      expect(ai.requests.single.angle, TryOnAngle.front);
    });

    testWidgets('swipe a piece to one you own or one to buy, then save the outfit', (tester) async {
      final ai = await open(tester);
      // Shoes are a piece to buy, so that tab is open; the top is owned.
      expect(find.text('Yours (1)'), findsWidgets);
      final brogues = find.text('Brown leather brogues');
      await tester.scrollUntilVisible(brogues, 200,
          scrollable: find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first);
      await tester.tap(brogues);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Make picture').first);
      await tester.tap(find.text('Make picture').first);
      await tester.pumpAndSettle();
      final wearing = ai.requests.single.pieces.map((p) => p.description).toList();
      expect(wearing, containsAll(['Navy linen shirt', 'Brown leather brogues']));
      expect(wearing, isNot(contains('Tan suede loafers')));

      await tester.tap(find.text('Save outfit'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(TryOnScreen)));
      final saved = container.read(outfitsProvider).single;
      expect(saved.missing.single.description, 'Brown leather brogues');
      expect(saved.items[OutfitSlot.top], 'shirt');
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
