import 'dart:math' as math;

import '../models/catalog.dart';
import '../models/outfit.dart';
import '../models/outfit_context.dart';
import '../models/wardrobe_item.dart';
import '../models/body_profile.dart';
import 'ideas/idea_catalogue.dart';
import 'shape_advice.dart';

/// Weather facts the recommender derives from an [OutfitContext].
class WeatherNeeds {
  WeatherNeeds(OutfitContext ctx)
      : temperature = ctx.setting == Setting.indoor ? (ctx.temperatureC ?? 21) : (ctx.temperatureC ?? 20),
        outdoorRain = ctx.rain == true && ctx.setting != Setting.indoor,
        indoorOnly = ctx.setting == Setting.indoor;

  final double temperature;
  final bool outdoorRain;
  final bool indoorOnly;

  /// Overall warmth the outfit needs, 1 (hot) to 5 (cold).
  int get warmth {
    final t = indoorOnly ? math.max(temperature, 18) : temperature;
    if (t >= 27) return 1;
    if (t >= 21) return 2;
    if (t >= 15) return 3;
    if (t >= 9) return 4;
    return 5;
  }

  /// Outerwear is needed, not just nice to have.
  bool get outerwearRequired => !indoorOnly && (warmth >= 4 || outdoorRain);

  /// A light layer is worth adding if the user has one.
  bool get outerwearOptional => !indoorOnly && warmth == 3;

  /// Warmth the base layer should have when outerwear carries the rest.
  int get coreWarmth => outerwearRequired ? math.max(1, warmth - 1) : warmth;
}

/// Where outfit pieces come from.
enum OutfitMode {
  mine('My wardrobe', 'Your own clothes. Anything missing is suggested to buy.'),
  mix('Mix in new', 'Your clothes with a new piece or two to try.'),
  allNew('All new', 'Complete outfits to shop for.');

  const OutfitMode(this.label, this.description);
  final String label;
  final String description;
}

/// Rule-based outfit recommender. Personal ratings nudge the scores.
class Recommender {
  const Recommender();

  static const _mainSlots = [OutfitSlot.top, OutfitSlot.bottom, OutfitSlot.onePiece, OutfitSlot.shoes];
  static const _perSlot = 8;

