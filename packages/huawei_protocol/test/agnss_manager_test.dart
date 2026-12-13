import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

/// Minimal transport: records every frame the manager pushes at the band.
class RecordingTransport implements HuaweiTransport {
  final List<Uint8List> sent = [];
  final _incoming = StreamController<Uint8List>.broadcast();

  @override
  Stream<Uint8List> get incomingChunks => _incoming.stream;

  @override
  Stream<bool> get connectionState => Stream<bool>.value(true);

  @override
  Future<void> sendFrames(List<Uint8List> frames) async {
    sent.addAll(frames);
  }

  /// Service/command of every recorded frame, read from the plaintext body.
  List<String> get services =>
      sent.map((f) => '${f[4].toRadixString(16)}/${f[5].toRadixString(16)}').toList();
}

class FixedAgnssSource implements AgnssSource {
  FixedAgnssSource(this.bytes);
  final Uint8List? bytes;
  int fetches = 0;

  @override
  Future<({String fileName, Uint8List bytes})?> fetch() async {
    fetches++;
    final b = bytes;
    return b == null ? null : (fileName: 'HW_AGNSS_RTCM_33', bytes: b);
  }
}

class FixedPgnssSource implements PgnssSource {
  FixedPgnssSource(this.files, {this.skip});
  final Map<String, Uint8List>? files;
  final String? skip;

  @override
  String? lastSkipReason;

  @override
  Future<Map<String, Uint8List>?> fetchAll() async {
    lastSkipReason = skip;
    return files;
  }
}

const _pgnssUrl =
    'com.huawei.higeo_dataModule_PGNSSConfig?type=HW_EEV2/HW_PGNSS_PRED;';

HuaweiTlv ephemerisWant(String url) => HuaweiTlv()
  ..putTlv(
    0x81,
    HuaweiTlv()
      ..putByte(0x04, 0x1e)
      ..putByte(0x05, 0x01)
      ..putString(0x06, url),
  );

Uint8List rtcmStub([int n = 128]) {
  // 0xD3 preamble then filler: enough for the manager, which never parses RTCM.
  final b = Uint8List(n);
  b[0] = 0xD3;
  for (var i = 1; i < n; i++) {
    b[i] = i & 0xFF;
  }
  return b;
}

DecodedPacket packet(int serviceId, int commandId, HuaweiTlv? tlv) => DecodedPacket(
      serviceId: serviceId,
      commandId: commandId,
      tlv: tlv,
      rawPayload: Uint8List(0),
      wasEncrypted: true,
    );

({AgnssManager manager, RecordingTransport transport, ParamsProvider params})
    build({
  Uint8List? bytes,
  Future<({CoarseFix? fix, String? error})> Function()? coarseFix,
  Duration offerTimeout = const Duration(minutes: 2),
}) {
  final transport = RecordingTransport();
  final params = ParamsProvider()..secretKey = Uint8List(32);
  final dispatcher = PacketDispatcher(transport: transport, params: params);
  return (
    manager: AgnssManager(
      dispatcher: dispatcher,
      source: FixedAgnssSource(bytes ?? rtcmStub()),
      coarseFix: coarseFix,
      offerTimeout: offerTimeout,
      log: (_) {},
    ),
    transport: transport,
    params: params,
  );
}

