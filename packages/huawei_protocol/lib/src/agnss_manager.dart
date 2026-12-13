import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'frame.dart';
import 'handshake_machine.dart' show PacketDispatcher;
import 'packets/ephemeris_packets.dart';
import 'packets/gps_assist_packets.dart';

/// A coarse phone position + UTC time used to warm the band's receiver.
///
/// Ephemeris alone tells the band *which* satellites exist; it does not tell the
/// receiver *where on Earth* it is. Without this hint the band still sweeps the
/// whole sky for a first fix, which is the 10-minute cold start seen outdoors.
class CoarseFix {
  final double lat;
  final double lon;
  final double? altM;
  final double? accuracyM;
  final int unixS;

  const CoarseFix({
    required this.lat,
    required this.lon,
    required this.unixS,
    this.altM,
    this.accuracyM,
  });
}

/// Supplies the AGNSS/RTCM file the band asks for.
abstract class AgnssSource {
  /// Returns `(fileName, bytes)` or null when nothing is available.
  Future<({String fileName, Uint8List bytes})?> fetch();
}

/// Serves whatever an HTTP endpoint returns (e.g. a self-hosted `huanode`).
///
/// Expected: `GET <url>` → raw **RTCM 3.3** stream (`0xD3` preamble),
/// enough bytes for the band to derive a GPS fix for a few hours
/// (~7.4 KB in the verified capture).
class HttpAgnssSource implements AgnssSource {
  final String url;
  final String fileName;
  final String? bearerToken;
  final Duration timeout;
  final void Function(String message)? log;

  HttpAgnssSource({
    required this.url,
    this.fileName = 'HW_AGNSS_RTCM_33',
    this.bearerToken,
    this.timeout = const Duration(seconds: 20),
    this.log,
  });

