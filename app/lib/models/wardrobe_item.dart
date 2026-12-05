import 'catalog.dart';

enum ItemStatus { active, repair, outgrown, donated }

/// A piece of clothing, footwear or accessory the user owns.
class WardrobeItem {
  WardrobeItem({
    required this.id,
    required this.name,
    required this.category,
    this.profileId = 'me',
    this.colours = const [],
    this.pattern = ItemPattern.plain,
    this.formality = 3,
    this.warmth = 2,
    this.waterproof = false,
    this.activewear = false,
    this.seasons = const [],
    this.brand,
    this.size,
    this.material,
    this.photoIds = const [],
    this.favourite = false,
    this.status = ItemStatus.active,
    this.wornDates = const [],
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now().toUtc();

  final String id;
  final String profileId;
  final String name;
  final ItemCategory category;
  final List<String> colours;
  final ItemPattern pattern;

  /// 1 = very casual, 5 = black tie.
  final int formality;

  /// 1 = for hot weather, 5 = for cold weather.
  final int warmth;
  final bool waterproof;

  /// Sports or gym wear.
  final bool activewear;

  /// Empty means all seasons.
  final List<Season> seasons;
  final String? brand;
  final String? size;

  /// Fabric, e.g. '100% linen'.
  final String? material;
  final List<String> photoIds;
  final bool favourite;
  final ItemStatus status;
  final List<DateTime> wornDates;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isActive => status == ItemStatus.active;

  DateTime? get lastWorn =>
      wornDates.isEmpty ? null : wornDates.reduce((a, b) => a.isAfter(b) ? a : b);

  WardrobeItem copyWith({
    String? name,
    ItemCategory? category,
    List<String>? colours,
    ItemPattern? pattern,
    int? formality,
    int? warmth,
    bool? waterproof,
    bool? activewear,
    List<Season>? seasons,
    String? brand,
    String? size,
    String? material,
    List<String>? photoIds,
    bool? favourite,
    ItemStatus? status,
    List<DateTime>? wornDates,
  }) =>
      WardrobeItem(
        id: id,
        profileId: profileId,
        name: name ?? this.name,
        category: category ?? this.category,
        colours: colours ?? this.colours,
        pattern: pattern ?? this.pattern,
        formality: formality ?? this.formality,
        warmth: warmth ?? this.warmth,
        waterproof: waterproof ?? this.waterproof,
        activewear: activewear ?? this.activewear,
        seasons: seasons ?? this.seasons,
        brand: brand ?? this.brand,
        size: size ?? this.size,
        material: material ?? this.material,
        photoIds: photoIds ?? this.photoIds,
        favourite: favourite ?? this.favourite,
        status: status ?? this.status,
        wornDates: wornDates ?? this.wornDates,
        createdAt: createdAt,
        updatedAt: DateTime.now().toUtc(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'profileId': profileId,
        'name': name,
        'category': category.name,
        'colours': colours,
        'pattern': pattern.name,
        'formality': formality,
        'warmth': warmth,
        'waterproof': waterproof,
        'activewear': activewear,
        'seasons': seasons.map((s) => s.name).toList(),
        'brand': brand,
        'size': size,
        'material': material,
        'photoIds': photoIds,
        'favourite': favourite,
        'status': status.name,
        'wornDates': wornDates.map((d) => d.toIso8601String()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory WardrobeItem.fromJson(Map<String, dynamic> j) => WardrobeItem(
        id: j['id'] as String,
        profileId: (j['profileId'] as String?) ?? 'me',
        name: j['name'] as String,
        category: ItemCategory.fromName(j['category'] as String),
        colours: List<String>.from(j['colours'] as List? ?? const []),
        pattern: ItemPattern.values.byName((j['pattern'] as String?) ?? 'plain'),
        formality: (j['formality'] as num?)?.toInt() ?? 3,
        warmth: (j['warmth'] as num?)?.toInt() ?? 2,
        waterproof: (j['waterproof'] as bool?) ?? false,
        activewear: (j['activewear'] as bool?) ?? false,
        seasons: [for (final s in (j['seasons'] as List? ?? const [])) Season.values.byName(s as String)],
        brand: j['brand'] as String?,
        size: j['size'] as String?,
        material: j['material'] as String?,
        photoIds: List<String>.from(j['photoIds'] as List? ?? const []),
        favourite: (j['favourite'] as bool?) ?? false,
        status: ItemStatus.values.byName((j['status'] as String?) ?? 'active'),
        wornDates: [for (final d in (j['wornDates'] as List? ?? const [])) DateTime.parse(d as String)],
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
      );
}
