import '../../models/catalog.dart';

/// How sure we are that a store has the product right now.
enum Availability {
  inStock('In stock at this store'),
  soldByStore('Sold by this store, in-store stock unknown'),
  similarUsuallyStocked('Similar style usually stocked');

  const Availability(this.label);
  final String label;
}

class Store {
  const Store({required this.id, required this.name, this.centreId, this.level, this.shopNumber, this.distanceM});
  final String id;
  final String name;
  final String? centreId;
  final String? level;
  final String? shopNumber;
  final int? distanceM;

  String get locationLabel => [
        ?level,
        if (shopNumber != null) 'Shop $shopNumber',
        if (distanceM != null) '${distanceM}m away',
      ].join(' · ');
}

class ShoppingCentre {
  const ShoppingCentre({required this.id, required this.name, required this.suburb});
  final String id;
  final String name;
  final String suburb;
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.store,
    required this.category,
    this.colours = const [],
    this.price,
    this.formality = 3,
    this.availability = Availability.soldByStore,
    this.sizes = const [],
    this.url,
  });
  final String id;
  final String name;
  final Store store;
  final ItemCategory category;
  final List<String> colours;
  final double? price;
  final int formality;
  final Availability availability;
  final List<String> sizes;
  final String? url;
}

/// Where to search.
sealed class SearchArea {
  const SearchArea();
}

class NearMe extends SearchArea {
  const NearMe({required this.lat, required this.lng, required this.radiusM});
  final double lat;
  final double lng;
  final int radiusM;
}

class InCentre extends SearchArea {
  const InCentre(this.centre);
  final ShoppingCentre centre;
}

/// Finds stores and products near the user (docs/DESIGN.md §3.8.1, §5.5).
abstract class StoreDirectory {
  /// True while using sample data instead of live retailer feeds.
  bool get isDemo;

  Future<List<ShoppingCentre>> centres();

  /// The centre the user is standing in, if any.
  Future<ShoppingCentre?> detectCentre(double lat, double lng);

  Future<List<Product>> search(String query, SearchArea area);
}

/// Sample directory with fictional stores, for building and testing the UI
/// until retailer and shopping-centre feeds are connected.
class DemoStoreDirectory implements StoreDirectory {
  const DemoStoreDirectory();

  @override
  bool get isDemo => true;

  static const _centres = [
    ShoppingCentre(id: 'c1', name: 'Harbourside Plaza (demo)', suburb: 'Sydney NSW'),
    ShoppingCentre(id: 'c2', name: 'Riverbank Central (demo)', suburb: 'Melbourne VIC'),
  ];

  static const _stores = [
    Store(id: 's1', name: 'Linen & Loom', centreId: 'c1', level: 'Level 1', shopNumber: '104'),
    Store(id: 's2', name: 'Stride Footwear', centreId: 'c1', level: 'Ground', shopNumber: 'G12'),
    Store(id: 's3', name: 'Northline Menswear', centreId: 'c1', level: 'Level 2', shopNumber: '210'),
    Store(id: 's4', name: 'Bloom Collective', centreId: 'c2', level: 'Level 1', shopNumber: '131'),
    Store(id: 's5', name: 'Basics Co', centreId: 'c2', level: 'Ground', shopNumber: 'G03'),
    Store(id: 's6', name: 'Little Threads Kids', centreId: 'c2', level: 'Level 1', shopNumber: '150'),
  ];

  static Store _s(String id) => _stores.firstWhere((s) => s.id == id);

  static final _products = [
    Product(id: 'p1', name: 'White linen shirt', store: _s('s1'), category: ItemCategory.top, colours: ['white'], price: 79.95, formality: 3, availability: Availability.inStock, sizes: ['S', 'M', 'L', 'XL']),
    Product(id: 'p2', name: 'Navy linen trousers', store: _s('s1'), category: ItemCategory.bottom, colours: ['navy'], price: 99.00, formality: 3, sizes: ['30', '32', '34', '36']),
    Product(id: 'p3', name: 'Tan leather belt', store: _s('s3'), category: ItemCategory.accessory, colours: ['tan'], price: 59.00, formality: 4, availability: Availability.inStock),
    Product(id: 'p4', name: 'Brown suede loafers', store: _s('s2'), category: ItemCategory.shoes, colours: ['brown'], price: 159.00, formality: 4, sizes: ['8', '9', '10', '11']),
    Product(id: 'p5', name: 'Black block-heel sandals', store: _s('s2'), category: ItemCategory.shoes, colours: ['black'], price: 119.00, formality: 3, availability: Availability.inStock, sizes: ['6', '7', '8', '9']),
    Product(id: 'p6', name: 'White leather sneakers', store: _s('s2'), category: ItemCategory.shoes, colours: ['white'], price: 129.00, formality: 2, availability: Availability.inStock, sizes: ['7', '8', '9', '10', '11']),
    Product(id: 'p7', name: 'Navy suit jacket', store: _s('s3'), category: ItemCategory.outerwear, colours: ['navy'], price: 299.00, formality: 5, sizes: ['36', '38', '40', '42']),
    Product(id: 'p8', name: 'Light blue oxford shirt', store: _s('s3'), category: ItemCategory.top, colours: ['light blue'], price: 89.00, formality: 4, availability: Availability.inStock),
    Product(id: 'p9', name: 'Floral midi dress', store: _s('s4'), category: ItemCategory.onePiece, colours: ['pink'], price: 149.00, formality: 3, sizes: ['6', '8', '10', '12', '14']),
    Product(id: 'p10', name: 'Black wrap dress', store: _s('s4'), category: ItemCategory.onePiece, colours: ['black'], price: 169.00, formality: 4, availability: Availability.similarUsuallyStocked),
    Product(id: 'p11', name: 'Beige trench coat', store: _s('s4'), category: ItemCategory.outerwear, colours: ['beige'], price: 229.00, formality: 4),
    Product(id: 'p12', name: 'Grey crew-neck tee', store: _s('s5'), category: ItemCategory.top, colours: ['grey'], price: 19.95, formality: 1, availability: Availability.inStock),
    Product(id: 'p13', name: 'Denim jacket', store: _s('s5'), category: ItemCategory.outerwear, colours: ['denim'], price: 89.95, formality: 2),
    Product(id: 'p14', name: 'Kids waterproof rain jacket', store: _s('s6'), category: ItemCategory.outerwear, colours: ['yellow'], price: 49.95, formality: 1, availability: Availability.inStock, sizes: ['4', '6', '8', '10']),
    Product(id: 'p15', name: 'Kids canvas sneakers', store: _s('s6'), category: ItemCategory.shoes, colours: ['navy'], price: 34.95, formality: 1),
  ];

  @override
  Future<List<ShoppingCentre>> centres() async => _centres;

  @override
  Future<ShoppingCentre?> detectCentre(double lat, double lng) async => null;

  @override
  Future<List<Product>> search(String query, SearchArea area) async {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.length > 1).toList();
    final inArea = _products.where((p) => switch (area) {
          InCentre(:final centre) => p.store.centreId == centre.id,
          NearMe() => true,
        });
    final scored = <(Product, int)>[];
    for (final p in inArea) {
      final haystack = '${p.name} ${p.category.label} ${p.colours.join(' ')} ${p.store.name}'.toLowerCase();
      final hits = words.where(haystack.contains).length;
      if (words.isEmpty || hits > 0) scored.add((p, hits));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final s in scored) s.$1];
  }
}
