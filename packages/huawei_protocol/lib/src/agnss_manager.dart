import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'frame.dart';
import 'handshake_machine.dart' show PacketDispatcher;
import 'packets/ephemeris_packets.dart';
import 'packets/gps_assist_packets.dart';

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
}

class HttpPgnssSource implements PgnssSource {
  final String baseUrl; // e.g. https://your-huanode-host.example/api/pgnss
  final String? bearerToken;
  final Duration timeout;
  final void Function(String message)? log;

  HttpPgnssSource({
    required this.baseUrl,
    this.bearerToken,
    this.timeout = const Duration(seconds: 30),
    this.log,
  });

  @override
  Future<Map<String, Uint8List>?> fetchAll() async {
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
      if (listRaw == null) return null;
      final decoded = jsonDecode(utf8.decode(listRaw));
      final names = ((decoded is Map ? decoded['files'] : null) as List?)
              ?.map((e) => e.toString())
              .where((s) => s.isNotEmpty)
              .toList() ??
          const <String>[];
      if (names.isEmpty) return null;

      final out = <String, Uint8List>{};
      for (final name in names) {
        final data = await getBytes('$clean/${Uri.encodeComponent(name)}');
        if (data != null && data.isNotEmpty) {
          out[name] = data;
        }
      }
      return out.isEmpty ? null : out;
    } catch (e) {
      log?.call('PGNSS HTTP error: $e');
      return null;
    } finally {
      client.close(force: true);
    }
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

  ({String fileName, Uint8List bytes})? _pending;
  Map<String, Uint8List> _pgnssFiles = const {};
  int _pgnssCompleted = 0;
  int _transferSize = GpsFileService.defaultTransferSize;
  int _maxDataSize = GpsFileService.defaultMaxDataSize;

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

  final void Function()? onStateChanged;

  AgnssManager({
    required this.dispatcher,
    required this.source,
    this.pgnssSource,
    this.log,
    this.onStateChanged,
  });

  ParamsProvider get params => dispatcher.params;

  Future<void> _send(List<Uint8List> frames) =>
      dispatcher.transport.sendFrames(frames);

  /// Proactively fetch fresh RTCM 3.3 ephemeris and nudge the band (`18/04` +
  /// `1F/03 ready`) so the user doesn't have to wait for the band to ask.
  Future<bool> triggerUpdate() async {
    lastError = null;
    log?.call('AGNSS: fetching fresh RTCM 3.3...');
    _pending = await source.fetch();
    if (_pending == null) {
      lastError = 'Ephemeris endpoint unreachable or empty';
      log?.call('AGNSS: $lastError');
      onStateChanged?.call();
      return false;
    }
    active = true;
    _requestedKind = 'agnss';
    log?.call('AGNSS: fetched ${_pending!.bytes.length} B — nudging band');
    onStateChanged?.call();
    await _send(GpsConfigPacket.encodeRequest(params));
    await _send(EphemerisOperator.encodeReady(params));
    return true;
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
                final totalB = map.values.fold<int>(0, (s, b) => s + b.length);
                log?.call('PGNSS: offering ${map.length} files ($totalB B)');
                onStateChanged?.call();
                await _send(EphemerisOperator.encodeReady(params));
                return;
              }
            }
            log?.call('AGNSS: band asked for PGNSS ($url) — sending 1F/03 status=0x05 (unavailable)');
            await _send(EphemerisOperator.encodeUnavailable(params));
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
            await _send(EphemerisOperator.encodeUnavailable(params));
            active = false;
            onStateChanged?.call();
            return;
          }
          lastError = null;
          log?.call('AGNSS: offering ${_pending!.fileName} '
              '(${_pending!.bytes.length} B)');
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
              lastUploadedAt = DateTime.now();
              lastUploadedBytes =
                  _pgnssFiles.values.fold<int>(0, (s, b) => s + b.length);
              lastError = null;
              active = false;
              log?.call('PGNSS: all ${_pgnssFiles.length} files uploaded!');
              onStateChanged?.call();
            }
            return;
          }
          final uploaded = _pending?.bytes.length;
          log?.call('AGNSS: 1C/06 status=$status — complete');
          if (status == 1 && uploaded != null) {
            lastUploadedAt = DateTime.now();
            lastUploadedBytes = uploaded;
            lastError = null;
          }
          active = false;
          _pending = null;
          onStateChanged?.call();
          return;
      }
    }
  }

  /// Packets whose payload is raw binary are not TLV; the frame codec already
  /// surfaces them with `tlv == null`, so nothing to do there.
  void reset() {
    active = false;
    _pending = null;
    _requestedKind = 'none';
  }
}