  /// Returns up to [count] outfits for [ctx], best first.
  ///
  /// [ideas] are pieces the user could buy (see idea_catalogue.dart). They fill
  /// slots the wardrobe can't, and come back as [Outfit.missing] pieces. With
  /// [ideasOnly] the wardrobe is ignored and every outfit is an idea to shop.
  List<Outfit> suggest(
    List<WardrobeItem> wardrobe,
    OutfitContext ctx, {
    List<Outfit> history = const [],
    int count = 5,
    Map<OutfitSlot, String> locked = const {},
    List<WardrobeItem> ideas = const [],
    bool ideasOnly = false,
    OutfitMode mode = OutfitMode.mine,
    BodyShape? shape,
    DateTime? now,
    String Function()? idGen,
  }) {
    if (mode == OutfitMode.allNew) ideasOnly = true;
    if (ideasOnly) {
      wardrobe = const [];
      locked = const {};
    }
    final today = now ?? DateTime.now();
    final needs = WeatherNeeds(ctx);
    final prefs = _Preferences.from(history);
    var seq = 0;
    String nextId() => idGen?.call() ?? 'suggestion-${today.microsecondsSinceEpoch}-${seq++}';

    // Ranked candidates per slot.
    final ranked = <OutfitSlot, List<_Scored>>{};
    for (final slot in OutfitSlot.values) {
      final pool = wardrobe.where((i) => _fitsSlot(i, slot) && _allowed(i, ctx));
      final lockedId = locked[slot];
      final filtered = lockedId == null ? pool : pool.where((i) => i.id == lockedId);
      ranked[slot] = (filtered
              .map((i) => _Scored(i, _itemScore(i, slot, ctx, needs, prefs, today)))
              .toList()
            ..sort((a, b) => b.score.compareTo(a.score)))
          .take(_perSlot)
          .toList();
      // Nothing owned fits this slot: borrow idea pieces, ranked below anything owned.
      if (ranked[slot]!.isEmpty && lockedId == null && ideas.isNotEmpty) {
        final penalty = wardrobe.isEmpty ? 0.0 : 0.3;
        ranked[slot] = (ideas
                .where((i) => _fitsSlot(i, slot) && _allowed(i, ctx))
                .map((i) => _Scored(i, _itemScore(i, slot, ctx, needs, prefs, today) - penalty))
                .toList()
              ..sort((a, b) => b.score.compareTo(a.score)))
            .take(_perSlot ~/ 2)
            .toList();
      } else if (mode == OutfitMode.mix && lockedId == null && ideas.isNotEmpty) {
        // Mix: new pieces compete with owned ones, slightly behind.
        final extra = ideas
            .where((i) => _fitsSlot(i, slot) && _allowed(i, ctx))
            .map((i) => _Scored(i, _itemScore(i, slot, ctx, needs, prefs, today) - 0.1))
            .toList()
          ..sort((a, b) => b.score.compareTo(a.score));
        ranked[slot] = [...ranked[slot]!, ...extra.take(_perSlot ~/ 2)]..sort((a, b) => b.score.compareTo(a.score));
      }
    }

    final candidates = <_Candidate>[];
    final tops = ranked[OutfitSlot.top]!;
    final bottoms = ranked[OutfitSlot.bottom]!;
    final ones = ranked[OutfitSlot.onePiece]!;
    final shoes = ranked[OutfitSlot.shoes]!;
    final shoeOptions = shoes.isEmpty ? <_Scored?>[null] : shoes;

    final preferOnePiece = locked.containsKey(OutfitSlot.onePiece);
    final preferSeparates = locked.containsKey(OutfitSlot.top) || locked.containsKey(OutfitSlot.bottom);

    if (!preferOnePiece && (tops.isNotEmpty || bottoms.isNotEmpty)) {
      for (final t in tops.isEmpty ? <_Scored?>[null] : tops) {
        for (final b in bottoms.isEmpty ? <_Scored?>[null] : bottoms) {
          for (final s in shoeOptions) {
            candidates.add(_Candidate({
              OutfitSlot.top: ?t,
              OutfitSlot.bottom: ?b,
              OutfitSlot.shoes: ?s,
            }));
          }
        }
      }
    }
    if (!preferSeparates) {
      for (final o in ones) {
        for (final s in shoeOptions) {
          candidates.add(_Candidate({OutfitSlot.onePiece: o, OutfitSlot.shoes: ?s}));
        }
      }
    }

    for (final c in candidates) {
      _addLayers(c, ranked, ctx, needs);
      c.advice = shapeAdvice(shape, {for (final e in c.items.entries) e.key: e.value.item});
      c.score = _comboScore(c, prefs) + c.advice.bonus;
    }
    // Idea pieces in one outfit are cut for the same wardrobe (no menswear suit trousers with heels).
    candidates.removeWhere((c) {
      final cut = c.items.values.map((s) => ideaAudience(s.item.id)).whereType<StyleAudience>().toSet();
      return cut.contains(StyleAudience.menswear) && cut.contains(StyleAudience.womenswear);
    });
    // While the wardrobe has something to offer, every outfit uses at least one owned piece.
    if (candidates.any((c) => c.ownsMain)) candidates.removeWhere((c) => !c.ownsMain);
    // Mix: every outfit has at least one new piece.
    bool hasIdea(_Candidate c) => c.items.values.any((s) => isIdeaId(s.item.id));
    if (mode == OutfitMode.mix && candidates.any(hasIdea)) candidates.removeWhere((c) => !hasIdea(c));
    candidates.sort((a, b) => b.score.compareTo(a.score));

    // Prefer variety: first, outfits built around a different top or dress; then
    // any that don't repeat two main pieces of one already chosen.
    final chosen = <_Candidate>[];
    for (final c in candidates) {
      if (chosen.length >= count) break;
      if (chosen.every((o) => _core(o) != _core(c) && _overlap(o, c) < 2)) chosen.add(c);
    }
    for (final c in candidates) {
      if (chosen.length >= count) break;
      if (!chosen.contains(c) && chosen.every((o) => _overlap(o, c) < 2)) chosen.add(c);
    }
    for (final c in candidates) {
      if (chosen.length >= count) break;
      if (!chosen.contains(c)) chosen.add(c);
    }

    if (chosen.isEmpty) {
      // Nothing to combine: report what is missing so it can go on the shopping list.
      return [
        Outfit(
          id: nextId(),
          items: const {},
          missing: _missing(_Candidate({}), ctx, needs),
          context: ctx,
          reason: 'Your wardrobe has nothing that suits this yet. Add items, or put these on your shopping list.',
        ),
      ];
    }

    return [
      for (final c in chosen)
        Outfit(
          id: nextId(),
          items: {
            for (final e in c.items.entries)
              if (!isIdeaId(e.value.item.id)) e.key: e.value.item.id,
          },
          missing: [
            for (final e in c.items.entries)
              if (isIdeaId(e.value.item.id))
                MissingPiece(slot: e.key, description: e.value.item.name, colour: e.value.item.colours.firstOrNull),
            ..._missing(c, ctx, needs),
          ],
          context: ctx,
          score: c.score,
          reason: c.ownsMain ? _reason(c, ctx, needs) : 'An idea to shop. ${_reason(c, ctx, needs)}'.trim(),
        ),
    ];
  }

