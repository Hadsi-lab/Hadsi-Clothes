import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/body_profile.dart';
import '../models/outfit.dart';
import '../models/shopping_item.dart';
import '../models/wardrobe_item.dart';
import 'local_store.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();

/// Overridden in main() with the opened store.
final localStoreProvider = Provider<LocalStore>((ref) => MemoryLocalStore());

/// Wardrobe items, newest first.
class WardrobeNotifier extends Notifier<List<WardrobeItem>> {
  LocalStore get _store => ref.read(localStoreProvider);

  @override
  List<WardrobeItem> build() {
    final items = _store.all(Collection.items).values.map(WardrobeItem.fromJson).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return items;
  }

  WardrobeItem? byId(String id) {
    for (final i in state) {
      if (i.id == id) return i;
    }
    return null;
  }

  Future<void> save(WardrobeItem item) async {
    await _store.put(Collection.items, item.id, item.toJson());
    final rest = state.where((i) => i.id != item.id).toList();
    state = [item, ...rest]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<void> remove(String id) async {
    final item = byId(id);
    if (item != null) {
      for (final p in item.photoIds) {
        await _store.deletePhoto(p);
      }
    }
    await _store.delete(Collection.items, id);
    state = state.where((i) => i.id != id).toList();
  }

  Future<void> markWorn(Iterable<String> ids, DateTime when) async {
    for (final id in ids) {
      final item = byId(id);
      if (item != null) await save(item.copyWith(wornDates: [...item.wornDates, when]));
    }
  }

  /// Stores a photo and returns its id.
  Future<String> addPhoto(Uint8List bytes) async {
    final id = newId();
    await _store.putPhoto(id, bytes);
    return id;
  }
}

final wardrobeProvider = NotifierProvider<WardrobeNotifier, List<WardrobeItem>>(WardrobeNotifier.new);

/// Outfits the user has saved, rated or worn.
class OutfitsNotifier extends Notifier<List<Outfit>> {
  LocalStore get _store => ref.read(localStoreProvider);

  @override
  List<Outfit> build() => _store.all(Collection.outfits).values.map(Outfit.fromJson).toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Outfit? byId(String id) {
    for (final o in state) {
      if (o.id == id) return o;
    }
    return null;
  }

  Future<void> save(Outfit outfit) async {
    await _store.put(Collection.outfits, outfit.id, outfit.toJson());
    final rest = state.where((o) => o.id != outfit.id).toList();
    state = [outfit, ...rest]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<void> remove(String id) async {
    await _store.delete(Collection.outfits, id);
    state = state.where((o) => o.id != id).toList();
  }
}

final outfitsProvider = NotifierProvider<OutfitsNotifier, List<Outfit>>(OutfitsNotifier.new);

/// The shopping list.
class ShoppingNotifier extends Notifier<List<ShoppingItem>> {
  LocalStore get _store => ref.read(localStoreProvider);

  @override
  List<ShoppingItem> build() => _store.all(Collection.shopping).values.map(ShoppingItem.fromJson).toList()
    ..sort(_order);

  static int _order(ShoppingItem a, ShoppingItem b) {
    final s = a.status.index.compareTo(b.status.index);
    if (s != 0) return s;
    final p = a.priority.compareTo(b.priority);
    if (p != 0) return p;
    return b.createdAt.compareTo(a.createdAt);
  }

  Future<void> save(ShoppingItem item) async {
    await _store.put(Collection.shopping, item.id, item.toJson());
    state = [item, ...state.where((i) => i.id != item.id)]..sort(_order);
  }

  Future<void> remove(String id) async {
    await _store.delete(Collection.shopping, id);
    state = state.where((i) => i.id != id).toList();
  }

  /// True if a to-buy entry with this description already exists.
  bool hasOpen(String description) => state.any(
      (i) => i.status == ShoppingStatus.toBuy && i.description.toLowerCase() == description.toLowerCase());
}

final shoppingProvider = NotifierProvider<ShoppingNotifier, List<ShoppingItem>>(ShoppingNotifier.new);

/// The user's body profile (style, try-on photos, consent).
class ProfileNotifier extends Notifier<BodyProfile> {
  LocalStore get _store => ref.read(localStoreProvider);

  @override
  BodyProfile build() {
    final doc = _store.get(Collection.profile, BodyProfile.id);
    return doc == null ? BodyProfile(updatedAt: DateTime.utc(2000)) : BodyProfile.fromJson(doc);
  }

  Future<void> save(BodyProfile p) async {
    await _store.put(Collection.profile, BodyProfile.id, p.toJson());
    state = p;
  }

  Future<void> addPhoto(Uint8List bytes, ProfilePhotoKind kind) async {
    final id = newId();
    await _store.putPhoto(id, bytes);
    await save(
      state.copyWith(
        photos: [
          ...state.photos,
          ProfilePhoto(id: id, kind: kind),
        ],
      ),
    );
  }

  Future<void> removePhoto(String id) async {
    await _store.deletePhoto(id);
    await save(state.copyWith(photos: state.photos.where((p) => p.id != id).toList()));
  }

  /// Withdraws consent and deletes every profile photo.
  Future<void> withdrawConsent() async {
    for (final p in state.photos) {
      await _store.deletePhoto(p.id);
    }
    await save(state.copyWith(photos: const [], withdrawConsent: true));
  }
}

final profileProvider = NotifierProvider<ProfileNotifier, BodyProfile>(ProfileNotifier.new);
