import '../models/body_profile.dart';
import '../models/catalog.dart';
import '../models/wardrobe_item.dart';

/// How well an outfit's colour placement and layers suit a body shape, with a
/// short tip to show the user when it does. Common styling advice, kept simple:
/// lighter or patterned pieces draw the eye, darker plain pieces recede.
class ShapeAdvice {
  const ShapeAdvice(this.bonus, [this.tip]);
  static const none = ShapeAdvice(0);

  /// Added to the outfit's score: small, so weather and occasion still decide.
  final double bonus;
  final String? tip;
}

const _light = {'white', 'cream', 'beige', 'tan', 'light blue', 'yellow', 'pink', 'silver', 'gold'};
const _dark = {'black', 'navy', 'brown', 'burgundy', 'olive', 'denim', 'green', 'purple', 'grey'};

bool _isLight(WardrobeItem? i) => i != null && i.colours.isNotEmpty && _light.contains(i.colours.first);
bool _isDark(WardrobeItem? i) => i != null && i.colours.isNotEmpty && _dark.contains(i.colours.first);
bool _patterned(WardrobeItem? i) => i != null && i.pattern != ItemPattern.plain;

ShapeAdvice shapeAdvice(BodyShape? shape, Map<OutfitSlot, WardrobeItem> items) {
  if (shape == null || items.isEmpty) return ShapeAdvice.none;
  final top = items[OutfitSlot.top];
  final bottom = items[OutfitSlot.bottom];
  final layer = items[OutfitSlot.outerwear];
  final dress = items[OutfitSlot.onePiece];
  final separates = top != null && bottom != null;

  switch (shape) {
    case BodyShape.pear:
      if (separates && (_isLight(top) || _patterned(top)) && _isDark(bottom) && !_patterned(bottom)) {
        return const ShapeAdvice(0.1, 'A lighter top over darker plain bottoms balances a pear shape.');
      }
      if (separates && _isDark(top) && (_isLight(bottom) || _patterned(bottom))) return const ShapeAdvice(-0.05);
    case BodyShape.invertedTriangle:
      if (separates && _isDark(top) && !_patterned(top) && (_isLight(bottom) || _patterned(bottom))) {
        return const ShapeAdvice(0.1, 'A darker plain top with lighter bottoms balances broader shoulders.');
      }
      if (separates && (_isLight(top) || _patterned(top)) && _isDark(bottom)) return const ShapeAdvice(-0.05);
    case BodyShape.apple:
      if (layer != null) return const ShapeAdvice(0.08, 'An open outer layer draws the eye down and lengthens.');
      if (top != null && _isDark(top) && !_patterned(top)) {
        return const ShapeAdvice(0.06, 'A darker plain top keeps the line long through the middle.');
      }
    case BodyShape.hourglass:
      if (dress != null) return const ShapeAdvice(0.08, 'A one-piece follows your waist.');
      if (separates && (_isDark(top) == _isDark(bottom)) && (_isLight(top) == _isLight(bottom))) {
        return const ShapeAdvice(0.06, 'Even tones top and bottom keep your balanced proportions.');
      }
    case BodyShape.rectangle:
      if (layer != null || items.values.any(_patterned)) {
        return const ShapeAdvice(0.08, 'Layers and pattern add shape to a straight frame.');
      }
  }
  return ShapeAdvice.none;
}
