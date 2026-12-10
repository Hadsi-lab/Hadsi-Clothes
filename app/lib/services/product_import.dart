import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repositories.dart';
import '../models/catalog.dart';
import '../models/wardrobe_item.dart';
import 'ai/ai_provider.dart';
import 'photo_cleaner.dart';
import 'providers.dart';

/// One colour a shop sells a product in, with the picture of that colour if the page has one.
class ShopColour {
  const ShopColour(this.name, this.image);
  final String name;
  final String? image;
}

/// A product read from a shop's page (see worker/src/product.ts).
class ShopProduct {
  const ShopProduct({
    required this.url,
    required this.name,
    this.brand,
    this.category,
    this.colours = const [],
    this.sizes = const [],
    this.images = const [],
  });

  final String url;
  final String name;
  final String? brand;
  final ItemCategory? category;
  final List<ShopColour> colours;
  final List<String> sizes;
  final List<String> images;

  factory ShopProduct.fromJson(Map<String, dynamic> j) {
    final cat = j['category'] as String?;
    return ShopProduct(
      url: j['url'] as String? ?? '',
      name: j['name'] as String? ?? 'Item',
      brand: j['brand'] as String?,
      category: cat == null || !ItemCategory.values.any((c) => c.name == cat) ? null : ItemCategory.fromName(cat),
      colours: [
        for (final c in (j['colours'] as List? ?? const []))
          if (c is Map && c['name'] is String) ShopColour(c['name'] as String, c['image'] as String?),
      ],
      sizes: [for (final s in (j['sizes'] as List? ?? const [])) if (s is String) s],
      images: [for (final s in (j['images'] as List? ?? const [])) if (s is String) s],
    );
  }

  /// The best picture for [colour]: its own, else the product's main picture.
  String? imageFor(String colour) {
    for (final c in colours) {
      if (c.name == colour && c.image != null) return c.image;
    }
    return images.isEmpty ? null : images.first;
  }
}

/// Reads shop links. Implemented by the Wearwise server client; null when it isn't connected.
abstract class ProductReader {
  /// Throws [TaggingException] with a message the user can act on.
  Future<ShopProduct> readProduct(String url);

  /// A product picture, through the server (shops don't let the browser download them directly).
  Future<Uint8List> productImage(String url);
}

final productReaderProvider = Provider<ProductReader?>((ref) {
  final ai = ref.watch(aiProvider);
  return ai is ProductReader ? ai as ProductReader : null;
});

const _synonyms = <String, String>{
  'off white': 'cream', 'off-white': 'cream', 'ivory': 'cream', 'natural': 'cream', 'ecru': 'cream', 'oatmeal': 'beige',
  'stone': 'beige', 'sand': 'beige', 'khaki': 'beige', 'camel': 'tan', 'chocolate': 'brown', 'mocha': 'brown',
  'charcoal': 'grey', 'gray': 'grey', 'heather': 'grey', 'slate': 'grey', 'indigo': 'denim', 'wine': 'burgundy',
  'maroon': 'burgundy', 'oxblood': 'burgundy', 'mint': 'green', 'sage': 'green', 'forest': 'green', 'emerald': 'green',
  'lilac': 'purple', 'lavender': 'purple', 'mauve': 'purple', 'mustard': 'yellow', 'coral': 'orange', 'rust': 'orange',
  'sky': 'light blue', 'pale blue': 'light blue', 'baby blue': 'light blue', 'cobalt': 'blue', 'royal': 'blue', 'blush': 'pink',
};

/// The palette colour closest to a shop's colour name ("09 BLACK", "Heather Grey", "Off White"), or null.
String? paletteColour(String shopName) {
  final n = shopName.toLowerCase().replaceFirst(RegExp(r'^\s*\d+\s*'), '');
  // Multi-word shop names first ("off white" is cream, not white), then palette names, then other single words.
  final syn = _synonyms.entries.toList()..sort((a, b) => b.key.length.compareTo(a.key.length));
  for (final e in syn.where((e) => e.key.contains(' ') || e.key.contains('-'))) {
    if (n.contains(e.key)) return e.value;
  }
  final names = [...kColours.map((c) => c.name)]..sort((a, b) => b.length.compareTo(a.length));
  for (final c in names) {
    if (RegExp('\\b$c\\b').hasMatch(n)) return c;
  }
  for (final e in syn) {
    if (RegExp('\\b${e.key}\\b').hasMatch(n)) return e.value;
  }
  return null;
}

/// One colour (and size) the user owns.
class OwnedVariant {
  const OwnedVariant(this.colour, {this.size});
  final String colour;
  final String? size;
}

/// Adds one wardrobe item per owned colour, each with that colour's shop picture.
/// The first picture is tagged by the AI (when available) for warmth, formality and so on.
class ProductImporter {
  ProductImporter(this._ref);
  final Ref _ref;

  Future<List<WardrobeItem>> add(ShopProduct p, List<OwnedVariant> owned, {String? name, ItemCategory? category}) async {
    final reader = _ref.read(productReaderProvider);
    final ai = _ref.read(aiProvider);
    final notifier = _ref.read(wardrobeProvider.notifier);
    final base = (name ?? p.name).trim();
    ItemTags? tags;
    final out = <WardrobeItem>[];
    for (final v in owned) {
      final photoIds = <String>[];
      final link = p.imageFor(v.colour);
      Uint8List? photo;
      if (reader != null && link != null) {
        try {
          photo = await cleanPhoto(await reader.productImage(link));
          photoIds.add(await notifier.addPhoto(photo));
        } catch (_) {
          // keep the item without a picture
        }
      }
      if (tags == null && photo != null && ai.canTagPhotos) {
        try {
          tags = await ai.tagItem([photo]);
        } catch (_) {
          tags = const ItemTags(); // don't try again for the other colours
        }
      }
      final cat = category ?? p.category ?? tags?.category ?? ItemCategory.top;
      final palette = paletteColour(v.colour);
      final item = WardrobeItem(
        id: newId(),
        name: base.toLowerCase().contains(v.colour.toLowerCase()) ? base : '${v.colour} ${_lowerFirst(base)}',
        category: cat,
        colours: palette != null ? [palette] : (owned.length == 1 ? tags?.colours ?? const [] : const []),
        pattern: tags?.pattern ?? ItemPattern.plain,
        formality: tags?.formality ?? _formality(cat),
        warmth: tags?.warmth ?? (cat == ItemCategory.outerwear ? 4 : 2),
        waterproof: tags?.waterproof ?? false,
        activewear: tags?.activewear ?? false,
        seasons: tags?.seasons ?? const [],
        brand: p.brand,
        size: v.size,
        material: tags?.material,
        photoIds: photoIds,
      );
      await notifier.save(item);
      out.add(item);
    }
    return out;
  }

  static int _formality(ItemCategory c) => switch (c) {
        ItemCategory.swimwear || ItemCategory.sleepwear => 1,
        ItemCategory.top || ItemCategory.bottom => 2,
        _ => 3,
      };

  /// "Oversized T-Shirt" → "oversized T-Shirt", but keeps names that start with a brand-like word ("AIRism …").
  static String _lowerFirst(String s) {
    if (s.isEmpty) return s;
    final first = s.split(' ').first;
    if (first.length > 1 && first.substring(1) != first.substring(1).toLowerCase()) return s;
    return s[0].toLowerCase() + s.substring(1);
  }
}

final productImporterProvider = Provider<ProductImporter>((ref) => ProductImporter(ref));
