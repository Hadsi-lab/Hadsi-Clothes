import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:hive_ce_flutter/hive_ce_flutter.dart';

/// Collections of JSON documents the app stores.
enum Collection {
  items,
  outfits,
  shopping,

  /// The user's body profile (doc id 'me'): style, photos for try-on, consent.
  profile,

  /// Device-only settings (sign-in state, sync status). Never synced.
  settings,

  /// Records of deletions ("collection/id" or "photo/id" → deletedAt),
  /// so a delete on one device removes the record everywhere.
  tombstones,
}

/// Collections mirrored to the user's cloud storage.
const syncedCollections = [Collection.items, Collection.outfits, Collection.shopping, Collection.profile];

/// Device-local storage for JSON documents and photos.
///
/// This is the offline copy; [SyncService] mirrors it to the user's
/// Google Drive or OneDrive app folder.
abstract class LocalStore {
  // ---- storage primitives, implemented per backend -------------------------

  Map<String, Map<String, dynamic>> all(Collection c);
  Map<String, dynamic>? get(Collection c, String id);
  Uint8List? photo(String id);
  Iterable<String> photoIds();

  Future<void> rawPut(Collection c, String id, Map<String, dynamic> doc);
  Future<void> rawDelete(Collection c, String id);
  Future<void> rawPutPhoto(String id, Uint8List bytes);
  Future<void> rawDeletePhoto(String id);
  Future<void> rawClear();

  // ---- user-facing operations ----------------------------------------------

  final _changes = StreamController<void>.broadcast();

  /// Fires after the user changes anything that is synced.
  Stream<void> get changes => _changes.stream;

  Future<void> put(Collection c, String id, Map<String, dynamic> doc) async {
    await rawPut(c, id, doc);
    if (syncedCollections.contains(c)) {
      await rawDelete(Collection.tombstones, '${c.name}/$id');
      _changes.add(null);
    }
  }

  Future<void> delete(Collection c, String id) async {
    await rawDelete(c, id);
    if (syncedCollections.contains(c)) {
      await _tombstone('${c.name}/$id');
      _changes.add(null);
    }
  }

  Future<void> putPhoto(String id, Uint8List bytes) async {
    await rawPutPhoto(id, bytes);
    _changes.add(null);
  }

  Future<void> deletePhoto(String id) async {
    await rawDeletePhoto(id);
    await _tombstone('photo/$id');
    _changes.add(null);
  }

  /// Removes everything stored on this device.
  Future<void> clearAll() => rawClear();

  /// Deletions not yet known to be everywhere: key → when deleted.
  Map<String, DateTime> tombstones() => {
        for (final e in all(Collection.tombstones).entries)
          e.key: DateTime.tryParse(e.value['deletedAt'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      };

  Future<void> _tombstone(String key) =>
      rawPut(Collection.tombstones, key, {'deletedAt': DateTime.now().toUtc().toIso8601String()});

  /// Writes the result of a sync without raising [changes].
  Future<void> applySync({
    Map<Collection, Map<String, Map<String, dynamic>>> put = const {},
    Map<Collection, Set<String>> delete = const {},
    Map<String, DateTime>? tombstones,
    Map<String, Uint8List> photos = const {},
    Set<String> deletePhotos = const {},
  }) async {
    for (final e in put.entries) {
      for (final d in e.value.entries) {
        await rawPut(e.key, d.key, d.value);
      }
    }
    for (final e in delete.entries) {
      for (final id in e.value) {
        await rawDelete(e.key, id);
      }
    }
    if (tombstones != null) {
      for (final key in all(Collection.tombstones).keys.toList()) {
        if (!tombstones.containsKey(key)) await rawDelete(Collection.tombstones, key);
      }
      for (final e in tombstones.entries) {
        await rawPut(Collection.tombstones, e.key, {'deletedAt': e.value.toUtc().toIso8601String()});
      }
    }
    for (final e in photos.entries) {
      await rawPutPhoto(e.key, e.value);
    }
    for (final id in deletePhotos) {
      await rawDeletePhoto(id);
    }
  }
}

/// Hive-backed store: files on iOS/Android, IndexedDB in the browser.
class HiveLocalStore extends LocalStore {
  HiveLocalStore._(this._docs, this._photos);

  final Map<Collection, Box<String>> _docs;
  final Box<Uint8List> _photos;

  static Future<HiveLocalStore> open() async {
    await Hive.initFlutter('wearwise');
    final docs = <Collection, Box<String>>{
      for (final c in Collection.values) c: await Hive.openBox<String>('docs_${c.name}'),
    };
    final photos = await Hive.openBox<Uint8List>('photos');
    return HiveLocalStore._(docs, photos);
  }

  @override
  Map<String, Map<String, dynamic>> all(Collection c) {
    final box = _docs[c]!;
    return {
      for (final key in box.keys)
        key as String: Map<String, dynamic>.from(jsonDecode(box.get(key)!) as Map),
    };
  }

  @override
  Map<String, dynamic>? get(Collection c, String id) {
    final raw = _docs[c]!.get(id);
    return raw == null ? null : Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  @override
  Uint8List? photo(String id) => _photos.get(id);

  @override
  Iterable<String> photoIds() => _photos.keys.cast<String>();

  @override
  Future<void> rawPut(Collection c, String id, Map<String, dynamic> doc) => _docs[c]!.put(id, jsonEncode(doc));

  @override
  Future<void> rawDelete(Collection c, String id) => _docs[c]!.delete(id);

  @override
  Future<void> rawPutPhoto(String id, Uint8List bytes) => _photos.put(id, bytes);

  @override
  Future<void> rawDeletePhoto(String id) => _photos.delete(id);

  @override
  Future<void> rawClear() async {
    for (final b in _docs.values) {
      await b.clear();
    }
    await _photos.clear();
  }
}

/// In-memory store for tests and previews.
class MemoryLocalStore extends LocalStore {
  final Map<Collection, Map<String, Map<String, dynamic>>> _docs = {
    for (final c in Collection.values) c: {},
  };
  final Map<String, Uint8List> _photos = {};

  @override
  Map<String, Map<String, dynamic>> all(Collection c) => Map.of(_docs[c]!);

  @override
  Map<String, dynamic>? get(Collection c, String id) => _docs[c]![id];

  @override
  Uint8List? photo(String id) => _photos[id];

  @override
  Iterable<String> photoIds() => _photos.keys.toList();

  @override
  Future<void> rawPut(Collection c, String id, Map<String, dynamic> doc) async =>
      _docs[c]![id] = jsonDecode(jsonEncode(doc)) as Map<String, dynamic>;

  @override
  Future<void> rawDelete(Collection c, String id) async => _docs[c]!.remove(id);

  @override
  Future<void> rawPutPhoto(String id, Uint8List bytes) async => _photos[id] = bytes;

  @override
  Future<void> rawDeletePhoto(String id) async => _photos.remove(id);

  @override
  Future<void> rawClear() async {
    for (final m in _docs.values) {
      m.clear();
    }
    _photos.clear();
  }
}