void main() {
  group('AgnssManager receipt', () {
    test('1C/06 status=1 is the only thing that counts as synced', () async {
      final b = build(
        coarseFix: () async => (
          fix: CoarseFix(lat: 3.1390, lon: 101.7560, unixS: 1765623600, altM: 40),
          error: null,
        ),
      );
      await b.manager.triggerUpdate();
      expect(b.manager.active, isTrue, reason: 'offered, not yet acked');
      expect(b.manager.receipt, isNull);

      await b.manager.handle(packet(
        GpsFileService.id,
        GpsFileCompleteRequest.cmdId,
        HuaweiTlv()..putByte(0x01, 0x01),
      ));

      final r = b.manager.receipt!;
      expect(r.acked, isTrue);
      expect(r.status, 1);
      expect(r.bytes, greaterThan(0));
      expect(r.coarseSent, isTrue);
      expect(r.lat, closeTo(3.1390, 1e-9));
      expect(b.manager.active, isFalse);
      expect(b.manager.lastUploadedBytes, greaterThan(0));
      expect(r.describe(), contains('ACK ✓'));
      expect(r.describe(), contains('Coords 3.14°N, 101.76°E'));
    });

    test('a rejected transfer says why and never claims fresh data', () async {
      final b = build();
      await b.manager.triggerUpdate();
      await b.manager.handle(packet(
        GpsFileService.id,
        GpsFileCompleteRequest.cmdId,
        HuaweiTlv()..putByte(0x01, 0x03),
      ));

      final r = b.manager.receipt!;
      expect(r.acked, isFalse);
      expect(r.error, contains('status=0x03'));
      expect(b.manager.lastUploadedAt, isNull, reason: 'no fake freshness');
      expect(r.describe(), startsWith('AGNSS failed:'));
    });

    test('coarse position is pushed as 18/07 then 18/03 before the offer',
        () async {
      final b = build(
        coarseFix: () async => (
          fix: CoarseFix(lat: 3.1, lon: 101.7, unixS: 1765623600, accuracyM: 12),
          error: null,
        ),
      );
      await b.manager.triggerUpdate();
      final s = b.transport.services;
      final i07 = s.indexOf('18/7');
      final i03 = s.indexOf('18/3');
      final i0404 = s.indexOf('18/4');
      final i1f03 = s.indexOf('1f/3');
      expect(i07, greaterThanOrEqualTo(0), reason: 'CurrentGpsPacket sent');
      expect(i03, greaterThan(i07), reason: 'GpsDataPacket after the timestamp');
      expect(i0404, greaterThan(i03), reason: 'GPS config after the hint');
      expect(i1f03, greaterThan(i0404), reason: 'ephemeris offer last');
    });

    test('the band-initiated flow also carries the coarse hint', () async {
      final b = build(
        coarseFix: () async => (
          fix: CoarseFix(lat: 3.1, lon: 101.7, unixS: 1765623600),
          error: null,
        ),
      );
      // 1F/01: the band asks whether we have ephemeris.
      await b.manager.handle(packet(
        EphemerisService.id,
        EphemerisRequest.cmdId,
        HuaweiTlv()
          ..putTlv(0x81, HuaweiTlv()..putByte(0x02, 0x01)..putInt(0x03, 1797174087)),
      ));
      // 1F/02: it names HW_AGNSS.
      await b.manager.handle(packet(
        EphemerisService.id,
        EphemerisDataRequest.cmdId,
        ephemerisWant('higeo/v1/gnssinfo?type=0x0004/HW_AGNSS'),
      ));
      final firstHint = b.transport.services.indexOf('18/7');
      final offer = b.transport.services.indexOf('1f/3');
      expect(firstHint, greaterThanOrEqualTo(0), reason: 'hint before 1F/03');
      expect(offer, greaterThan(firstHint));

      // 1C/06 status=1: transfer accepted, push the hint again for the search.
      await b.manager.handle(packet(
        GpsFileService.id,
        GpsFileCompleteRequest.cmdId,
        HuaweiTlv()..putByte(0x01, 0x01),
      ));
      final hints = b.transport.services.where((s) => s == '18/7').length;
      expect(hints, 2, reason: 'hint before the offer and after the ACK');
      expect(b.manager.receipt!.coarseSent, isTrue);
      expect(b.manager.receipt!.acked, isTrue);
    });

    test('a missing phone fix is reported, not silently skipped', () async {
      final b = build(
        coarseFix: () async =>
            (fix: null, error: 'Location permission denied'),
      );
      await b.manager.triggerUpdate();
      await b.manager.handle(packet(
        GpsFileService.id,
        GpsFileCompleteRequest.cmdId,
        HuaweiTlv()..putByte(0x01, 0x01),
      ));
      final r = b.manager.receipt!;
      expect(r.coarseSent, isFalse);
      expect(r.describe(), contains('no phone fix'));
      // The hint is skipped but the offer still goes out.
      expect(b.transport.services, contains('1f/3'));
    });

    test('an offer the band ignores un-wedges the status', () async {
      final b = build(offerTimeout: const Duration(milliseconds: 40));
      await b.manager.triggerUpdate();
      expect(b.manager.active, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(b.manager.active, isFalse, reason: 'watchdog cleared the offer');
      expect(b.manager.receipt!.error, contains('never acknowledged'));
    });

    test('an unreachable endpoint is a receipt, not a stale success', () async {
      final transport = RecordingTransport();
      final dispatcher = PacketDispatcher(
        transport: transport,
        params: ParamsProvider()..secretKey = Uint8List(32),
      );
      final manager = AgnssManager(
        dispatcher: dispatcher,
        source: FixedAgnssSource(null),
        coarseFix: null,
        log: (_) {},
      );
      expect(await manager.triggerUpdate(), isFalse);
      expect(manager.receipt!.error, contains('unreachable or empty'));
      expect(transport.sent, isEmpty, reason: 'nothing offered to the band');
    });
  });

  group('HttpAgnssSource payload guard', () {
    Future<HttpServer> serve(int status, List<int> body) async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((req) async {
        req.response.statusCode = status;
        req.response.add(body);
        await req.response.close();
      });
      return s;
    }

    test('an HTML 200 body is refused instead of uploaded', () async {
      final s = await serve(200, utf8.encode('<html><body>404 Not Found</body></html>'));
      final src = HttpAgnssSource(url: 'http://127.0.0.1:${s.port}/x');
      expect(await src.fetch(), isNull);
      await s.close(force: true);
    });

    test('real RTCM 3.3 bytes are accepted and keep their size', () async {
      final bytes = rtcmStub(7392);
      final s = await serve(200, bytes);
      final src = HttpAgnssSource(url: 'http://127.0.0.1:${s.port}/x');
      final got = await src.fetch();
      expect(got, isNotNull);
      expect(got!.bytes.length, 7392);
      expect(got.fileName, 'HW_AGNSS_RTCM_33');
      await s.close(force: true);
    });
  });

  group('AgnssManager PGNSS refusal', () {
    AgnssManager withPgnss(FixedPgnssSource src, RecordingTransport t) {
      final dispatcher = PacketDispatcher(
        transport: t,
        params: ParamsProvider()..secretKey = Uint8List(32),
      );
      return AgnssManager(
        dispatcher: dispatcher,
        source: FixedAgnssSource(rtcmStub()),
        pgnssSource: src,
        coarseFix: null,
        log: (_) {},
      );
    }

    test('an expired PGNSS window is refused with 1F/03 01=05', () async {
      final t = RecordingTransport();
      final src = FixedPgnssSource(null,
          skip: 'PGNSS expired (window ended 2026-12-12T18:00:00.000Z)');
      final m = withPgnss(src, t);
      await m.handle(packet(
        EphemerisService.id,
        EphemerisDataRequest.cmdId,
        ephemerisWant(_pgnssUrl),
      ));
      expect(t.services, ['1f/3'], reason: 'only the refusal goes out');
      expect(m.lastPgnssSkip, contains('PGNSS expired'));
      expect(m.active, isFalse, reason: 'nothing left hanging');
    });

    test('a non-1 PGNSS 1C/06 never stamps freshness', () async {
      final t = RecordingTransport();
      final src = FixedPgnssSource({'HW_PGNSS_GPS': rtcmStub()});
      final m = withPgnss(src, t);
      await m.handle(packet(
        EphemerisService.id,
        EphemerisDataRequest.cmdId,
        ephemerisWant(_pgnssUrl),
      ));
      await m.handle(packet(
        GpsFileService.id,
        GpsFileCompleteRequest.cmdId,
        HuaweiTlv()..putByte(0x01, 0x03),
      ));
      expect(m.receipt!.kind, 'pgnss');
      expect(m.receipt!.acked, isFalse);
      expect(m.lastUploadedAt, isNull, reason: 'no premature fresh flag');
      expect(m.active, isFalse);
    });

    test('a healthy PGNSS pass does stamp freshness', () async {
      final t = RecordingTransport();
      final src = FixedPgnssSource({'HW_PGNSS_GPS': rtcmStub()});
      final m = withPgnss(src, t);
      await m.handle(packet(
        EphemerisService.id,
        EphemerisDataRequest.cmdId,
        ephemerisWant(_pgnssUrl),
      ));
      await m.handle(packet(
        GpsFileService.id,
        GpsFileCompleteRequest.cmdId,
        HuaweiTlv()..putByte(0x01, 0x01),
      ));
      expect(m.receipt!.acked, isTrue);
      expect(m.lastUploadedAt, isNotNull);
    });
  });

  group('AgnssReceipt', () {
    test('json round-trips', () {
      final r = AgnssReceipt(
        at: DateTime.utc(2026, 12, 13, 10, 6, 15),
        kind: 'agnss',
        bytes: 7392,
        file: 'HW_AGNSS_RTCM_33',
        acked: true,
        status: 1,
        lat: 3.139,
        lon: 101.756,
        coarseSent: true,
      );
      final back = AgnssReceipt.fromJson(r.toJson())!;
      expect(back.acked, isTrue);
      expect(back.bytes, 7392);
      expect(back.lat, closeTo(3.139, 1e-9));
      expect(
        back.describe(DateTime.utc(2026, 12, 13, 10, 8, 15)),
        'AGNSS synced · 7.2 KB · ACK ✓ · Coords 3.14°N, 101.76°E · 2m ago',
      );
    });

    test('a malformed blob is not a receipt', () {
      expect(AgnssReceipt.fromJson({'bytes': 1}), isNull);
    });
  });
}
