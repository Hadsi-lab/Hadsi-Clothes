import '../models/catalog.dart';
import '../models/wardrobe_item.dart';
import 'repositories.dart';

/// A starter wardrobe (no photos) so new users can try suggestions straight away.
List<WardrobeItem> sampleWardrobe() {
  WardrobeItem i(String name, ItemCategory c, List<String> colours,
          {int f = 3, int w = 2, bool wp = false, bool active = false, ItemPattern p = ItemPattern.plain}) =>
      WardrobeItem(
        id: newId(),
        name: name,
        category: c,
        colours: colours,
        formality: f,
        warmth: w,
        waterproof: wp,
        activewear: active,
        pattern: p,
      );

  return [
    i('White tee', ItemCategory.top, ['white'], f: 1),
    i('Striped breton top', ItemCategory.top, ['navy', 'white'], f: 2, p: ItemPattern.striped),
    i('Light blue oxford shirt', ItemCategory.top, ['light blue'], f: 4),
    i('Grey merino knit', ItemCategory.top, ['grey'], f: 3, w: 3),
    i('Dark denim jeans', ItemCategory.bottom, ['denim'], f: 2, w: 3),
    i('Beige chinos', ItemCategory.bottom, ['beige'], f: 3),
    i('Navy tailored trousers', ItemCategory.bottom, ['navy'], f: 5),
    i('Olive shorts', ItemCategory.bottom, ['olive'], f: 1, w: 1),
    i('White sneakers', ItemCategory.shoes, ['white'], f: 2),
    i('Brown leather loafers', ItemCategory.shoes, ['brown'], f: 4),
    i('Navy blazer', ItemCategory.outerwear, ['navy'], f: 5, w: 3),
    i('Olive rain jacket', ItemCategory.outerwear, ['olive'], f: 2, w: 3, wp: true),
    i('Tan leather belt', ItemCategory.accessory, ['tan'], f: 4),
    i('Running tee', ItemCategory.top, ['black'], f: 1, active: true),
    i('Running shorts', ItemCategory.bottom, ['black'], f: 1, w: 1, active: true),
  ];
}