  @override
  Future<({String fileName, Uint8List bytes})?> fetch() async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
      final tok = bearerToken?.trim() ?? '';
      if (tok.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $tok');
      }
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) {
        log?.call('AGNSS HTTP ${res.statusCode} from $url');
        return null;
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in res.timeout(timeout)) {
        builder.add(chunk);
      }
      final bytes = builder.toBytes();
      if (bytes.isEmpty) {
        log?.call('AGNSS HTTP 200 but empty body from $url');
        return null;
      }
      // A 200 carrying an HTML error page parses into a "valid looking" file and
      // the band then rejects the transfer. RTCM 3.3 always starts 0xD3.
      if (bytes.first != 0xD3 || bytes.length < 60) {
        log?.call('AGNSS payload is not RTCM 3.3 '
            '(${bytes.length} B, first=0x${bytes.first.toRadixString(16)}) from $url');
        return null;
      }
      return (fileName: fileName, bytes: bytes);
    } catch (e) {
      log?.call('AGNSS HTTP error from $url: $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

class NullAgnssSource implements AgnssSource {
  @override
  Future<({String fileName, Uint8List bytes})?> fetch() async => null;
}

/// Supplies the 6 predicted PGNSS files (`HW_PGNSS_*`) for Pass 2 of `1F/*`+`1C/*`.
abstract class PgnssSource {
  Future<Map<String, Uint8List>?> fetchAll();

  /// Why the last [fetchAll] returned null, for the on-screen receipt.
  String? get lastSkipReason => null;
}

class HttpPgnssSource implements PgnssSource {
  final String baseUrl; // e.g. https://your-huanode-host.example/api/pgnss
  final String? bearerToken;
  final Duration timeout;
  final void Function(String message)? log;

  @override
  String? lastSkipReason;

  HttpPgnssSource({
    required this.baseUrl,
    this.bearerToken,
    this.timeout = const Duration(seconds: 30),
    this.log,
  });

  @override
  Future<Map<String, Uint8List>?> fetchAll() async {
    lastSkipReason = null;
    final clean =
        baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      Future<Uint8List?> getBytes(String url) async {
        final req = await client.getUrl(Uri.parse(url)).timeout(timeout);
        final tok = bearerToken?.trim() ?? '';
        if (tok.isNotEmpty) {
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $tok');
        }
        final res = await req.close().timeout(timeout);
        if (res.statusCode != 200) {
          log?.call('PGNSS HTTP ${res.statusCode} from $url');
          return null;
        }
        final b = BytesBuilder(copy: false);
        await for (final chunk in res.timeout(timeout)) {
          b.add(chunk);
        }
        return b.toBytes();
      }

      final listRaw = await getBytes('$clean/list');
      if (listRaw == null) {
        lastSkipReason = 'server unreachable';
        return null;
      }
      final decoded = jsonDecode(utf8.decode(listRaw));
      final names = ((decoded is Map ? decoded['files'] : null) as List?)
              ?.map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList() ??
          const <String>[];
      if (names.isEmpty) {
        // The server refuses an expired 7-day predicted-ephemeris capture. That
        // is the correct answer: dead predicted data leaves the band thinking it
        // is warm-started, so we must fall back to live RTCM 3.3 instead.
        if (decoded is Map && decoded['expired'] == true) {
          final win = decoded['window'];
          final to = win is Map ? win['to'] : null;
          lastSkipReason =
              'PGNSS expired${to != null ? ' (window ended $to)' : ''}';
        } else {
          lastSkipReason = decoded is Map && decoded['reason'] != null
              ? 'PGNSS unavailable (${decoded['reason']})'
              : 'PGNSS list empty';
        }
        return null;
      }

      final out = <String, Uint8List>{};
      for (final name in names) {
        final data = await getBytes('$clean/${Uri.encodeComponent(name)}');
        if (data != null && data.isNotEmpty) {
          out[name] = data;
        }
      }
      if (out.isEmpty) {
        lastSkipReason = 'PGNSS files empty';
        return null;
      }
      return out;
    } catch (e) {
      lastSkipReason = 'PGNSS error: $e';
      log?.call('PGNSS HTTP error: $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

/// What the band actually did with the last ephemeris offer.
///
/// Persisted by the caller so "did the band take the file?" survives a restart
/// instead of living only in memory and reading as "updated 7.2 KB" forever.
class AgnssReceipt {
  final DateTime at;
  final String kind; // 'agnss' | 'pgnss'
  final int bytes;
  final String? file;
  final bool acked;
  final int? status;
  final double? lat;
  final double? lon;
  final bool coarseSent;
  final String? error;
  final String? note;

  const AgnssReceipt({
    required this.at,
    required this.kind,
    required this.bytes,
    this.file,
    this.acked = false,
    this.status,
    this.lat,
    this.lon,
    this.coarseSent = false,
    this.error,
    this.note,
  });

  Map<String, Object?> toJson() => {
        'at': at.toIso8601String(),
        'kind': kind,
        'bytes': bytes,
        'file': file,
        'acked': acked,
        'status': status,
        'lat': lat,
        'lon': lon,
        'coarse': coarseSent,
        'error': error,
        'note': note,
      };

  static AgnssReceipt? fromJson(Map<String, Object?> m) {
    final at = DateTime.tryParse(m['at']?.toString() ?? '');
    if (at == null) return null;
    return AgnssReceipt(
      at: at,
      kind: m['kind']?.toString() ?? 'agnss',
      bytes: (m['bytes'] as num?)?.toInt() ?? 0,
      file: m['file']?.toString(),
      acked: m['acked'] == true,
      status: (m['status'] as num?)?.toInt(),
      lat: (m['lat'] as num?)?.toDouble(),
      lon: (m['lon'] as num?)?.toDouble(),
      coarseSent: m['coarse'] == true,
      error: m['error']?.toString(),
      note: m['note']?.toString(),
    );
  }

  /// `AGNSS synced · 7.2 KB · ACK ✓ · Coords 3.14°N, 101.76°E · 2m ago`
  String describe([DateTime? now]) {
    if (error != null) return '${kind.toUpperCase()} failed: $error';
    final kb = (bytes / 1024).toStringAsFixed(1);
    final ack = acked ? 'ACK ✓' : 'no ACK';
    final coords = lat != null && lon != null
        ? 'Coords ${lat!.abs().toStringAsFixed(2)}°${lat! >= 0 ? 'N' : 'S'}, '
            '${lon!.abs().toStringAsFixed(2)}°${lon! >= 0 ? 'E' : 'W'}'
        : (coarseSent ? 'Coords sent' : 'no phone fix');
    final age = _ago(now ?? DateTime.now());
    return '${kind.toUpperCase()} synced · $kb KB · $ack · $coords · $age';
  }

  String _ago(DateTime now) {
    final d = now.difference(at);
    if (d.isNegative || d.inSeconds < 60) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    if (d.inHours < 24) return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }
}

/// Drives the band-initiated AGNSS handshake (`1F/*` + `1C/*`).
///
/// Verified order (official capture):
/// ```
/// RX 1F/01 {02=01,03=epoch} -> TX 1F/01 ack -> TX 1F/02 81=
/// RX 1F/02 {04,05,06=url}
/// TX 1F/03 01=03
/// RX 1C/01 02=01            -> TX 1C/01 01=<fileName>
/// RX 1C/02 {03=transferSize,04=maxDataSize,05=timeout} -> TX ack
/// RX 1C/03 01=<fileName>    -> TX 1C/03 02=len 03=crc16
/// RX 1C/04 02=offset 03=len -> TX 1C/05 chunks..., TX 1C/04 ack{02=sha256,03=offset}
/// RX 1C/06 01=01            -> TX ack
/// ```
class AgnssManager {
  final PacketDispatcher dispatcher;
  final AgnssSource source;
  final PgnssSource? pgnssSource;
  final void Function(String message)? log;

  /// Reads a fresh coarse phone fix. `error` says exactly why there is none
  /// (permission denied, no provider, timeout) so the receipt is actionable.
  final Future<({CoarseFix? fix, String? error})> Function()? coarseFix;

  /// How long to wait for the band to answer an offer before declaring it lost.
  final Duration offerTimeout;

  ({String fileName, Uint8List bytes})? _pending;
  Map<String, Uint8List> _pgnssFiles = const {};
  int _pgnssCompleted = 0;
  int _transferSize = GpsFileService.defaultTransferSize;
  int _maxDataSize = GpsFileService.defaultMaxDataSize;
  Timer? _watchdog;

  /// When true, a PGNSS request is answered with `7F=000186A4` instead of
  /// being ignored. Flip to compare the two behaviours on-device.
  bool pgnssReplyUnsupported = false;

  /// What the band asked for in the latest `1F/02`.
  /// `agnss`  -> `HW_AGNSS_RTCM_33` (standard RTCM 3.3 — we can serve this)
  /// `pgnss`  -> `HW_PGNSS_*` (proprietary predicted ephemeris — we cannot)
  String _requestedKind = 'none';

  /// When true the band has started an ephemeris session.
  bool active = false;

  /// Last completed AGNSS upload timestamp & byte size (for UI status).
  DateTime? lastUploadedAt;
  int? lastUploadedBytes;
  String? lastError;

  /// Full receipt for the last offer/transfer, including the reason it failed.
  AgnssReceipt? receipt;

  /// Last reason a PGNSS pass was refused (e.g. `PGNSS expired (…)`).
  String? lastPgnssSkip;

  /// The coarse fix that actually went out on the link, for the receipt.
  CoarseFix? _lastCoarse;

  final void Function()? onStateChanged;

  AgnssManager({
    required this.dispatcher,
    required this.source,
    required this.coarseFix,
    this.pgnssSource,
    this.log,
    this.onStateChanged,
    this.offerTimeout = const Duration(minutes: 2),
  });

  ParamsProvider get params => dispatcher.params;

  Future<void> _send(List<Uint8List> frames) =>
      dispatcher.transport.sendFrames(frames);

  void _armWatchdog(String what) {
    _watchdog?.cancel();
    // The band can drop an offer silently (reboot, link idle, rejected file).
    // Without this the status stays "Uploading…" and the manual button stays
    // disabled for the rest of the session.
    _watchdog = Timer(offerTimeout, () {
      if (!active) return;
      active = false;
      lastError = 'band never acknowledged $what';
      receipt = AgnssReceipt(
        at: DateTime.now(),
        kind: _requestedKind == 'pgnss' ? 'pgnss' : 'agnss',
        // The bytes of *this* offer, not of an earlier successful one.
        bytes: _pending?.bytes.length ?? 0,
        file: _pending?.fileName,
        error: lastError,
        note: lastPgnssSkip,
      );
      log?.call('AGNSS: $lastError — giving up');
      onStateChanged?.call();
    });
  }

  void _disarmWatchdog() {
    _watchdog?.cancel();
    _watchdog = null;
  }

  /// Proactively fetch fresh RTCM 3.3 ephemeris and nudge the band (`18/04` +
  /// `1F/03 ready`) so the user doesn't have to wait for the band to ask.
  Future<bool> triggerUpdate() async {
    lastError = null;
    log?.call('AGNSS: fetching fresh RTCM 3.3...');
    _pending = await source.fetch();
    if (_pending == null) {
      lastError = 'Ephemeris endpoint unreachable or empty';
      log?.call('AGNSS: $lastError');
      receipt = AgnssReceipt(
        at: DateTime.now(),
        kind: 'agnss',
        bytes: 0,
        error: lastError,
      );
      onStateChanged?.call();
      return false;
    }
    active = true;
    _requestedKind = 'agnss';
    log?.call('AGNSS: fetched ${_pending!.bytes.length} B — nudging band');
    onStateChanged?.call();
    // Coarse position before the offer: the band opens its GNSS task as soon as
    // it sees 1F/03, so the hint has to already be on the link.
    await _sendCoarseFix('before offer');
    _armWatchdog('the ephemeris offer');
    await _send(GpsConfigPacket.encodeRequest(params));
    await _send(EphemerisOperator.encodeReady(params));
    return true;
  }

  /// Push `18/07` (UTC time + lat/lon) then `18/03` (the fix the band logs).
  Future<void> _sendCoarseFix(String stage) async {
    final provider = coarseFix;
    if (provider == null) {
      log?.call('AGNSS: coarse position $stage skipped — no location provider');
      return;
    }
    ({CoarseFix? fix, String? error}) r;
    try {
      r = await provider();
    } catch (e) {
      r = (fix: null, error: e.toString());
    }
    final fix = r.fix;
    if (fix == null) {
      log?.call('AGNSS: coarse position $stage skipped — ${r.error ?? 'no fix'}');
      return;
    }
    try {
      await _send(CurrentGpsPacket.encodeRequest(
        params,
        timestampSec: fix.unixS,
        lat: fix.lat,
        lon: fix.lon,
      ));
      await _send(GpsDataPacket.encodeRequest(
        params,
        lat: fix.lat,
        lon: fix.lon,
        altitude: fix.altM ?? 0,
        accuracy: fix.accuracyM ?? 50,
        startTimeSec: fix.unixS,
        endTimeSec: fix.unixS,
      ));
      log?.call('AGNSS: coarse position $stage sent '
          '(${fix.lat.toStringAsFixed(4)}, ${fix.lon.toStringAsFixed(4)})');
      _lastCoarse = fix;
    } catch (e) {
      log?.call('AGNSS: coarse position $stage failed — $e');
    }
  }

  /// Entry point: call for every unsolicited packet.
  Future<void> handle(DecodedPacket pkt) async {
    if (pkt.tlv == null) return;
    final tlv = pkt.tlv!;

    if (pkt.serviceId == EphemerisService.id) {
      switch (pkt.commandId) {
        case EphemerisRequest.cmdId:
          final req = EphemerisRequest.fromTlv(tlv);
          log?.call('AGNSS: band requested (op=${req?.operation}, t=${req?.epochSec})');
          active = true;
          _armWatchdog('the file list request');
          await _send(EphemerisRequest.encodeAck(params));
          // Ask which files the band wants.
          await _send(EphemerisDataRequest.encodeRequest(params));
          return;
        case EphemerisDataRequest.cmdId:
          final info = EphemerisDataRequest.parseResponse(tlv);
          if (info == null) return;
          final url = info.url;
          // Discriminate by type= query param (WP-01 REA & Turns 1-4):
          //   type=0x0004 / HW_AGNSS -> real-time RTCM 3.3 (reproducible)
          //   anything else (HW_EEV2 / HW_PGNSS / com.huawei.h...) -> proprietary PGNSS
          final isAgnss = url.contains('HW_AGNSS') || url.contains('type=0x0004');
          if (!isAgnss) {
            _requestedKind = 'pgnss';
            if (pgnssSource != null) {
              log?.call('PGNSS: band wants $url — fetching 6 predicted files...');
              final map = await pgnssSource!.fetchAll();
              if (map != null && map.isNotEmpty) {
                _pgnssFiles = map;
                _pgnssCompleted = 0;
                lastPgnssSkip = null;
                final totalB = map.values.fold<int>(0, (s, b) => s + b.length);
                log?.call('PGNSS: offering ${map.length} files ($totalB B)');
                _armWatchdog('the PGNSS offer');
                onStateChanged?.call();
                await _send(EphemerisOperator.encodeReady(params));
                return;
              }
              lastPgnssSkip = pgnssSource!.lastSkipReason ?? 'no PGNSS files';
              log?.call('PGNSS: refusing — $lastPgnssSkip');
            } else {
              lastPgnssSkip = 'no PGNSS source configured';
            }
            log?.call('AGNSS: band asked for PGNSS ($url) — sending 1F/03 status=0x05 (unavailable)');
            await _send(EphemerisOperator.encodeUnavailable(params));
            _disarmWatchdog();
            active = false;
            onStateChanged?.call();
            return;
          }
          _requestedKind = 'agnss';
          log?.call('AGNSS: band wants $url');
          _pending ??= await source.fetch();
          if (_pending == null) {
            lastError = 'No ephemeris available from server';
            log?.call('AGNSS: no ephemeris available — sending 1F/03 status=0x05');
            receipt = AgnssReceipt(
              at: DateTime.now(),
              kind: 'agnss',
              bytes: 0,
              error: lastError,
              note: lastPgnssSkip,
            );
            await _send(EphemerisOperator.encodeUnavailable(params));
            _disarmWatchdog();
            active = false;
            onStateChanged?.call();
            return;
          }
          lastError = null;
          log?.call('AGNSS: offering ${_pending!.fileName} '
              '(${_pending!.bytes.length} B)');
          // Coarse position before the offer: the band opens its GNSS task as
          // soon as it sees 1F/03, so the hint has to already be on the link.
          // This is the band-initiated path, which is how it normally happens.
          await _sendCoarseFix('before offer');
          _armWatchdog('the ephemeris transfer');
          onStateChanged?.call();
          await _send(EphemerisOperator.encodeReady(params));
          return;
        case EphemerisOperator.cmdId:
          return;
      }
    }

    if (pkt.serviceId == GpsFileService.id) {
      Uint8List? bytesFor(String? name) {
        if (name != null && _pgnssFiles.containsKey(name)) {
          return _pgnssFiles[name];
        }
        return _pending?.bytes;
      }

      switch (pkt.commandId) {
        case GpsFileListRequest.cmdId:
          if (_requestedKind == 'pgnss' && _pgnssFiles.isNotEmpty) {
            final listStr = _pgnssFiles.keys.join(';');
            log?.call('PGNSS: 1C/01 offering ${_pgnssFiles.length} files');
            await _send(GpsFileListRequest.encodeReply(params, listStr));
            return;
          }
          final p = _pending;
          if (p == null) {
            log?.call('AGNSS: 1C/01 but nothing prepared '
                '(kind=$_requestedKind) — not replying');
            return;
          }
          await _send(GpsFileListRequest.encodeReply(params, p.fileName));
          return;

        case GpsFileParamsRequest.cmdId:
          final prm = GpsFileParamsRequest.fromTlv(tlv);
          if (prm != null) {
            _transferSize = prm.transferSize;
            _maxDataSize = prm.maxDataSize;
            log?.call('AGNSS: params transferSize=$_transferSize '
                'maxDataSize=$_maxDataSize timeout=${prm.timeoutSec}s');
          }
          await _send(GpsFileParamsRequest.encodeAck(params));
          return;

        case GpsFileInfoRequest.cmdId:
          final req = GpsFileInfoRequest.fromTlv(tlv);
          final data = bytesFor(req?.fileName);
          if (data == null) return;
          log?.call('AGNSS: 1C/03 info request for ${req?.fileName} (${data.length} B)');
          await _send(GpsFileInfoRequest.encodeReply(params, data));
          return;

        case GpsFileBlockRequest.cmdId:
          final req = GpsFileBlockRequest.fromTlv(tlv);
          if (req == null) return;
          final fname = tlv.getStringOrNull(0x01);
          final data = bytesFor(fname);
          if (data == null) return;
          final len = req.length == 0 ? _maxDataSize : req.length;
          if (req.offset == 0) {
            log?.call('AGNSS: 1C/04 streaming $fname (${data.length} B)...');
            // Every block restarts the clock: a slow 800 KB PGNSS pass must not
            // look like a lost offer.
            _armWatchdog('the $fname transfer');
          }
          // Capture order is ACK **first**, then the data chunks. Sending the
          // chunks before the ACK makes the band time out and re-request offset 0.
          await _send(GpsFileBlockRequest.encodeAck(params, data, req.offset));
          await _send(GpsFileChunk.encodeChunks(
            params,
            data,
            offset: req.offset,
            length: len,
            transferSize: _transferSize,
          ));
          return;

        case GpsFileCompleteRequest.cmdId:
          final status = GpsFileCompleteRequest.parseStatus(tlv);
          await _send(GpsFileCompleteRequest.encodeAck(params));
          if (_requestedKind == 'pgnss' && _pgnssFiles.isNotEmpty) {
            _pgnssCompleted++;
            log?.call('PGNSS: 1C/06 status=$status ($_pgnssCompleted/${_pgnssFiles.length})');
            if (_pgnssCompleted >= _pgnssFiles.length) {
              final total =
                  _pgnssFiles.values.fold<int>(0, (s, b) => s + b.length);
              // Only a status=1 terminal counts as fresh: setting the stamp here
              // before checking the outcome is what made a rejected transfer
              // look like an update.
              _recordTerminal(
                kind: 'pgnss',
                bytes: total,
                status: status,
                files: '${_pgnssFiles.length} files',
              );
              log?.call('PGNSS: all ${_pgnssFiles.length} files uploaded!');
              onStateChanged?.call();
            }
            return;
          }
          final uploaded = _pending?.bytes.length;
          log?.call('AGNSS: 1C/06 status=$status — complete');
          _recordTerminal(
            kind: 'agnss',
            bytes: uploaded ?? 0,
            status: status,
            files: _pending?.fileName,
          );
          // The band now has fresh ephemeris and is about to search; hand it the
          // coarse position so the search is a warm start, not a sky sweep.
          if (status == 1) await _sendCoarseFix('after ephemeris');
          _disarmWatchdog();
          active = false;
          _pending = null;
          onStateChanged?.call();
          return;
      }
    }
  }

  /// `1C/06` is the only point where the band states an outcome. A non-1 status
  /// used to be swallowed, which left the previous "Updated X KB" on screen and
  /// made a rejected transfer look like a successful one.
  void _recordTerminal({
    required String kind,
    required int bytes,
    required int? status,
    String? files,
  }) {
    final ok = status == 1;
    if (ok) {
      lastUploadedAt = DateTime.now();
      lastUploadedBytes = bytes;
      lastError = null;
    } else {
      lastError = 'band rejected the transfer (1C/06 status=0x'
          '${(status ?? 0).toRadixString(16).padLeft(2, '0')})';
      log?.call('AGNSS: $lastError');
    }
    final fix = _lastCoarse;
    receipt = AgnssReceipt(
      at: DateTime.now(),
      kind: kind,
      bytes: bytes,
      file: files,
      acked: ok,
      status: status,
      lat: fix?.lat,
      lon: fix?.lon,
      coarseSent: fix != null,
      error: ok ? null : lastError,
      note: lastPgnssSkip,
    );
    _disarmWatchdog();
    active = false;
  }

  /// Packets whose payload is raw binary are not TLV; the frame codec already
  /// surfaces them with `tlv == null`, so nothing to do there.
  void reset() {
    _disarmWatchdog();
    active = false;
    _pending = null;
    _requestedKind = 'none';
  }
}
