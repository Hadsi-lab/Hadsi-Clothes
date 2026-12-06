import 'dart:convert';
import 'dart:typed_data';

import '../../data/local_store.dart';
import 'remote_drive.dart';

/// What one sync run did.
class SyncReport {
  const SyncReport({
    this.localChanged = false,
    this.remoteChanged = false,
    this.photosUp = 0,
    this.photosDown = 0,
  });
  final bool localChanged;
  final bool remoteChanged;
  final int photosUp;
  final int photosDown;
}

/// Result of merging two copies of the data.
class MergeResult {
  MergeResult(this.docs, this.tombstones);

  /// Collection name → id → document.
  final Map<String, Map<String, Map<String, dynamic>>> docs;
  final Map<String, DateTime> tombstones;
}

/// Two-way sync between [LocalStore] and a [RemoteDrive].
///
/// Data lives in one JSON file; each record carries `updatedAt` and the newer
/// copy wins. Deletions are kept as tombstones so they spread to every device.
/// Photos are immutable files named by id.
class SyncEngine {
  SyncEngine(this.local, this.remote, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final LocalStore local;
  final RemoteDrive remote;
  final DateTime Function() _clock;

  static const dataFile = 'wearwise-data.json';
  static const schema = 1;
  static const tombstoneTtl = Duration(days: 90);

  static String photoFile(String id) => 'photo-$id.jpg';
  static String? photoIdFromFile(String name) =>
      name.startsWith('photo-') && name.endsWith('.jpg') ? name.substring(6, name.length - 4) : null;

  Future<SyncReport> run() async {
    final files = await remote.list();
    final byName = {for (final f in files) f.name: f};

    // 1. Records.
    final remoteData = byName[dataFile] == null
        ? const <String, dynamic>{}
        : jsonDecode(utf8.decode(await remote.download(byName[dataFile]!))) as Map<String, dynamic>;
    final remoteDocs = _docsFrom(remoteData);
    final remoteTombs = _tombsFrom(remoteData);
    final localDocs = {for (final c in syncedCollections) c.name: local.all(c)};
    final localTombs = local.tombstones();

    final merged = merge(localDocs, localTombs, remoteDocs, remoteTombs, now: _clock());

    final put = <Collection, Map<String, Map<String, dynamic>>>{};
    final del = <Collection, Set<String>>{};
    for (final c in syncedCollections) {
      final want = merged.docs[c.name]!;
      final have = localDocs[c.name]!;
      put[c] = {
        for (final e in want.entries)
          if (!_sameJson(have[e.key], e.value)) e.key: e.value,
      };
      del[c] = have.keys.where((id) => !want.containsKey(id)).toSet();
    }
    final localChanged = put.values.any((m) => m.isNotEmpty) ||
        del.values.any((s) => s.isNotEmpty) ||
        !_sameTombs(localTombs, merged.tombstones);

    final remoteChanged = !_sameJson(remoteDocs, merged.docs) || !_sameTombs(remoteTombs, merged.tombstones);
    if (remoteChanged || byName[dataFile] == null) {
      final out = {
        'schema': schema,
        'updatedAt': _clock().toUtc().toIso8601String(),
        'collections': merged.docs,
        'tombstones': {for (final e in merged.tombstones.entries) e.key: e.value.toUtc().toIso8601String()},
      };
      await remote.upload(dataFile, Uint8List.fromList(utf8.encode(jsonEncode(out))),
          existing: byName[dataFile], contentType: 'application/json');
    }

    // 2. Photos.
    final referenced = <String>{
      for (final item in merged.docs[Collection.items.name]!.values)
        ...List<String>.from(item['photoIds'] as List? ?? const []),
      for (final profile in merged.docs[Collection.profile.name]!.values)
        for (final p in (profile['photos'] as List? ?? const [])) (p as Map)['id'] as String,
    };
    final deadPhotos = {
      for (final k in merged.tombstones.keys)
        if (k.startsWith('photo/')) k.substring(6),
    };
    final remotePhotos = {
      for (final f in files)
        ?photoIdFromFile(f.name): f,
    };
    final localPhotos = local.photoIds().toSet();

    var up = 0;
    for (final id in referenced.difference(deadPhotos)) {
      if (localPhotos.contains(id) && !remotePhotos.containsKey(id)) {
        await remote.upload(photoFile(id), local.photo(id)!, contentType: 'image/jpeg');
        up++;
      }
    }
    final downloaded = <String, Uint8List>{};
    for (final id in referenced.difference(deadPhotos)) {
      if (!localPhotos.contains(id) && remotePhotos.containsKey(id)) {
        downloaded[id] = await remote.download(remotePhotos[id]!);
      }
    }
    for (final id in deadPhotos) {
      if (remotePhotos[id] case final f?) await remote.delete(f);
    }

    await local.applySync(
      put: put,
      delete: del,
      tombstones: localChanged ? merged.tombstones : null,
      photos: downloaded,
      deletePhotos: deadPhotos.intersection(localPhotos),
    );

    return SyncReport(
      localChanged: localChanged || downloaded.isNotEmpty,
      remoteChanged: remoteChanged,
      photosUp: up,
      photosDown: downloaded.length,
    );
  }

  /// Deletes everything Wearwise stored in the cloud folder.
  Future<void> wipeRemote() async {
    for (final f in await remote.list()) {
      if (f.name == dataFile || photoIdFromFile(f.name) != null) await remote.delete(f);
    }
  }

  // ---------------------------------------------------------------- merge

  /// Newest copy of each record wins; a deletion wins over any older edit.
  static MergeResult merge(
    Map<String, Map<String, Map<String, dynamic>>> localDocs,
    Map<String, DateTime> localTombs,
    Map<String, Map<String, Map<String, dynamic>>> remoteDocs,
    Map<String, DateTime> remoteTombs, {
    required DateTime now,
  }) {
    final tombs = <String, DateTime>{};
    for (final e in [...localTombs.entries, ...remoteTombs.entries]) {
      final existing = tombs[e.key];
      if (existing == null || e.value.isAfter(existing)) tombs[e.key] = e.value;
    }
    tombs.removeWhere((_, at) => now.difference(at) > tombstoneTtl);

    final docs = <String, Map<String, Map<String, dynamic>>>{};
    for (final c in syncedCollections) {
      final l = localDocs[c.name] ?? const {};
      final r = remoteDocs[c.name] ?? const {};
      final out = <String, Map<String, dynamic>>{};
      for (final id in {...l.keys, ...r.keys}) {
        final a = l[id];
        final b = r[id];
        final Map<String, dynamic> newer;
        if (a == null) {
          newer = b!;
        } else if (b == null) {
          newer = a;
        } else {
          newer = _stamp(b).isAfter(_stamp(a)) ? b : a;
        }
        final deletedAt = tombs['${c.name}/$id'];
        if (deletedAt != null && !_stamp(newer).isAfter(deletedAt)) continue;
        if (deletedAt != null) tombs.remove('${c.name}/$id'); // Edited after the delete: keep it.
        out[id] = newer;
      }
      docs[c.name] = out;
    }
    return MergeResult(docs, tombs);
  }

  static DateTime _stamp(Map<String, dynamic> doc) =>
      DateTime.tryParse(doc['updatedAt'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  static Map<String, Map<String, Map<String, dynamic>>> _docsFrom(Map<String, dynamic> data) {
    final cols = (data['collections'] as Map?) ?? const {};
    return {
      for (final c in syncedCollections)
        c.name: {
          for (final e in ((cols[c.name] as Map?) ?? const {}).entries)
            e.key as String: Map<String, dynamic>.from(e.value as Map),
        },
    };
  }

  static Map<String, DateTime> _tombsFrom(Map<String, dynamic> data) => {
        for (final e in ((data['tombstones'] as Map?) ?? const {}).entries)
          e.key as String: ?DateTime.tryParse(e.value as String),
      };

  static bool _sameJson(Object? a, Object? b) => jsonEncode(_canon(a)) == jsonEncode(_canon(b));

  /// Same data in a fixed key order, so equal maps encode identically.
  static Object? _canon(Object? v) => switch (v) {
        Map() => {for (final k in (v.keys.map((k) => '$k').toList()..sort())) k: _canon(v[k])},
        List() => [for (final x in v) _canon(x)],
        _ => v,
      };

  static bool _sameTombs(Map<String, DateTime> a, Map<String, DateTime> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key]?.isAtSameMomentAs(e.value) ?? false);
}
