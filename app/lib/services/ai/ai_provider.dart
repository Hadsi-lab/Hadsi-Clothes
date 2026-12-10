import 'dart:typed_data';

import '../../models/catalog.dart';
import '../../models/outfit_context.dart';
import '../request_parser.dart';

/// Tags suggested from an item's photos. Every field is a suggestion the user
/// should check; null means "no suggestion".
class ItemTags {
  const ItemTags({
    this.isClothing = true,
    this.name,
    this.category,
    this.colours = const [],
    this.pattern,
    this.formality,
    this.warmth,
    this.waterproof,
    this.activewear,
    this.seasons,
    this.brand,
    this.size,
    this.material,
    this.confidence = TagConfidence.medium,
  });

  /// False when the photos don't show clothing, shoes, a bag or an accessory.
  final bool isClothing;
  final String? name;
  final ItemCategory? category;
  final List<String> colours;
  final ItemPattern? pattern;
  final int? formality;
  final int? warmth;
  final bool? waterproof;
  final bool? activewear;

  /// Empty = all year.
  final List<Season>? seasons;
  final String? brand;
  final String? size;
  final String? material;
  final TagConfidence confidence;

  /// Parses the Wearwise API's `tags` object, ignoring anything unknown.
  factory ItemTags.fromJson(Map<String, dynamic> j) {
    T? pick<T extends Enum>(List<T> values, Object? name) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      return null;
    }

    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    int? level(Object? v) => v is num ? v.toInt().clamp(1, 5) : null;
    final known = {for (final c in kColours) c.name};

    return ItemTags(
      isClothing: j['is_clothing'] != false,
      name: text(j['name']),
      category: pick(ItemCategory.values, j['category']),
      colours: [for (final c in (j['colours'] as List? ?? const [])) if (known.contains(c)) c as String],
      pattern: pick(ItemPattern.values, j['pattern']),
      formality: level(j['formality']),
      warmth: level(j['warmth']),
      waterproof: j['waterproof'] is bool ? j['waterproof'] as bool : null,
      activewear: j['activewear'] is bool ? j['activewear'] as bool : null,
      seasons: j['seasons'] is List
          ? [for (final s in j['seasons'] as List) ?pick(Season.values, s)]
          : null,
      brand: text(j['brand']),
      size: text(j['size']),
      material: text(j['material']),
      confidence: pick(TagConfidence.values, j['confidence']) ?? TagConfidence.medium,
    );
  }
}

enum TagConfidence { low, medium, high }

/// Why an AI feature (photo tagging, Show on me) didn't work, in words the user can act on.
class TaggingException implements Exception {
  const TaggingException(this.reason, this.message);
  final TaggingFailure reason;
  final String message;

  @override
  String toString() => message;
}

enum TaggingFailure { signInRequired, limitReached, badPhoto, offline, failed }

enum TryOnPose {
  standing('Standing'),
  walking('Walking'),
  sitting('Sitting'),
  leaning('Leaning');

  const TryOnPose(this.label);
  final String label;
}

enum TryOnScene {
  studio('Studio (white)'),
  street('Street'),
  cafe('Café'),
  park('Park'),
  beach('Beach'),
  evening('Evening out'),
  office('Office');

  const TryOnScene(this.label);
  final String label;
}

enum TryOnAngle {
  front('Front', 'front'),
  threeQuarter('¾ turn', 'three_quarter'),
  side('Side', 'side'),
  back('Back', 'back');

  const TryOnAngle(this.label, this.wire);
  final String label;
  final String wire;
}

/// One piece of the outfit to show: the user's own photo of it if they have
/// one, otherwise a description such as "Tan suede loafers".
class TryOnPiece {
  const TryOnPiece({required this.slot, required this.description, this.colour, this.photo});
  final String slot;
  final String description;
  final String? colour;
  final Uint8List? photo;
}

/// Everything needed for one "Show on me" picture.
class TryOnRequest {
  const TryOnRequest({
    required this.personPhotos,
    required this.pieces,
    this.pose = TryOnPose.standing,
    this.scene = TryOnScene.studio,
    this.angle = TryOnAngle.front,
    this.reference,
    this.heightCm,
    this.weightKg,
    this.bodyShape,
    this.draft = false,
    this.refine = false,
  });

  /// The user's face and full-body photos (up to 4).
  final List<Uint8List> personPhotos;
  final List<TryOnPiece> pieces;
  final TryOnPose pose;
  final TryOnScene scene;
  final TryOnAngle angle;

  /// An earlier picture of the same outfit and scene, so other angles match it.
  final Uint8List? reference;
  final int? heightCm;
  final int? weightKg;

  /// How the user describes their shape, e.g. "pear (hips wider than shoulders)".
  final String? bodyShape;

  /// A quick, rougher picture (about a third of the time).
  final bool draft;

  /// [reference] is a draft of this same picture, to be remade at full quality.
  final bool refine;
}

/// The AI features Wearwise needs. Any model provider can implement this
/// (Anthropic, OpenAI, Google, on-device models) behind the backend API.
abstract class AiProvider {
  String get name;

  /// Whether [tagItem] can return anything.
  bool get canTagPhotos;

  /// Whether [tryOn] can make pictures.
  bool get canTryOn;

  /// Turn a plain-language request into a structured context.
  Future<OutfitContext> parseRequest(String text, {DateTime? now});

  /// Suggest tags from photos of one item (up to 5 are used). Returns null
  /// when the provider can't tag; throws [TaggingException] when it failed.
  Future<ItemTags?> tagItem(List<Uint8List> photos);

  /// A JPEG of the user wearing the outfit. Throws [TaggingException] on failure.
  Future<Uint8List> tryOn(TryOnRequest request);
}

/// Default provider: no network, rule-based parsing, no photo tagging.
class RuleBasedAi implements AiProvider {
  const RuleBasedAi();

  @override
  String get name => 'Built-in rules';

  @override
  bool get canTagPhotos => false;

  @override
  bool get canTryOn => false;

  @override
  Future<OutfitContext> parseRequest(String text, {DateTime? now}) async =>
      const RequestParser().parse(text, now: now);

  @override
  Future<ItemTags?> tagItem(List<Uint8List> photos) async => null;

  @override
  Future<Uint8List> tryOn(TryOnRequest request) async => throw const TaggingException(
      TaggingFailure.failed, 'Show on me needs the Wearwise server, which isn\'t connected in this version.');
}
