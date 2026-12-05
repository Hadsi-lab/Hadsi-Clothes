import 'package:flutter_test/flutter_test.dart';
import 'package:wearwise/models/catalog.dart';
import 'package:wearwise/models/outfit.dart';
import 'package:wearwise/models/outfit_context.dart';
import 'package:wearwise/models/shopping_item.dart';
import 'package:wearwise/models/wardrobe_item.dart';
import 'package:wearwise/services/shop/store_directory.dart';
import 'package:wearwise/services/shop/wardrobe_match.dart';

void main() {
  test('models survive a JSON round trip', () {
    final item = WardrobeItem(
      id: 'a',
      name: 'Shirt',
      category: ItemCategory.top,
      colours: ['white', 'navy'],
      pattern: ItemPattern.striped,
      seasons: [Season.summer],
      activewear: true,
      wornDates: [DateTime(2026, 1, 1)],
    );
    final back = WardrobeItem.fromJson(item.toJson());
    expect(back.toJson(), item.toJson());

    final outfit = Outfit(
      id: 'o',
      items: {OutfitSlot.top: 'a'},
      missing: const [MissingPiece(slot: OutfitSlot.shoes, description: 'Shoes', colour: 'black')],
      context: OutfitContext(event: EventType.picnic, date: DateTime(2026, 12, 5), temperatureC: 20, rain: false),
      rating: 4,
    );
    expect(Outfit.fromJson(outfit.toJson()).toJson(), outfit.toJson());

    final shop = ShoppingItem(
      id: 's',
      description: 'Belt',
      kind: ShoppingKind.product,
      product: const ProductRef(storeName: 'X', productName: 'Belt', price: 10, productId: 'p'),
    );
    expect(ShoppingItem.fromJson(shop.toJson()).toJson(), shop.toJson());
  });

  group('demo store search', () {
    const dir = DemoStoreDirectory();

    test('centre search only returns that centre', () async {
      final centres = await dir.centres();
      final results = await dir.search('shirt', InCentre(centres.first));
      expect(results, isNotEmpty);
      expect(results.every((p) => p.store.centreId == centres.first.id), isTrue);
      expect(results.first.name, contains('shirt'));
    });
  });

  group('wardrobe match', () {
    final wardrobe = [
      WardrobeItem(id: 'w1', name: 'Navy chinos', category: ItemCategory.bottom, colours: ['navy'], formality: 3),
      WardrobeItem(id: 'w2', name: 'White tee', category: ItemCategory.top, colours: ['white'], formality: 1),
    ];
    final shirt = Product(
      id: 'p1',
      name: 'White linen shirt',
      store: const Store(id: 's', name: 'S'),
      category: ItemCategory.top,
      colours: ['white'],
      formality: 3,
      price: 80,
    );

    test('goes with and similar owned', () {
      final m = WardrobeMatch(wardrobe, const []);
      expect(m.goesWith(shirt).map((i) => i.id), ['w1']);
      expect(m.similarOwned(shirt).map((i) => i.id), ['w2']);
    });

    test('matches generic shopping needs by category, colour and budget', () {
      final list = [
        ShoppingItem(id: 'a', description: 'White top', category: ItemCategory.top, colour: 'white'),
        ShoppingItem(id: 'b', description: 'Cheap top', category: ItemCategory.top, budgetMax: 50),
        ShoppingItem(id: 'c', description: 'Shoes', category: ItemCategory.shoes),
        ShoppingItem(id: 'd', description: 'Top tan or white', category: ItemCategory.top, colour: 'tan or white'),
      ];
      expect(WardrobeMatch(const [], list).listMatches(shirt).map((s) => s.id), ['a', 'd']);
    });
  });
}
