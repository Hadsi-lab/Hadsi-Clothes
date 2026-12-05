import 'dart:ui' show Color;

/// Clothing categories a wardrobe item can belong to.
enum ItemCategory {
  top('Tops'),
  bottom('Bottoms'),
  onePiece('Dresses & one-pieces'),
  outerwear('Outerwear'),
  shoes('Shoes'),
  bag('Bags'),
  accessory('Accessories'),
  swimwear('Swimwear'),
  sleepwear('Sleepwear');

  const ItemCategory(this.label);
  final String label;

  static ItemCategory fromName(String name) =>
      ItemCategory.values.firstWhere((c) => c.name == name, orElse: () => ItemCategory.top);
}

/// Positions in an outfit.
enum OutfitSlot {
  top('Top'),
  bottom('Bottom'),
  onePiece('Dress / one-piece'),
  outerwear('Outerwear'),
  shoes('Shoes'),
  bag('Bag'),
  accessory('Accessory');

  const OutfitSlot(this.label);
  final String label;

  static OutfitSlot fromName(String name) =>
      OutfitSlot.values.firstWhere((s) => s.name == name, orElse: () => OutfitSlot.top);

  /// Categories whose items can fill this slot.
  List<ItemCategory> get categories => switch (this) {
        OutfitSlot.top => [ItemCategory.top],
        OutfitSlot.bottom => [ItemCategory.bottom],
        OutfitSlot.onePiece => [ItemCategory.onePiece, ItemCategory.swimwear],
        OutfitSlot.outerwear => [ItemCategory.outerwear],
        OutfitSlot.shoes => [ItemCategory.shoes],
        OutfitSlot.bag => [ItemCategory.bag],
        OutfitSlot.accessory => [ItemCategory.accessory],
      };
}

enum ItemPattern { plain, striped, checked, floral, printed, textured }

enum Season { summer, autumn, winter, spring }

/// Named colours the app understands. `neutral` colours go with anything.
class NamedColour {
  const NamedColour(this.name, this.color, {this.neutral = false, this.family});
  final String name;
  final Color color;
  final bool neutral;

  /// Colours in the same family are treated as tonal matches.
  final String? family;
}

const List<NamedColour> kColours = [
  NamedColour('black', Color(0xFF111111), neutral: true),
  NamedColour('white', Color(0xFFFAFAFA), neutral: true),
  NamedColour('grey', Color(0xFF8E8E8E), neutral: true),
  NamedColour('navy', Color(0xFF1F2A44), neutral: true, family: 'blue'),
  NamedColour('cream', Color(0xFFF3E9D2), neutral: true),
  NamedColour('beige', Color(0xFFD8C3A5), neutral: true, family: 'brown'),
  NamedColour('tan', Color(0xFFC19A6B), neutral: true, family: 'brown'),
  NamedColour('brown', Color(0xFF6F4E37), neutral: true, family: 'brown'),
  NamedColour('denim', Color(0xFF4A6A8A), neutral: true, family: 'blue'),
  NamedColour('olive', Color(0xFF708238), family: 'green'),
  NamedColour('green', Color(0xFF2E8B57), family: 'green'),
  NamedColour('blue', Color(0xFF2F6FD6), family: 'blue'),
  NamedColour('light blue', Color(0xFF9CC3E6), family: 'blue'),
  NamedColour('red', Color(0xFFC62828), family: 'red'),
  NamedColour('burgundy', Color(0xFF7B1E33), family: 'red'),
  NamedColour('pink', Color(0xFFF2A7C3), family: 'pink'),
  NamedColour('purple', Color(0xFF6A4C93), family: 'purple'),
  NamedColour('yellow', Color(0xFFF2C94C), family: 'yellow'),
  NamedColour('orange', Color(0xFFE67E22), family: 'orange'),
  NamedColour('gold', Color(0xFFC9A227), neutral: true, family: 'yellow'),
  NamedColour('silver', Color(0xFFC0C0C0), neutral: true),
];

NamedColour? colourByName(String name) {
  for (final c in kColours) {
    if (c.name == name) return c;
  }
  return null;
}
