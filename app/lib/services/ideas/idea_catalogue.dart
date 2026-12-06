import '../../models/catalog.dart';
import '../../models/wardrobe_item.dart';

/// Whose clothes to suggest when the wardrobe can't cover an outfit.
enum StyleAudience {
  any('Everything'),
  menswear('Menswear'),
  womenswear('Womenswear');

  const StyleAudience(this.label);
  final String label;
}

/// A piece the user could buy, described the way a shop would.
class IdeaPiece {
  const IdeaPiece(
    this.name,
    this.category,
    this.colour, {
    required this.formality,
    required this.warmth,
    this.audience = StyleAudience.any,
    this.activewear = false,
    this.waterproof = false,
    this.pattern = ItemPattern.plain,
  });

  final String name;
  final ItemCategory category;
  final String colour;
  final int formality;
  final int warmth;
  final StyleAudience audience;
  final bool activewear;
  final bool waterproof;
  final ItemPattern pattern;

  bool suits(StyleAudience a) => a == StyleAudience.any || audience == StyleAudience.any || audience == a;
}

/// Ids of idea pieces start with this, so they never clash with wardrobe ids.
const kIdeaPrefix = 'idea:';
bool isIdeaId(String id) => id.startsWith(kIdeaPrefix);

/// Who an idea piece is cut for, or null for wardrobe ids.
StyleAudience? ideaAudience(String id) {
  if (!isIdeaId(id)) return null;
  final i = int.tryParse(id.substring(kIdeaPrefix.length));
  return i == null || i >= kIdeaPieces.length ? null : kIdeaPieces[i].audience;
}

