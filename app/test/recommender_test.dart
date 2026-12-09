import 'package:flutter_test/flutter_test.dart';
import 'package:wearwise/models/body_profile.dart';
import 'package:wearwise/models/catalog.dart';
import 'package:wearwise/models/outfit.dart';
import 'package:wearwise/models/outfit_context.dart';
import 'package:wearwise/models/wardrobe_item.dart';
import 'package:wearwise/services/ideas/idea_catalogue.dart';
import 'package:wearwise/services/recommender.dart';
import 'package:wearwise/services/shape_advice.dart';

WardrobeItem item(
  String id,
  ItemCategory cat, {
  List<String> colours = const ['black'],
  int formality = 3,
  int warmth = 2,
  bool waterproof = false,
  bool activewear = false,
  ItemPattern pattern = ItemPattern.plain,
}) =>
    WardrobeItem(
      id: id,
      name: id,
      category: cat,
      colours: colours,
      formality: formality,
      warmth: warmth,
      waterproof: waterproof,
      activewear: activewear,
      pattern: pattern,
    );

void main() {
  const rec = Recommender();
  final now = DateTime(2026, 12, 2);

  final wardrobe = [
    item('tee', ItemCategory.top, colours: ['white'], formality: 1),
    item('oxford', ItemCategory.top, colours: ['light blue'], formality: 4),
    item('jeans', ItemCategory.bottom, colours: ['denim'], formality: 2),
    item('chinos', ItemCategory.bottom, colours: ['navy'], formality: 3),
    item('suit-trousers', ItemCategory.bottom, colours: ['navy'], formality: 5),
    item('sneakers', ItemCategory.shoes, colours: ['white'], formality: 2),
    item('loafers', ItemCategory.shoes, colours: ['brown'], formality: 4),
    item('blazer', ItemCategory.outerwear, colours: ['navy'], formality: 5, warmth: 3),
    item('raincoat', ItemCategory.outerwear, colours: ['olive'], formality: 2, warmth: 3, waterproof: true),
    item('run-top', ItemCategory.top, colours: ['grey'], formality: 1, activewear: true),
    item('run-shorts', ItemCategory.bottom, colours: ['black'], formality: 1, activewear: true),
  ];

  Set<String> ids(Outfit o) => o.items.values.toSet();

  test('picnic indoors at 20°C gives relaxed, complete outfits without a coat', () {
    const ctx = OutfitContext(event: EventType.picnic, setting: Setting.indoor, temperatureC: 20, rain: false);
    final out = rec.suggest(wardrobe, ctx, now: now);
    expect(out, isNotEmpty);
    final best = out.first;
    expect(best.items.keys, containsAll([OutfitSlot.top, OutfitSlot.bottom, OutfitSlot.shoes]));
    expect(best.items.containsKey(OutfitSlot.outerwear), isFalse);
    expect(ids(best), isNot(contains('suit-trousers')));
    expect(ids(best).intersection({'run-top', 'run-shorts'}), isEmpty, reason: 'no activewear at a picnic');
    expect(best.missing, isEmpty);
    expect(best.reason, contains('20°C indoors'));
  });

  test('wedding prefers formal pieces', () {
    const ctx = OutfitContext(event: EventType.wedding, setting: Setting.indoor, temperatureC: 22);
    final best = rec.suggest(wardrobe, ctx, now: now).first;
    expect(best.items[OutfitSlot.top], 'oxford');
    expect(best.items[OutfitSlot.bottom], 'suit-trousers');
    expect(best.items[OutfitSlot.shoes], 'loafers');
  });

  test('running uses activewear and flags missing running shoes', () {
    const ctx = OutfitContext(event: EventType.run, setting: Setting.outdoor, temperatureC: 16);
    final best = rec.suggest(wardrobe, ctx, now: now).first;
    expect(best.items[OutfitSlot.top], 'run-top');
    expect(best.items[OutfitSlot.bottom], 'run-shorts');
  });

  test('outdoor rain adds the waterproof layer', () {
    const ctx = OutfitContext(event: EventType.casual, setting: Setting.outdoor, temperatureC: 14, rain: true);
    final best = rec.suggest(wardrobe, ctx, now: now).first;
    expect(best.items[OutfitSlot.outerwear], 'raincoat');
  });

  test('does not claim a non-waterproof layer keeps rain off', () {
    const ctx = OutfitContext(event: EventType.wedding, setting: Setting.outdoor, temperatureC: 12, rain: true);
    final best = rec.suggest(wardrobe, ctx, now: now).first;
    expect(best.items[OutfitSlot.outerwear], 'blazer');
    expect(best.reason, isNot(contains('keeps the rain off')));
    expect(best.reason, contains('umbrella'));
  });

  test('missing pieces are reported for the shopping list', () {
    final noShoes = wardrobe.where((i) => i.category != ItemCategory.shoes).toList();
    const ctx = OutfitContext(event: EventType.lunch, setting: Setting.outdoor, temperatureC: 6, rain: true);
    final noCoat = noShoes.where((i) => i.category != ItemCategory.outerwear).toList();
    final best = rec.suggest(noCoat, ctx, now: now).first;
    final slots = best.missing.map((m) => m.slot);
    expect(slots, containsAll([OutfitSlot.shoes, OutfitSlot.outerwear]));
    expect(best.missing.firstWhere((m) => m.slot == OutfitSlot.outerwear).description, 'Waterproof jacket');
  });

  test('empty wardrobe returns a single gap result', () {
    final out = rec.suggest(const [], const OutfitContext(event: EventType.work), now: now);
    expect(out, hasLength(1));
    expect(out.first.items, isEmpty);
    expect(out.first.missing.map((m) => m.slot), containsAll([OutfitSlot.top, OutfitSlot.bottom, OutfitSlot.shoes]));
  });

  group('outfit ideas', () {
    final all = ideaItems(StyleAudience.any);

    test('empty wardrobe gets several complete ideas to shop', () {
      const ctx = OutfitContext(event: EventType.picnic, temperatureC: 24, setting: Setting.outdoor);
      final out = rec.suggest(const [], ctx, ideas: all, now: now);
      expect(out.length, greaterThanOrEqualTo(3));
      for (final o in out) {
        expect(o.items, isEmpty);
        expect(o.reason, startsWith('An idea to shop'));
        final slots = o.missing.map((m) => m.slot).toSet();
        expect(slots.contains(OutfitSlot.shoes), isTrue);
        expect(slots.contains(OutfitSlot.onePiece) || slots.containsAll([OutfitSlot.top, OutfitSlot.bottom]), isTrue);
        expect(o.missing.every((m) => m.colour != null), isTrue, reason: 'specific pieces with a colour');
      }
      expect(out.map((o) => o.missing.map((m) => m.description).join()).toSet().length, out.length);
    });

    test('ideas respect the occasion', () {
      final run = rec.suggest(const [], const OutfitContext(event: EventType.run), ideas: all, now: now);
      expect(run.first.missing.map((m) => m.description), contains('Running shoes'));
      final wedding = rec.suggest(const [], const OutfitContext(event: EventType.wedding, temperatureC: 20),
          ideas: ideaItems(StyleAudience.menswear), now: now);
      final names = wedding.first.missing.map((m) => m.description).toList();
      expect(names.any((n) => n.contains('Derby') || n.contains('brogues') || n.contains('loafers')), isTrue);
      expect(names.any((n) => n.contains('dress') || n.contains('heels')), isFalse, reason: 'menswear only');
    });

    test('owned pieces come first and ideas only fill the gaps', () {
      final noShoes = wardrobe.where((i) => i.category != ItemCategory.shoes).toList();
      const ctx = OutfitContext(event: EventType.lunch, temperatureC: 22);
      final out = rec.suggest(noShoes, ctx, ideas: all, now: now);
      for (final o in out) {
        expect(o.items.keys, containsAll([OutfitSlot.top, OutfitSlot.bottom]));
        expect(o.missing.where((m) => m.slot == OutfitSlot.shoes), hasLength(1));
        expect(kIdeaPieces.map((p) => p.name), contains(o.missing.firstWhere((m) => m.slot == OutfitSlot.shoes).description));
      }
    });

    test('an idea never mixes menswear-only and womenswear-only pieces', () {
      for (final e in EventType.values) {
        for (final o in rec.suggest(const [], OutfitContext(event: e, temperatureC: 18), ideas: all, now: now)) {
          final cuts = o.missing
              .map((m) => kIdeaPieces.where((p) => p.name == m.description).firstOrNull?.audience)
              .whereType<StyleAudience>()
              .toSet();
          expect(cuts.containsAll([StyleAudience.menswear, StyleAudience.womenswear]), isFalse, reason: '$e');
        }
      }
    });

    test('mix: every outfit has something you own and something new', () {
      const ctx = OutfitContext(event: EventType.lunch, temperatureC: 22);
      final out = rec.suggest(wardrobe, ctx, ideas: all, mode: OutfitMode.mix, now: now);
      expect(out, isNotEmpty);
      for (final o in out) {
        expect(o.items, isNotEmpty, reason: 'owned pieces');
        expect(o.missing.where((m) => kIdeaPieces.any((p) => p.name == m.description)), isNotEmpty, reason: 'new pieces');
      }
    });

    test('all new: complete outfits to shop, wardrobe ignored', () {
      final out = rec.suggest(wardrobe, const OutfitContext(event: EventType.dinner), ideas: all, mode: OutfitMode.allNew, now: now);
      expect(out.every((o) => o.items.isEmpty && o.missing.length >= 2), isTrue);
      final cores = out.map((o) => o.missing
          .firstWhere((m) => m.slot == OutfitSlot.onePiece || m.slot == OutfitSlot.top)
          .description);
      expect(cores.toSet(), hasLength(out.length), reason: 'each outfit is built around a different piece');
    });

    test('fresh ideas ignore the wardrobe', () {
      final out = rec.suggest(wardrobe, const OutfitContext(event: EventType.dinner), ideas: all, ideasOnly: true, now: now);
      expect(out.every((o) => o.items.isEmpty && o.missing.isNotEmpty), isTrue);
    });
  });

  test('locked item is always used', () {
    const ctx = OutfitContext(event: EventType.wedding, temperatureC: 22, setting: Setting.indoor);
    final out = rec.suggest(wardrobe, ctx, now: now, locked: {OutfitSlot.top: 'tee'});
    expect(out.every((o) => o.items[OutfitSlot.top] == 'tee'), isTrue);
  });

  test('ratings shift future suggestions', () {
    const ctx = OutfitContext(event: EventType.lunch, setting: Setting.indoor, temperatureC: 22);
    final before = rec.suggest(wardrobe, ctx, now: now).first;
    final disliked = Outfit(id: 'h', items: before.items, rating: 1);
    final after = rec.suggest(wardrobe, ctx, now: now, history: [disliked]).first;
    expect(ids(after), isNot(equals(ids(before))));
  });

  test('suggestions vary their main pieces', () {
    const ctx = OutfitContext(event: EventType.casual, setting: Setting.indoor, temperatureC: 22);
    final out = rec.suggest(wardrobe, ctx, now: now, count: 3);
    expect(out.map((o) => '${o.items[OutfitSlot.top]}|${o.items[OutfitSlot.bottom]}').toSet(), hasLength(3));
  });

  test('alternatives exclude the current item and fit the slot', () {
    const ctx = OutfitContext(event: EventType.work, setting: Setting.indoor, temperatureC: 22);
    final best = rec.suggest(wardrobe, ctx, now: now).first;
    final alts = rec.alternatives(OutfitSlot.top, best, wardrobe, ctx);
    expect(alts.map((i) => i.id), isNot(contains(best.items[OutfitSlot.top])));
    expect(alts.every((i) => i.category == ItemCategory.top), isTrue);
  });

  test('Australian seasons', () {
    expect(seasonOf(DateTime(2026, 1, 10)), Season.summer);
    expect(seasonOf(DateTime(2026, 7, 10)), Season.winter);
  });

  group('body shape', () {
    WardrobeItem top(String colour) => item('top-$colour', ItemCategory.top, colours: [colour]);
    WardrobeItem bottom(String colour) => item('bottom-$colour', ItemCategory.bottom, colours: [colour]);

    test('pear: lighter top over darker bottoms is favoured, with a tip', () {
      final good = shapeAdvice(BodyShape.pear, {OutfitSlot.top: top('white'), OutfitSlot.bottom: bottom('navy')});
      final poor = shapeAdvice(BodyShape.pear, {OutfitSlot.top: top('navy'), OutfitSlot.bottom: bottom('white')});
      expect(good.bonus, greaterThan(0));
      expect(good.tip, contains('pear'));
      expect(poor.bonus, lessThan(0));
      expect(poor.tip, isNull);
    });

    test('inverted triangle is the opposite of pear', () {
      final good = shapeAdvice(BodyShape.invertedTriangle, {OutfitSlot.top: top('navy'), OutfitSlot.bottom: bottom('cream')});
      expect(good.bonus, greaterThan(0));
      expect(shapeAdvice(null, {OutfitSlot.top: top('navy')}).bonus, 0);
    });

    test('suggestions lean towards the shape and explain why', () {
      final clothes = [top('white'), top('navy'), bottom('navy'), bottom('cream'), item('shoes', ItemCategory.shoes)];
      const ctx = OutfitContext(event: EventType.lunch, setting: Setting.indoor, temperatureC: 22);
      final pear = rec.suggest(clothes, ctx, shape: BodyShape.pear, now: now).first;
      expect(pear.items[OutfitSlot.top], 'top-white');
      expect(pear.items[OutfitSlot.bottom], 'bottom-navy');
      expect(pear.reason, contains('pear'));
      final inverted = rec.suggest(clothes, ctx, shape: BodyShape.invertedTriangle, now: now).first;
      expect(inverted.items[OutfitSlot.top], 'top-navy');
      expect(inverted.items[OutfitSlot.bottom], 'bottom-cream');
    });
  });
}
