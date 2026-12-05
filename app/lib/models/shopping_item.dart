import 'catalog.dart';

enum ShoppingKind { product, generic }

enum ShoppingStatus { toBuy, bought, dropped }

/// A specific product at a store.
class ProductRef {
  const ProductRef({required this.storeName, required this.productName, this.price, this.url, this.productId});
  final String storeName;
  final String productName;
  final double? price;
  final String? url;
  final String? productId;

  Map<String, dynamic> toJson() =>
      {'storeName': storeName, 'productName': productName, 'price': price, 'url': url, 'productId': productId};

  factory ProductRef.fromJson(Map<String, dynamic> j) => ProductRef(
        storeName: j['storeName'] as String,
        productName: j['productName'] as String,
        price: (j['price'] as num?)?.toDouble(),
        url: j['url'] as String?,
        productId: j['productId'] as String?,
      );
}

/// An entry on the shopping list: a specific product or a general need.
class ShoppingItem {
  ShoppingItem({
    required this.id,
    required this.description,
    this.kind = ShoppingKind.generic,
    this.profileId = 'me',
    this.category,
    this.colour,
    this.size,
    this.budgetMax,
    this.priority = 2,
    this.neededBy,
    this.outfitIds = const [],
    this.status = ShoppingStatus.toBuy,
    this.product,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now().toUtc();

  final String id;
  final String profileId;
  final ShoppingKind kind;
  final String description;
  final ItemCategory? category;
  final String? colour;
  final String? size;
  final double? budgetMax;

  /// 1 = high, 3 = low.
  final int priority;
  final DateTime? neededBy;

  /// Outfits this item would complete.
  final List<String> outfitIds;
  final ShoppingStatus status;
  final ProductRef? product;
  final DateTime createdAt;
  final DateTime updatedAt;

  ShoppingItem copyWith({
    String? description,
    ItemCategory? category,
    String? colour,
    String? size,
    double? budgetMax,
    int? priority,
    DateTime? neededBy,
    List<String>? outfitIds,
    ShoppingStatus? status,
  }) =>
      ShoppingItem(
        id: id,
        profileId: profileId,
        kind: kind,
        description: description ?? this.description,
        category: category ?? this.category,
        colour: colour ?? this.colour,
        size: size ?? this.size,
        budgetMax: budgetMax ?? this.budgetMax,
        priority: priority ?? this.priority,
        neededBy: neededBy ?? this.neededBy,
        outfitIds: outfitIds ?? this.outfitIds,
        status: status ?? this.status,
        product: product,
        createdAt: createdAt,
        updatedAt: DateTime.now().toUtc(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'kind': kind.name,
        'description': description,
        'category': category?.name,
        'colour': colour,
        'size': size,
        'budgetMax': budgetMax,
        'priority': priority,
        'neededBy': neededBy?.toIso8601String(),
        'outfitIds': outfitIds,
        'status': status.name,
        'product': product?.toJson(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory ShoppingItem.fromJson(Map<String, dynamic> j) => ShoppingItem(
        id: j['id'] as String,
        profileId: (j['profileId'] as String?) ?? 'me',
        kind: ShoppingKind.values.byName((j['kind'] as String?) ?? 'generic'),
        description: j['description'] as String,
        category: j['category'] == null ? null : ItemCategory.fromName(j['category'] as String),
        colour: j['colour'] as String?,
        size: j['size'] as String?,
        budgetMax: (j['budgetMax'] as num?)?.toDouble(),
        priority: (j['priority'] as num?)?.toInt() ?? 2,
        neededBy: j['neededBy'] == null ? null : DateTime.tryParse(j['neededBy'] as String),
        outfitIds: List<String>.from(j['outfitIds'] as List? ?? const []),
        status: ShoppingStatus.values.byName((j['status'] as String?) ?? 'toBuy'),
        product: j['product'] == null ? null : ProductRef.fromJson(Map<String, dynamic>.from(j['product'] as Map)),
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
      );
}
