import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wearwise/data/local_store.dart';
import 'package:wearwise/services/sync/remote_drive.dart';
import 'package:wearwise/services/sync/sync_engine.dart';

Map<String, dynamic> item(String id, String name, DateTime at, {List<String> photos = const []}) => {
      'id': id,
      'name': name,
      'category': 'top',
      'photoIds': photos,
      'updatedAt': at.toUtc().toIso8601String(),
    };

void main() {
  final t0 = DateTime.utc(2026, 12, 1, 10);
  late MemoryDrive drive;
  late MemoryLocalStore a;
  late MemoryLocalStore b;

  Future<SyncReport> sync(LocalStore s) => SyncEngine(s, drive, clock: () => t0.add(const Duration(days: 1))).run();

  setUp(() {
    drive = MemoryDrive();
    a = MemoryLocalStore();
    b = MemoryLocalStore();
  });

  test('a new item and its photo reach the second device', () async {
    await a.putPhoto('p1', Uint8List.fromList([1, 2, 3]));
    await a.put(Collection.items, 'i1', item('i1', 'Shirt', t0, photos: ['p1']));

    final up = await sync(a);
    expect(up.photosUp, 1);
    expect(drive.files.keys, containsAll([SyncEngine.dataFile, 'photo-p1.jpg']));

    final down = await sync(b);
    expect(down.localChanged, isTrue);
    expect(down.photosDown, 1);
    expect(b.get(Collection.items, 'i1')!['name'], 'Shirt');
    expect(b.photo('p1'), [1, 2, 3]);
  });

  test('the newer edit wins', () async {
    await a.put(Collection.items, 'i1', item('i1', 'Old', t0));
    await sync(a);
    await sync(b);
    await b.put(Collection.items, 'i1', item('i1', 'New', t0.add(const Duration(minutes: 5))));
    await a.put(Collection.items, 'i1', item('i1', 'Older edit', t0.add(const Duration(minutes: 1))));

    await sync(b);
    await sync(a);
    expect(a.get(Collection.items, 'i1')!['name'], 'New');
    await sync(b);
    expect(b.get(Collection.items, 'i1')!['name'], 'New');
  });

  test('different records edited on two devices both survive', () async {
    await a.put(Collection.items, 'i1', item('i1', 'A', t0));
    await b.put(Collection.items, 'i2', item('i2', 'B', t0));
    await sync(a);
    await sync(b);
    await sync(a);
    expect(a.all(Collection.items).keys, unorderedEquals(['i1', 'i2']));
    expect(b.all(Collection.items).keys, unorderedEquals(['i1', 'i2']));
  });

  test('a delete spreads, and removes the photo from the cloud', () async {
    await a.putPhoto('p1', Uint8List.fromList([9]));
    await a.put(Collection.items, 'i1', item('i1', 'Shirt', t0, photos: ['p1']));
    await sync(a);
    await sync(b);

    await a.delete(Collection.items, 'i1');
    await a.deletePhoto('p1');
    await sync(a);
    expect(drive.files.containsKey('photo-p1.jpg'), isFalse);

    await sync(b);
    expect(b.get(Collection.items, 'i1'), isNull);
    expect(b.photo('p1'), isNull);
  });

  test('an edit made after a delete keeps the record', () async {
    await a.put(Collection.items, 'i1', item('i1', 'Shirt', t0));
    await sync(a);
    await sync(b);
    await a.delete(Collection.items, 'i1'); // deleted "now" (real clock, before the edit below)
    await b.put(Collection.items, 'i1', item('i1', 'Edited', DateTime.now().toUtc().add(const Duration(hours: 1))));
    await sync(a);
    await sync(b);
    await sync(a);
    expect(a.get(Collection.items, 'i1')!['name'], 'Edited');
    expect(b.get(Collection.items, 'i1')!['name'], 'Edited');
  });

  test('a sync with nothing new uploads nothing', () async {
    await a.put(Collection.items, 'i1', item('i1', 'Shirt', t0));
    await sync(a);
    final before = drive.uploads;
    final r = await sync(a);
    expect(drive.uploads, before);
    expect(r.localChanged, isFalse);
    expect(r.remoteChanged, isFalse);
  });

  test('device-only settings are never uploaded', () async {
    await a.put(Collection.settings, 'auth', {'provider': 'google'});
    await sync(a);
    final data = jsonDecode(utf8.decode(drive.files[SyncEngine.dataFile]!)) as Map;
    expect((data['collections'] as Map).keys, unorderedEquals(['items', 'outfits', 'shopping', 'profile']));
  });

  test('old tombstones are dropped', () {
    final r = SyncEngine.merge(
      {},
      {'items/x': t0.subtract(const Duration(days: 200)), 'items/y': t0},
      {},
      {},
      now: t0,
    );
    expect(r.tombstones.keys, ['items/y']);
  });

  test('wipeRemote removes Wearwise files only', () async {
    drive.files['someone-elses.txt'] = Uint8List(1);
    await a.putPhoto('p1', Uint8List(1));
    await a.put(Collection.items, 'i1', item('i1', 'Shirt', t0, photos: ['p1']));
    await sync(a);
    await SyncEngine(a, drive).wipeRemote();
    expect(drive.files.keys, ['someone-elses.txt']);
  });
}
