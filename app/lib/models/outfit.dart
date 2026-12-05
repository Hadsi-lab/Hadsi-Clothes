import 'catalog.dart';
import 'outfit_context.dart';

/// A piece an outfit needs that the user doesn't own.
class MissingPiece {
  const MissingPiece({required this.slot, required this.description, this.colour});
  final OutfitSlot slot;
  final String description;
  final String? colour;

  Map<String, dynamic> toJson() => {'slot': slot.name, 'description': description, 'colour': colour};

  factory MissingPiece.fromJson(Map<String, dynamic> j) => MissingPiece(
        slot: OutfitSlot.fromName(j['slot'] as String),
        description: j['description'] as String,
        colour: j['colour'] as String?,
      );
}

enum OutfitSource { suggested, manual }

class Outfit {
  Outfit({
    required this.id,
    required this.items,
    this.missing = const [],
    this.context = const OutfitContext(),
    this.source = OutfitSource.suggested,
    this.reason = '',
    this.score = 0,
    this.rating,
    this.tags = const [],
    this.saved = false,
    this.name,
    this.wornDates = const [],
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now().toUtc();

  final String id;

  /// Slot → wardrobe item id.
  final Map<OutfitSlot, String> items;
  final List<MissingPiece> missing;
  final OutfitContext context;
  final OutfitSource source;
  final String reason;
  final double score;

  /// 1–5 stars, null if not rated.
  final int? rating;
  final List<String> tags;
  final bool saved;
  final String? name;
  final List<DateTime> wornDates;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get title => name ?? '${context.event.label} outfit';

  Outfit copyWith({
    Map<OutfitSlot, String>? items,
    List<MissingPiece>? missing,
    String? reason,
    int? rating,
    List<String>? tags,
    bool? saved,
    String? name,
    List<DateTime>? wornDates,
    OutfitSource? source,
  }) =>
      Outfit(
        id: id,
        items: items ?? this.items,
        missing: missing ?? this.missing,
        context: context,
        source: source ?? this.source,
        reason: reason ?? this.reason,
        score: score,
        rating: rating ?? this.rating,
        tags: tags ?? this.tags,
        saved: saved ?? this.saved,
        name: name ?? this.name,
        wornDates: wornDates ?? this.wornDates,
        createdAt: createdAt,
        updatedAt: DateTime.now().toUtc(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'items': {for (final e in items.entries) e.key.name: e.value},
        'missing': missing.map((m) => m.toJson()).toList(),
        'context': context.toJson(),
        'source': source.name,
        'reason': reason,
        'score': score,
        'rating': rating,
        'tags': tags,
        'saved': saved,
        'name': name,
        'wornDates': wornDates.map((d) => d.toIso8601String()).toList(),
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Outfit.fromJson(Map<String, dynamic> j) => Outfit(
        id: j['id'] as String,
        items: {
          for (final e in (j['items'] as Map).entries) OutfitSlot.fromName(e.key as String): e.value as String,
        },
        missing: [
          for (final m in (j['missing'] as List? ?? const [])) MissingPiece.fromJson(Map<String, dynamic>.from(m as Map)),
        ],
        context: OutfitContext.fromJson(Map<String, dynamic>.from(j['context'] as Map? ?? const {})),
        source: OutfitSource.values.byName((j['source'] as String?) ?? 'suggested'),
        reason: (j['reason'] as String?) ?? '',
        score: (j['score'] as num?)?.toDouble() ?? 0,
        rating: (j['rating'] as num?)?.toInt(),
        tags: List<String>.from(j['tags'] as List? ?? const []),
        saved: (j['saved'] as bool?) ?? false,
        name: j['name'] as String?,
        wornDates: [for (final d in (j['wornDates'] as List? ?? const [])) DateTime.parse(d as String)],
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? j['createdAt'] as String? ?? ''),
      );
}
