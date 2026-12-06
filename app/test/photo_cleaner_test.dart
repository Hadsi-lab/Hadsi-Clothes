import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:wearwise/services/photo_cleaner.dart';

void main() {
  test('turns photos upright, removes EXIF and shrinks them to JPEG', () async {
    // A 3000x2000 photo stored sideways, with a GPS position in its EXIF.
    final photo = img.Image(width: 3000, height: 2000);
    img.fill(photo, color: img.ColorRgb8(20, 40, 120));
    photo.exif.imageIfd['Orientation'] = 6; // rotate 90° to display
    photo.exif.gpsIfd['GPSLatitude'] = img.IfdValueRational(33, 1);
    final original = img.encodeJpg(photo);
    expect(img.decodeJpg(original)!.exif.gpsIfd.isEmpty, isFalse);

    final cleaned = await cleanPhoto(original);
    expect(cleaned.sublist(0, 2), [0xff, 0xd8]);
    final back = img.decodeJpg(cleaned)!;
    expect((back.width, back.height), (1067, 1600), reason: 'upright and at most 1600 px');
    expect(back.exif.gpsIfd.isEmpty, isTrue);
    expect(back.exif.imageIfd.hasOrientation, isFalse);
  });

  test('small PNGs become JPEGs at their own size', () async {
    final png = img.encodePng(img.Image(width: 40, height: 30, numChannels: 4));
    final back = img.decodeJpg(await cleanPhoto(png))!;
    expect((back.width, back.height), (40, 30));
  });

  test('files that are not photos are refused', () {
    expect(() => cleanPhoto(Uint8List.fromList([1, 2, 3, 4])), throwsA(isA<UnreadablePhoto>()));
  });
}