/// Classic, widely available pieces. The recommender combines them like
/// wardrobe items to build outfit ideas for anything the wardrobe can't cover.
const List<IdeaPiece> kIdeaPieces = [
  // Tops
  IdeaPiece('White crew-neck T-shirt', ItemCategory.top, 'white', formality: 2, warmth: 1),
  IdeaPiece('Grey marl T-shirt', ItemCategory.top, 'grey', formality: 1, warmth: 2),
  IdeaPiece(
    'Navy and white Breton top',
    ItemCategory.top,
    'navy',
    formality: 2,
    warmth: 2,
    pattern: ItemPattern.striped,
  ),
  IdeaPiece('White linen shirt', ItemCategory.top, 'white', formality: 3, warmth: 1),
  IdeaPiece('Light blue Oxford shirt', ItemCategory.top, 'light blue', formality: 3, warmth: 2),
  IdeaPiece('Navy polo shirt', ItemCategory.top, 'navy', formality: 2, warmth: 2, audience: StyleAudience.menswear),
  IdeaPiece(
    'Crisp white dress shirt',
    ItemCategory.top,
    'white',
    formality: 5,
    warmth: 2,
    audience: StyleAudience.menswear,
  ),
  IdeaPiece('Navy merino crew-neck jumper', ItemCategory.top, 'navy', formality: 3, warmth: 3),
  IdeaPiece('Cream cable-knit jumper', ItemCategory.top, 'cream', formality: 3, warmth: 4),
  IdeaPiece('Black fine-knit turtleneck', ItemCategory.top, 'black', formality: 4, warmth: 4),
  IdeaPiece(
    'Cream silk camisole',
    ItemCategory.top,
    'cream',
    formality: 3,
    warmth: 1,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece(
    'Pink floral blouse',
    ItemCategory.top,
    'pink',
    formality: 3,
    warmth: 2,
    audience: StyleAudience.womenswear,
    pattern: ItemPattern.floral,
  ),
  IdeaPiece(
    'Black silk blouse',
    ItemCategory.top,
    'black',
    formality: 4,
    warmth: 2,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece('Black running singlet', ItemCategory.top, 'black', formality: 1, warmth: 1, activewear: true),
  IdeaPiece('Grey training T-shirt', ItemCategory.top, 'grey', formality: 1, warmth: 2, activewear: true),
  IdeaPiece('Black long-sleeve running top', ItemCategory.top, 'black', formality: 1, warmth: 3, activewear: true),
  // Bottoms
  IdeaPiece('Tan chinos', ItemCategory.bottom, 'tan', formality: 3, warmth: 2),
  IdeaPiece('Mid-blue straight jeans', ItemCategory.bottom, 'denim', formality: 2, warmth: 3),
  IdeaPiece('Denim shorts', ItemCategory.bottom, 'denim', formality: 1, warmth: 1),
  IdeaPiece('Black tailored trousers', ItemCategory.bottom, 'black', formality: 4, warmth: 3),
  IdeaPiece(
    'Navy chino shorts',
    ItemCategory.bottom,
    'navy',
    formality: 2,
    warmth: 1,
    audience: StyleAudience.menswear,
  ),
  IdeaPiece(
    'Grey wool trousers',
    ItemCategory.bottom,
    'grey',
    formality: 4,
    warmth: 3,
    audience: StyleAudience.menswear,
  ),
  IdeaPiece(
    'Navy suit trousers',
    ItemCategory.bottom,
    'navy',
    formality: 5,
    warmth: 3,
    audience: StyleAudience.menswear,
  ),
  IdeaPiece(
    'Cream wide-leg linen trousers',
    ItemCategory.bottom,
    'cream',
    formality: 3,
    warmth: 1,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece(
    'Black midi skirt',
    ItemCategory.bottom,
    'black',
    formality: 3,
    warmth: 2,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece(
    'Beige pleated midi skirt',
    ItemCategory.bottom,
    'beige',
    formality: 4,
    warmth: 2,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece('Black running shorts', ItemCategory.bottom, 'black', formality: 1, warmth: 1, activewear: true),
  IdeaPiece('Black leggings', ItemCategory.bottom, 'black', formality: 1, warmth: 3, activewear: true),
  IdeaPiece('Grey joggers', ItemCategory.bottom, 'grey', formality: 1, warmth: 3, activewear: true),
  // Dresses and one-pieces
  IdeaPiece(
    'Floral midi dress',
    ItemCategory.onePiece,
    'blue',
    formality: 3,
    warmth: 1,
    audience: StyleAudience.womenswear,
    pattern: ItemPattern.floral,
  ),
  IdeaPiece(
    'Navy wrap dress',
    ItemCategory.onePiece,
    'navy',
    formality: 3,
    warmth: 2,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece(
    'Black slip dress',
    ItemCategory.onePiece,
    'black',
    formality: 4,
    warmth: 2,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece(
    'Green satin maxi dress',
    ItemCategory.onePiece,
    'green',
    formality: 5,
    warmth: 2,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece(
    'Olive linen jumpsuit',
    ItemCategory.onePiece,
    'olive',
    formality: 3,
    warmth: 1,
    audience: StyleAudience.womenswear,
  ),
  // Outerwear
  IdeaPiece('Denim jacket', ItemCategory.outerwear, 'denim', formality: 2, warmth: 3),
  IdeaPiece('Cream cardigan', ItemCategory.outerwear, 'cream', formality: 3, warmth: 3),
  IdeaPiece('Navy blazer', ItemCategory.outerwear, 'navy', formality: 4, warmth: 3),
  IdeaPiece(
    'Navy suit jacket',
    ItemCategory.outerwear,
    'navy',
    formality: 5,
    warmth: 3,
    audience: StyleAudience.menswear,
  ),
  IdeaPiece('Beige trench coat', ItemCategory.outerwear, 'beige', formality: 4, warmth: 3, waterproof: true),
  IdeaPiece('Olive rain jacket', ItemCategory.outerwear, 'olive', formality: 2, warmth: 3, waterproof: true),
  IdeaPiece('Camel wool coat', ItemCategory.outerwear, 'tan', formality: 4, warmth: 5),
  IdeaPiece('Black puffer jacket', ItemCategory.outerwear, 'black', formality: 2, warmth: 5),
  IdeaPiece('Grey zip hoodie', ItemCategory.outerwear, 'grey', formality: 1, warmth: 3, activewear: true),
  // Shoes
  IdeaPiece('White leather sneakers', ItemCategory.shoes, 'white', formality: 2, warmth: 2),
  IdeaPiece('Tan leather sandals', ItemCategory.shoes, 'tan', formality: 2, warmth: 1),
  IdeaPiece('Tan suede loafers', ItemCategory.shoes, 'tan', formality: 3, warmth: 2),
  IdeaPiece('Brown leather boots', ItemCategory.shoes, 'brown', formality: 3, warmth: 4, waterproof: true),
  IdeaPiece('Black ankle boots', ItemCategory.shoes, 'black', formality: 3, warmth: 4),
  IdeaPiece(
    'Black leather Derby shoes',
    ItemCategory.shoes,
    'black',
    formality: 5,
    warmth: 3,
    audience: StyleAudience.menswear,
  ),
  IdeaPiece(
    'Brown leather brogues',
    ItemCategory.shoes,
    'brown',
    formality: 4,
    warmth: 3,
    audience: StyleAudience.menswear,
  ),
  IdeaPiece(
    'Nude block heels',
    ItemCategory.shoes,
    'beige',
    formality: 4,
    warmth: 2,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece(
    'Black strappy heels',
    ItemCategory.shoes,
    'black',
    formality: 5,
    warmth: 2,
    audience: StyleAudience.womenswear,
  ),
  IdeaPiece('Running shoes', ItemCategory.shoes, 'grey', formality: 1, warmth: 2, activewear: true),
];

/// Idea pieces as wardrobe-shaped items for the recommender.
List<WardrobeItem> ideaItems(StyleAudience audience) => [
  for (final (i, p) in kIdeaPieces.indexed)
    if (p.suits(audience))
      WardrobeItem(
        id: '$kIdeaPrefix$i',
        name: p.name,
        category: p.category,
        colours: [p.colour],
        pattern: p.pattern,
        formality: p.formality,
        warmth: p.warmth,
        activewear: p.activewear,
        waterproof: p.waterproof,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
];
