import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local_store.dart';
import '../data/repositories.dart';
import '../models/body_profile.dart';
import '../models/catalog.dart';
import '../models/outfit.dart';
import '../models/wardrobe_item.dart';
import 'ai/ai_provider.dart';

/// Builds "Show on me" requests from an outfit and keeps the pictures on this
/// device, so looking again costs nothing. Pictures are never synced.
class TryOnService {
  TryOnService(this._store);
  final LocalStore _store;

  static const _indexKey = 'tryOnRenders';
  static const maxKept = 60;
  static const _maxPiecePhotos = 4;

  /// The pieces to show: owned items with their photo, then pieces to buy as descriptions.
  List<TryOnPiece> pieces(Outfit outfit, List<WardrobeItem> wardrobe) {
    final byId = {for (final i in wardrobe) i.id: i};
    final out = <TryOnPiece>[];
    var photos = 0;
    for (final slot in OutfitSlot.values) {
      final item = byId[outfit.items[slot]];
      if (item == null) continue;
      final bytes = item.photoIds.isEmpty || photos >= _maxPiecePhotos ? null : _store.photo(item.photoIds.first);
      if (bytes != null) photos++;
      out.add(TryOnPiece(
        slot: slot.label,
        description: item.name,
        colour: item.colours.isEmpty ? null : item.colours.first,
        photo: bytes,
      ));
    }
    for (final m in outfit.missing) {
      out.add(TryOnPiece(slot: m.slot.label, description: m.description, colour: m.colour));
    }
    return out;
  }

  /// Up to two full-body and two face photos.
  List<Uint8List> personPhotos(BodyProfile p) => [
        for (final ph in [...p.of(ProfilePhotoKind.body).take(2), ...p.of(ProfilePhotoKind.face).take(2)])
          ?_store.photo(ph.id),
      ];

  /// Same outfit, profile photos, pose, scene and angle → same key.
  String key(Outfit outfit, BodyProfile profile, TryOnPose pose, TryOnScene scene, TryOnAngle angle) {
    final what = [
      ...outfit.items.entries.map((e) => '${e.key.name}=${e.value}'),
      ...outfit.missing.map((m) => '${m.slot.name}~${m.description}~${m.colour}'),
    ]..sort();
    final who = profile.photos.map((p) => p.id).join(',');
    final raw = '${what.join('|')}#$who#${profile.heightCm}#${profile.weightKg}#${profile.shape?.name}#${pose.name}#${scene.name}#${angle.name}';
    return 'render-${sha1.convert(utf8.encode(raw))}';
  }

  Uint8List? cached(String key) => _store.photo(key);

  /// Where the quick draft of the picture [key] is kept.
  static String draftKey(String key) => '$key-draft';

  /// The full-quality picture for [key], else its quick draft, else null.
  ({Uint8List image, bool draft})? best(String key) {
    final full = cached(key);
    if (full != null && full.isNotEmpty) return (image: full, draft: false);
    final draft = cached(draftKey(key));
    if (draft != null && draft.isNotEmpty) return (image: draft, draft: true);
    return null;
  }

  /// A front picture of [outfit] already made (full quality first), in any pose and scene, or null.
  Uint8List? latestFront(Outfit outfit, BodyProfile profile) {
    Uint8List? draft;
    for (final pose in TryOnPose.values) {
      for (final scene in TryOnScene.values) {
        final b = best(key(outfit, profile, pose, scene, TryOnAngle.front));
        if (b != null && !b.draft) return b.image;
        draft ??= b?.image;
      }
    }
    return draft;
  }

  Future<void> keep(String key, Uint8List jpeg) async {
    await _store.rawPutPhoto(key, jpeg);
    final keys = [..._index().where((k) => k != key), key];
    while (keys.length > maxKept) {
      await _store.rawDeletePhoto(keys.removeAt(0));
    }
    await _store.rawPut(Collection.settings, _indexKey, {'keys': keys});
  }

  /// Deletes every saved picture (e.g. when the user deletes their photos).
  Future<void> clear() async {
    for (final k in _index()) {
      await _store.rawDeletePhoto(k);
    }
    await _store.rawDelete(Collection.settings, _indexKey);
  }

  List<String> _index() =>
      List<String>.from(_store.get(Collection.settings, _indexKey)?['keys'] as List? ?? const []);
}

final tryOnServiceProvider = Provider<TryOnService>((ref) => TryOnService(ref.watch(localStoreProvider)));
