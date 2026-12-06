import 'dart:math' as math;
import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

/// Builds a synthetic GPS blob using the documented layout, then checks the
/// round trip: the parser must recover the coordinates we started with.
Uint8List buildGpsBlob({
  required int startTs,
  required double startLatDeg,
  required double startLonDeg,
  required List<({int dt, double dlatDeg, double dlonDeg})> steps,
  bool altitude = false,
}) {
  const deg2rad = 0.017453292519943;
  const radius = 6378245.0;

  final headerLen = altitude ? 70 : 62;
  final recordSize = altitude ? 19 : 15;
  final out = Uint8List(headerLen + steps.length * recordSize + 1);
  final view = ByteData.sublistView(out);

  out[0x20] = altitude ? 0x03 : 0x00;
  view.setUint32(0x21, startTs, Endian.little);
  view.setFloat64(0x25, startLonDeg, Endian.little);
  view.setFloat64(0x2D, startLatDeg, Endian.little);
  if (altitude) view.setFloat64(0x35, 40.0, Endian.little);

  final startLat = startLatDeg * deg2rad;
  final startLon = startLonDeg * deg2rad;
  final cosLat = math.cos(startLat);

  var off = headerLen;
  for (final s in steps) {
    // Inverse of the parser's reconstruction.
    final lat = (s.dlatDeg * deg2rad) * radius;
    final lon = (s.dlonDeg * deg2rad) * radius * cosLat;
    view.setInt16(off, s.dt, Endian.little);
    off += 2;
    view.setInt16(off, 0, Endian.little);
    off += 2;
    view.setFloat32(off, lon, Endian.little);
    off += 4;
    view.setFloat32(off, lat, Endian.little);
    off += 4;
    off += 3; // accuracy, velocity, paused
    if (altitude) {
      view.setInt16(off, 40, Endian.little);
      off += 4;
    }
  }
  return out;
}

void main() {
  test('parses a no-altitude track', () {
    final blob = buildGpsBlob(
      startTs: 1796200000,
      startLatDeg: 3.1390,
      startLonDeg: 101.6869,
      steps: const [
        (dt: 10, dlatDeg: 0.0002, dlonDeg: 0.0002),
        (dt: 12, dlatDeg: 0.0003, dlonDeg: 0.0001),
      ],
    );
    final pts = parseHuaweiGps(blob);
    expect(pts.length, 2);
    expect(pts[0].timestampSec, 1796200010);
    expect(pts[1].timestampSec, 1796200022);
    // Deltas are float32 on the wire, so ~1e-5 deg (~1 m) is the floor.
    expect(pts[0].latitude, closeTo(3.1392, 1e-4));
    expect(pts[0].longitude, closeTo(101.6871, 1e-4));
    expect(pts[0].altitude, isNull);
  });

  test('parses a track with altitude', () {
    final blob = buildGpsBlob(
      startTs: 1796200000,
      startLatDeg: 3.1390,
      startLonDeg: 101.6869,
      altitude: true,
      steps: const [
        (dt: 5, dlatDeg: 0.0001, dlonDeg: 0.0001),
        (dt: 5, dlatDeg: -0.0001, dlonDeg: -0.0001),
        (dt: 5, dlatDeg: 0.0, dlonDeg: 0.0),
      ],
    );
    final pts = parseHuaweiGps(blob);
    expect(pts.length, 3);
    expect(pts[0].altitude, 40.0);
    expect(pts[2].latitude, closeTo(3.1390, 1e-4));
  });

  test('empty input is safe', () {
    expect(parseHuaweiGps(Uint8List(0)), isEmpty);
    expect(parseHuaweiGps(Uint8List(10)), isEmpty);
  });

  test('GPX output is well-formed for Strava', () {
    final gpx = buildGpx(
      name: 'Test run',
      type: 'Outdoor run',
      points: const [
        TrackPoint(
            timestampSec: 1796200000,
            latitude: 3.1390,
            longitude: 101.6869,
            altitude: 42.5),
      ],
    );
    expect(gpx, contains('<gpx version="1.1"'));
    expect(gpx, contains('lat="3.1390000"'));
    expect(gpx, contains('<ele>42.5</ele>'));
    expect(gpx, contains('</gpx>'));
  });
}
