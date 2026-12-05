import 'dart:convert';
import 'dart:typed_data';

import 'package:hive_ce_flutter/hive_ce_flutter.dart';

/// Collections of JSON documents the app stores.
enum Collection { items, outfits, shopping, settings }

/// Device-local storage for JSON documents and photos.
///
/// This is the offline copy. A sync service (see docs/DESIGN.md §3.1)
/// mirrors it to the user's Google Drive or OneDrive app folder.
abstract class LocalStore {
  Map<String, Map<String, dynamic>> all(Collection c);
  Map<String, dynamic>? get(Collection c, String id);
  Future<void> put(Collection c, String id, Map<String, dynamic> doc);
  Future<void> delete(Collection c, String id);

  Future<void> putPhoto(String id, Uint8List bytes);
  Uint8List? photo(String id);
  Future<void> deletePhoto(String id);

  /// Removes everything stored on this device.
  Future<void> clearAll();
}

/// Hive-backed store: files on iOS/Android, IndexedDB in the browser.
class HiveLocalStore implements LocalStore {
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
  Future<void> put(Collection c, String id, Map<String, dynamic> doc) => _docs[c]!.put(id, jsonEncode(doc));

  @override
  Future<void> delete(Collection c, String id) => _docs[c]!.delete(id);

  @override
  Future<void> putPhoto(String id, Uint8List bytes) => _photos.put(id, bytes);

  @override
  Uint8List? photo(String id) => _photos.get(id);

  @override
  Future<void> deletePhoto(String id) => _photos.delete(id);

  @override
  Future<void> clearAll() async {
    for (final b in _docs.values) {
      await b.clear();
    }
    await _photos.clear();
  }
}

/// In-memory store for tests and previews.
class MemoryLocalStore implements LocalStore {
  final Map<Collection, Map<String, Map<String, dynamic>>> _docs = {
    for (final c in Collection.values) c: {},
  };
  final Map<String, Uint8List> _photos = {};

  @override
  Map<String, Map<String, dynamic>> all(Collection c) => Map.of(_docs[c]!);

  @override
  Map<String, dynamic>? get(Collection c, String id) => _docs[c]![id];

  @override
  Future<void> put(Collection c, String id, Map<String, dynamic> doc) async =>
      _docs[c]![id] = jsonDecode(jsonEncode(doc)) as Map<String, dynamic>;

  @override
  Future<void> delete(Collection c, String id) async => _docs[c]!.remove(id);

  @override
  Future<void> putPhoto(String id, Uint8List bytes) async => _photos[id] = bytes;

  @override
  Uint8List? photo(String id) => _photos[id];

  @override
  Future<void> deletePhoto(String id) async => _photos.remove(id);

  @override
  Future<void> clearAll() async {
    for (final m in _docs.values) {
      m.clear();
    }
    _photos.clear();
  }
}