  /// Wardrobe items that could replace [slot] in [outfit], best first.
  List<WardrobeItem> alternatives(
    OutfitSlot slot,
    Outfit outfit,
    List<WardrobeItem> wardrobe,
    OutfitContext ctx, {
    List<Outfit> history = const [],
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final needs = WeatherNeeds(ctx);
    final prefs = _Preferences.from(history);
    final byId = {for (final i in wardrobe) i.id: i};
    final base = <OutfitSlot, _Scored>{
      for (final e in outfit.items.entries)
        if (e.key != slot && byId[e.value] != null)
          e.key: _Scored(byId[e.value]!, _itemScore(byId[e.value]!, e.key, ctx, needs, prefs, today)),
    };
    final options = wardrobe.where((i) => _fitsSlot(i, slot) && i.id != outfit.items[slot]).map((i) {
      final c = _Candidate({...base, slot: _Scored(i, _itemScore(i, slot, ctx, needs, prefs, today))});
      return (i, _comboScore(c, prefs));
    }).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final o in options) o.$1];
  }

  // ---------------------------------------------------------------- rules

  bool _fitsSlot(WardrobeItem i, OutfitSlot slot) => i.isActive && slot.categories.contains(i.category);

  bool _allowed(WardrobeItem i, OutfitContext ctx) {
    if (i.category == ItemCategory.sleepwear) return false;
    if (i.category == ItemCategory.swimwear) return ctx.event == EventType.beach;
    if (i.activewear && !ctx.event.allowsActivewear) return false;
    if (ctx.event.isSport && !i.activewear && (i.category == ItemCategory.top || i.category == ItemCategory.bottom)) {
      return false;
    }
    if (ctx.event.isSport && i.category == ItemCategory.onePiece) return false;
    return true;
  }

  double _itemScore(
    WardrobeItem i,
    OutfitSlot slot,
    OutfitContext ctx,
    WeatherNeeds needs,
    _Preferences prefs,
    DateTime today,
  ) {
    final e = ctx.event;
    final fDist = i.formality < e.minFormality
        ? e.minFormality - i.formality
        : (i.formality > e.maxFormality ? i.formality - e.maxFormality : 0);
    var score = 1.0 - fDist * 0.3;

    final targetWarmth = switch (slot) {
      OutfitSlot.outerwear => needs.warmth,
      OutfitSlot.top || OutfitSlot.bottom || OutfitSlot.onePiece => needs.coreWarmth,
      _ => null,
    };
    if (targetWarmth != null) score -= (i.warmth - targetWarmth).abs() * 0.15;

    if (needs.outdoorRain && (slot == OutfitSlot.shoes || slot == OutfitSlot.outerwear) && i.waterproof) {
      score += 0.2;
    }
    if (e == EventType.funeral && !i.colours.any(_dark.contains)) score -= 0.4;
    if (e == EventType.wedding &&
        (slot == OutfitSlot.onePiece || slot == OutfitSlot.top) &&
        i.colours.isNotEmpty &&
        i.colours.first == 'white') {
      score -= 0.5; // Leave white to the couple.
    }

    final season = ctx.date == null ? null : seasonOf(ctx.date!);
    if (season != null && i.seasons.isNotEmpty && !i.seasons.contains(season)) score -= 0.2;

    final last = i.lastWorn;
    if (last != null && today.difference(last).inDays < 3) score -= 0.15;
    if (i.favourite) score += 0.05;
    score += prefs.itemBonus(i.id);
    return score;
  }

  static const _dark = {'black', 'navy', 'grey', 'brown', 'burgundy'};

  void _addLayers(_Candidate c, Map<OutfitSlot, List<_Scored>> ranked, OutfitContext ctx, WeatherNeeds needs) {
    if (needs.outerwearRequired || needs.outerwearOptional) {
      final outer = ranked[OutfitSlot.outerwear]!
          .where((o) => needs.outerwearRequired || o.item.warmth <= 3)
          .map((o) => (o, _colourScore(_Candidate({...c.items, OutfitSlot.outerwear: o}).colours)))
          .toList()
        ..sort((a, b) => (b.$1.score + b.$2).compareTo(a.$1.score + a.$2));
      if (outer.isNotEmpty) c.items[OutfitSlot.outerwear] = outer.first.$1;
    }
    for (final slot in [OutfitSlot.bag, OutfitSlot.accessory]) {
      if (ctx.event.maxFormality < 3 && slot == OutfitSlot.bag) continue;
      final options = ranked[slot]!;
      if (options.isEmpty) continue;
      final best = options.reduce((a, b) =>
          (a.score + _colourScore(_Candidate({...c.items, slot: a}).colours)) >=
                  (b.score + _colourScore(_Candidate({...c.items, slot: b}).colours))
              ? a
              : b);
      if (best.score > 0.6) c.items[slot] = best;
    }
  }

  double _comboScore(_Candidate c, _Preferences prefs) {
    if (c.items.isEmpty) return 0;
    final itemAvg = c.items.values.map((s) => s.score).reduce((a, b) => a + b) / c.items.length;
    final formalities = c.items.entries
        .where((e) => _mainSlots.contains(e.key) || e.key == OutfitSlot.outerwear)
        .map((e) => e.value.item.formality);
    final spread = formalities.isEmpty ? 0 : formalities.reduce(math.max) - formalities.reduce(math.min);
    final completeness = _isComplete(c) ? 0.0 : -0.4;
    return itemAvg * 0.5 +
        _colourScore(c.colours) * 0.3 +
        _patternScore(c) * 0.1 -
        spread * 0.05 +
        completeness +
        prefs.comboBonus(c.items.values.map((s) => s.item.id).toSet());
  }

  bool _isComplete(_Candidate c) =>
      c.items.containsKey(OutfitSlot.shoes) &&
      (c.items.containsKey(OutfitSlot.onePiece) ||
          (c.items.containsKey(OutfitSlot.top) && c.items.containsKey(OutfitSlot.bottom)));

  static const _clashes = [
    {'red', 'pink'},
    {'red', 'orange'},
    {'pink', 'orange'},
    {'orange', 'purple'},
    {'red', 'green'},
  ];

  /// 0–1: how well the outfit's main colours work together.
  double _colourScore(List<String> colours) {
    final accents = <String>{};
    for (final name in colours) {
      final c = colourByName(name);
      if (c != null && !c.neutral) accents.add(c.family ?? c.name);
    }
    if (accents.isEmpty) return 0.8;
    if (accents.length == 1) return 1.0;
    if (accents.length == 2) {
      return _clashes.any((pair) => pair.containsAll(accents)) ? 0.3 : 0.7;
    }
    return 0.3;
  }

  double _patternScore(_Candidate c) {
    final patterned = c.items.values
        .where((s) => s.item.pattern != ItemPattern.plain && s.item.pattern != ItemPattern.textured)
        .length;
    return switch (patterned) { 0 || 1 => 1.0, 2 => 0.4, _ => 0.1 };
  }

  /// The piece an outfit is built around: its dress, or else its top.
  String? _core(_Candidate c) => (c.items[OutfitSlot.onePiece] ?? c.items[OutfitSlot.top])?.item.id;

  int _overlap(_Candidate a, _Candidate b) => _mainSlots
      .where((s) => a.items[s] != null && a.items[s]?.item.id == b.items[s]?.item.id)
      .length;

  // ---------------------------------------------------------------- gaps

  List<MissingPiece> _missing(_Candidate c, OutfitContext ctx, WeatherNeeds needs) {
    final e = ctx.event;
    final dressy = e.minFormality >= 4;
    final out = <MissingPiece>[];
    final hasBody = c.items.containsKey(OutfitSlot.onePiece) ||
        (c.items.containsKey(OutfitSlot.top) && c.items.containsKey(OutfitSlot.bottom));
    if (!hasBody) {
      if (!c.items.containsKey(OutfitSlot.top)) {
        out.add(MissingPiece(
          slot: OutfitSlot.top,
          description: e.isSport
              ? 'Activewear top'
              : dressy
                  ? 'Dressy top or shirt for a ${e.label.toLowerCase()}'
                  : 'Top for ${_occasion(e)}',
        ));
      }
      if (!c.items.containsKey(OutfitSlot.bottom)) {
        out.add(MissingPiece(
          slot: OutfitSlot.bottom,
          description: e.isSport
              ? 'Activewear shorts or leggings'
              : dressy
                  ? 'Tailored trousers or skirt for a ${e.label.toLowerCase()}'
                  : 'Trousers, shorts or skirt for ${_occasion(e)}',
        ));
      }
    }
    if (!c.items.containsKey(OutfitSlot.shoes)) {
      final colour = _suggestNeutral(c);
      out.add(MissingPiece(
        slot: OutfitSlot.shoes,
        colour: colour,
        description: e.isSport
            ? 'Running or training shoes'
            : dressy
                ? 'Dress shoes in $colour'
                : 'Everyday shoes in $colour',
      ));
    }
    if (needs.outerwearRequired && !c.items.containsKey(OutfitSlot.outerwear)) {
      out.add(MissingPiece(
        slot: OutfitSlot.outerwear,
        colour: _suggestNeutral(c),
        description: needs.outdoorRain
            ? 'Waterproof jacket'
            : needs.warmth >= 5
                ? 'Warm coat'
                : 'Jacket or knit layer',
      ));
    }
    return out;
  }

  String _occasion(EventType e) => switch (e) {
        EventType.casual => 'everyday wear',
        EventType.work => 'work',
        EventType.travel => 'travel',
        _ => 'a ${e.label.toLowerCase()}',
      };

  /// A neutral that suits the colours already in the outfit.
  String _suggestNeutral(_Candidate c) {
    final colours = c.colours.toSet();
    if (colours.intersection({'navy', 'denim', 'blue', 'light blue', 'beige', 'cream', 'olive'}).isNotEmpty) {
      return 'tan or brown';
    }
    return 'black';
  }

  // ---------------------------------------------------------------- explanations

  String _reason(_Candidate c, OutfitContext ctx, WeatherNeeds needs) {
    final parts = <String>[];
    final e = ctx.event;
    final main = c.items.entries.where((x) => _mainSlots.contains(x.key)).map((x) => x.value.item).toList();
    if (main.isNotEmpty) {
      final avg = main.map((i) => i.formality).reduce((a, b) => a + b) / main.length;
      final level = avg >= 4 ? 'Dressy' : (avg >= 3 ? 'Smart' : 'Relaxed');
      parts.add('$level pieces that suit a ${e.label.toLowerCase()}.');
    }

    final colours = c.colours.toSet().toList();
    if (colours.length >= 2) {
      final shown = colours.take(3).join(', ');
      final score = _colourScore(c.colours);
      parts.add(score >= 0.8
          ? 'The $shown palette works well together.'
          : score >= 0.7
              ? 'The $shown mix is a bold but workable pairing.'
              : 'The $shown mix is a bit busy.');
    }

    final temp = ctx.temperatureC;
    final where = switch (ctx.setting) {
      Setting.indoor => ' indoors',
      Setting.outdoor => ' outdoors',
      Setting.both => '',
    };
    if (c.items.containsKey(OutfitSlot.outerwear)) {
      final outer = c.items[OutfitSlot.outerwear]!.item;
      if (needs.outdoorRain && outer.waterproof) {
        parts.add('The ${outer.name} keeps the rain off.');
      } else {
        parts.add('Bring the ${outer.name} for ${temp == null ? 'cooler moments' : '${temp.round()}°C$where'}.');
        if (needs.outdoorRain) parts.add('It isn\'t waterproof, so take an umbrella.');
      }
    } else if (temp != null) {
      parts.add(needs.warmth <= 2
          ? 'Light enough for ${temp.round()}°C$where.'
          : 'Suited to ${temp.round()}°C$where.');
    }
    if (needs.outdoorRain && c.items[OutfitSlot.shoes]?.item.waterproof == true) {
      parts.add('Shoes handle wet ground.');
    }
    if (c.advice.tip case final tip?) parts.add(tip);
    return parts.join(' ');
  }
}

