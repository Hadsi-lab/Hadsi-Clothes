import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:wearwise/data/local_store.dart';
import 'package:wearwise/data/repositories.dart';
import 'package:wearwise/features/wardrobe/product_import_screen.dart';
import 'package:wearwise/models/catalog.dart';
import 'package:wearwise/models/outfit_context.dart';
import 'package:wearwise/services/ai/ai_provider.dart';
import 'package:wearwise/services/ai/backend_ai.dart';
import 'package:wearwise/services/product_import.dart';
import 'package:wearwise/services/providers.dart';

final jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 12)));

const tee = ShopProduct(
  url: 'https://www.uniqlo.com/au/en/products/E465185-000/00',
  name: 'Oversized Crew Neck T-Shirt',
  brand: 'Uniqlo',
  category: ItemCategory.top,
  colours: [ShopColour('Black', 'https://img/black.jpg'), ShopColour('Off White', 'https://img/white.jpg'), ShopColour('Olive', null)],
  sizes: ['S', 'M', 'L'],
  images: ['https://img/main.jpg'],
);

class FakeShop implements AiProvider, ProductReader {
  final asked = <String>[];
  int tagged = 0;
  @override
  String get name => 'fake';
  @override
  bool get canTagPhotos => true;
  @override
  bool get canTryOn => false;
  @override
  Future<OutfitContext> parseRequest(String text, {DateTime? now}) async => const OutfitContext();
  @override
  Future<ItemTags?> tagItem(List<Uint8List> photos) async {
    tagged++;
    return const ItemTags(formality: 2, warmth: 1, seasons: [Season.summer], material: 'Cotton');
  }

  @override
  Future<Uint8List> tryOn(TryOnRequest request) => throw UnimplementedError();
  @override
  Future<ShopProduct> readProduct(String url) async => tee;
  @override
  Future<Uint8List> productImage(String url) async {
    asked.add(url);
    return jpeg;
  }
}

void main() {
  test('shop colour names map to the palette', () {
    expect(paletteColour('09 BLACK'), 'black');
    expect(paletteColour('Light Blue'), 'light blue');
    expect(paletteColour('Off White'), 'cream');
    expect(paletteColour('Heather Grey'), 'grey');
    expect(paletteColour('Charcoal'), 'grey');
    expect(paletteColour('Mystery'), isNull);
  });

  test('product JSON from the server', () {
    final p = ShopProduct.fromJson({
      'url': 'u', 'name': 'Tee', 'brand': null, 'category': 'top',
      'colours': [{'name': 'Navy', 'image': 'https://i/n.jpg'}, {'name': 'Red', 'image': null}, 'junk'],
      'sizes': ['S', 1], 'images': ['https://i/main.jpg'],
    });
    expect(p.category, ItemCategory.top);
    expect(p.colours.map((c) => c.name), ['Navy', 'Red']);
    expect(p.sizes, ['S']);
    expect(p.imageFor('Navy'), 'https://i/n.jpg');
    expect(p.imageFor('Red'), 'https://i/main.jpg');
    expect(ShopProduct.fromJson({'name': 'x', 'category': 'hat'}).category, isNull);
  });

  test('BackendAi reads products and pictures through the server', () async {
    final paths = <String>[];
    final ai = BackendAi(
      baseUrl: 'https://api.test',
      credentials: ({bool forceRefresh = false}) async => (token: 't', provider: 'google'),
      client: MockClient((r) async {
        paths.add('${r.url.path} ${jsonDecode(r.body)['url']}');
        if (r.url.path == '/v1/product') {
          return http.Response(jsonEncode({'product': {'url': 'u', 'name': 'Tee', 'colours': [], 'sizes': []}}), 200);
        }
        if (r.url.path == '/v1/product-image') return http.Response.bytes([1, 2, 3], 200);
        return http.Response(jsonEncode({'detail': 'The shop\'s page didn\'t open'}), 502);
      }),
    );
    expect((await ai.readProduct('https://shop/p')).name, 'Tee');
    expect(await ai.productImage('https://shop/i.jpg'), [1, 2, 3]);
    expect(paths, ['/v1/product https://shop/p', '/v1/product-image https://shop/i.jpg']);
  });

  test('each owned colour becomes an item with its own picture, size and tags', () async {
    final store = MemoryLocalStore();
    final shop = FakeShop();
    final c = ProviderContainer(overrides: [localStoreProvider.overrideWithValue(store), aiProvider.overrideWithValue(shop)]);
    addTearDown(c.dispose);
    final items = await c.read(productImporterProvider).add(tee, const [
      OwnedVariant('Black', size: 'M'),
      OwnedVariant('Off White', size: 'L'),
      OwnedVariant('Olive'),
    ]);
    expect(items.map((i) => i.name), [
      'Black oversized Crew Neck T-Shirt',
      'Off White oversized Crew Neck T-Shirt',
      'Olive oversized Crew Neck T-Shirt',
    ]);
    expect(items.map((i) => i.colours.single), ['black', 'cream', 'olive']);
    expect(items.map((i) => i.size), ['M', 'L', null]);
    expect(items.every((i) => i.brand == 'Uniqlo' && i.category == ItemCategory.top), isTrue);
    expect(items.every((i) => i.photoIds.length == 1), isTrue);
    expect(shop.asked, ['https://img/black.jpg', 'https://img/white.jpg', 'https://img/main.jpg']);
    expect(shop.tagged, 1, reason: 'tagged once, used for every colour');
    expect(items.every((i) => i.warmth == 1 && i.material == 'Cotton'), isTrue);
    expect(c.read(wardrobeProvider), hasLength(3));
  });

  testWidgets('pick colours and sizes on the import screen', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = MemoryLocalStore();
    final shop = FakeShop();
    await tester.pumpWidget(ProviderScope(
      overrides: [localStoreProvider.overrideWithValue(store), aiProvider.overrideWithValue(shop)],
      child: MaterialApp.router(
        routerConfig: GoRouter(initialLocation: '/wardrobe/import', routes: [
          GoRoute(path: '/wardrobe', builder: (_, _) => const Text('Wardrobe'), routes: [
            GoRoute(path: 'import', builder: (_, _) => const ProductImportScreen()),
            GoRoute(path: 'add', builder: (_, _) => const Text('Add')),
          ]),
        ]),
      ),
    ));
    await tester.enterText(find.byType(TextField), tee.url);
    await tester.tap(find.text('Find'));
    await tester.pumpAndSettle();
    expect(find.text('Which colours do you own?'), findsOneWidget);
    expect(find.text('Oversized Crew Neck T-Shirt'), findsOneWidget);

    await tester.tap(find.text('Black'));
    await tester.tap(find.text('Off White'));
    await tester.pumpAndSettle();
    expect(find.text('Add 2 items to wardrobe'), findsOneWidget);
    // Sizes: one row per owned colour.
    await tester.tap(find.widgetWithText(ChoiceChip, 'M').first);
    await tester.tap(find.widgetWithText(ChoiceChip, 'L').last);
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      await tester.tap(find.text('Add 2 items to wardrobe'));
      for (var i = 0; i < 50 && store.all(Collection.items).length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await tester.pumpAndSettle();
    final sizes = {for (final j in store.all(Collection.items).values) j['name']: j['size']};
    expect(sizes, {'Black oversized Crew Neck T-Shirt': 'M', 'Off White oversized Crew Neck T-Shirt': 'L'});
    expect(find.text('Wardrobe'), findsOneWidget);
  });
}
