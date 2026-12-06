import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// Thrown when a picked file can't be read as a photo.
class UnreadablePhoto implements Exception {
  const UnreadablePhoto();

  @override
  String toString() => 'This photo couldn\'t be read. Try a JPEG or PNG.';
}

/// Prepares a picked photo before it is stored or sent anywhere:
/// turns it the right way up, removes location and camera details (EXIF),
/// shrinks it to at most [maxSide] pixels and saves it as JPEG.
Future<Uint8List> cleanPhoto(Uint8List bytes, {int maxSide = 1600}) => compute(_clean, (bytes, maxSide));

Uint8List _clean((Uint8List, int) args) {
  final (bytes, maxSide) = args;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const UnreadablePhoto();
  var photo = img.bakeOrientation(decoded);
  final longest = math.max(photo.width, photo.height);
  if (longest > maxSide) {
    photo = img.copyResize(
      photo,
      width: photo.width >= photo.height ? maxSide : null,
      height: photo.height > photo.width ? maxSide : null,
      interpolation: img.Interpolation.average,
    );
  }
  photo.exif = img.ExifData();
  if (photo.hasAlpha) photo = photo.convert(numChannels: 3); // JPEG has no transparency
  return img.encodeJpg(photo, quality: 85);
}
