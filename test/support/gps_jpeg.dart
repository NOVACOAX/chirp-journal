import 'dart:typed_data';

import 'package:image/image.dart' as img;
// ignore: implementation_imports
import 'package:image/src/util/rational.dart' as img_r;

/// A small JPEG whose EXIF GPS holds [lat]/[lon] as degrees, minutes and
/// seconds, the way phone cameras write it.
Uint8List jpegWithGps(double lat, double lon) {
  final image = img.Image(width: 8, height: 8);
  List<img_r.Rational> dms(double v) {
    final a = v.abs();
    final d = a.floor();
    final m = ((a - d) * 60).floor();
    final s = ((a - d) * 60 - m) * 60;
    return [
      img_r.Rational(d, 1),
      img_r.Rational(m, 1),
      img_r.Rational((s * 10000).round(), 10000),
    ];
  }

  final gps = image.exif.gpsIfd;
  gps['GPSLatitudeRef'] = img.IfdValueAscii(lat < 0 ? 'S' : 'N');
  gps['GPSLatitude'] = img.IfdValueRational.list(dms(lat));
  gps['GPSLongitudeRef'] = img.IfdValueAscii(lon < 0 ? 'W' : 'E');
  gps['GPSLongitude'] = img.IfdValueRational.list(dms(lon));
  return img.encodeJpg(image);
}