/// Southern-hemisphere seasons (Australia).
Season seasonOf(DateTime d) => switch (d.month) {
      12 || 1 || 2 => Season.summer,
      3 || 4 || 5 => Season.autumn,
      6 || 7 || 8 => Season.winter,
      _ => Season.spring,
    };

class _Scored {
  _Scored(this.item, this.score);
  final WardrobeItem item;
  final double score;
}

class _Candidate {
  _Candidate(Map<OutfitSlot, _Scored> items) : items = Map.of(items);
  final Map<OutfitSlot, _Scored> items;
  double score = 0;
  ShapeAdvice advice = ShapeAdvice.none;

  /// True if at least one main piece comes from the wardrobe, not the idea list.
  bool get ownsMain => items.entries.any((e) => Recommender._mainSlots.contains(e.key) && !isIdeaId(e.value.item.id));

  /// Primary colour of each clothing piece (bags and accessories excluded).
  List<String> get colours => [
        for (final e in items.entries)
          if (e.key != OutfitSlot.accessory && e.key != OutfitSlot.bag && e.value.item.colours.isNotEmpty)
            e.value.item.colours.first,
      ];
}

/// Learns from the user's ratings: items and pairs in liked outfits score higher.
class _Preferences {
  _Preferences(this._item, this._pairs);

  factory _Preferences.from(List<Outfit> history) {
    final item = <String, double>{};
    final pairs = <String, double>{};
    for (final o in history) {
      final r = o.rating;
      if (r == null) continue;
      final w = (r - 3) * 0.05; // -0.10 … +0.10
      final ids = o.items.values.toList()..sort();
      for (final id in ids) {
        item[id] = (item[id] ?? 0) + w;
      }
      for (var a = 0; a < ids.length; a++) {
        for (var b = a + 1; b < ids.length; b++) {
          final k = '${ids[a]}|${ids[b]}';
          pairs[k] = (pairs[k] ?? 0) + w;
        }
      }
    }
    return _Preferences(item, pairs);
  }

  final Map<String, double> _item;
  final Map<String, double> _pairs;

  double itemBonus(String id) => (_item[id] ?? 0).clamp(-0.3, 0.3);

  double comboBonus(Set<String> ids) {
    final sorted = ids.toList()..sort();
    var total = 0.0;
    for (var a = 0; a < sorted.length; a++) {
      for (var b = a + 1; b < sorted.length; b++) {
        total += _pairs['${sorted[a]}|${sorted[b]}'] ?? 0;
      }
    }
    return total.clamp(-0.3, 0.3);
  }
}
