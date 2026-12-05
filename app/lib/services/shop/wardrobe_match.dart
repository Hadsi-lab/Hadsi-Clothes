import '../../models/catalog.dart';
import '../../models/shopping_item.dart';
import '../../models/wardrobe_item.dart';
import 'store_directory.dart';

/// Compares store products with the user's wardrobe and shopping list.
class WardrobeMatch {
  const WardrobeMatch(this.wardrobe, this.shoppingList);
  final List<WardrobeItem> wardrobe;
  final List<ShoppingItem> shoppingList;

  static const _partners = {
    ItemCategory.top: [ItemCategory.bottom, ItemCategory.shoes, ItemCategory.outerwear],
    ItemCategory.bottom: [ItemCategory.top, ItemCategory.shoes, ItemCategory.outerwear],
    ItemCategory.onePiece: [ItemCategory.shoes, ItemCategory.outerwear, ItemCategory.bag],
    ItemCategory.outerwear: [ItemCategory.top, ItemCategory.bottom, ItemCategory.onePiece],
    ItemCategory.shoes: [ItemCategory.top, ItemCategory.bottom, ItemCategory.onePiece],
    ItemCategory.bag: [ItemCategory.onePiece, ItemCategory.top, ItemCategory.outerwear],
    ItemCategory.accessory: [ItemCategory.top, ItemCategory.bottom, ItemCategory.onePiece],
  };

  /// Wardrobe items this product would pair well with.
  List<WardrobeItem> goesWith(Product p) {
    final partners = _partners[p.category] ?? const [];
    return wardrobe
        .where((i) => i.isActive && partners.contains(i.category))
        .where((i) => (i.formality - p.formality).abs() <= 1)
        .where((i) => _coloursWork(i.colours.firstOrNull, p.colours.firstOrNull))
        .toList();
  }

  /// Wardrobe items that are close to this product (same category and colour).
  List<WardrobeItem> similarOwned(Product p) => wardrobe
      .where((i) => i.isActive && i.category == p.category)
      .where((i) => p.colours.isNotEmpty && i.colours.isNotEmpty && i.colours.first == p.colours.first)
      .toList();

  /// Open shopping-list entries this product would satisfy.
  List<ShoppingItem> listMatches(Product p) => shoppingList.where((s) {
        if (s.status != ShoppingStatus.toBuy) return false;
        if (s.product != null) return s.product!.productId == p.id;
        if (s.category != null && s.category != p.category) return false;
        if (s.budgetMax != null && p.price != null && p.price! > s.budgetMax!) return false;
        if (s.colour != null) {
          final wanted = s.colour!.split(RegExp(r'\s+or\s+')).map((c) => c.trim());
          if (!wanted.any(p.colours.contains)) return false;
        }
        return s.category != null || s.description.toLowerCase().contains(p.category.label.toLowerCase());
      }).toList();

  bool _coloursWork(String? a, String? b) {
    if (a == null || b == null) return true;
    final ca = colourByName(a);
    final cb = colourByName(b);
    if (ca == null || cb == null) return true;
    if (ca.neutral || cb.neutral) return true;
    return (ca.family ?? ca.name) == (cb.family ?? cb.name);
  }
}
