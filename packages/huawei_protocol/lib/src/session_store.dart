import 'dart:convert';
import 'dart:typed_data';

/// The material a paired band needs for HiChain resume, stored as one record so
/// it can never be half-written (a key without its peer identity is useless).
class BandAuthRecord {
  static const currentVersion = 2;

  /// Long-lived HiChain secret (`authToken` from the bind's step 3). This is
  /// the key official HiChain resume flows use as HMAC base.
  final Uint8List key;

  /// Band-side HiChain identity seen in step 1 (`peerAuthId`).
  final String peerAuthId;

  /// Epoch millis of the bind that produced this record.
  final int boundAtMs;
  final int version;

  const BandAuthRecord({
    required this.key,
    this.peerAuthId = '',
    this.boundAtMs = 0,
    this.version = currentVersion,
  });

  String get keyHex => key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  BandAuthRecord copyWith({
    Uint8List? key,
    String? peerAuthId,
    int? boundAtMs,
  }) {
    return BandAuthRecord(
      key: key ?? this.key,
      peerAuthId: peerAuthId ?? this.peerAuthId,
      boundAtMs: boundAtMs ?? this.boundAtMs,
      version: version,
    );
  }

  Map<String, dynamic> toJson() => {
        'v': version,
        'key': keyHex,
        'peer': peerAuthId,
        'at': boundAtMs,
      };

  /// Accepts the current JSON record and the legacy raw-hex string so old
  /// installs migrate without re-pairing.
  factory BandAuthRecord.decode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('{')) {
      final map = jsonDecode(trimmed) as Map<String, dynamic>;
      return BandAuthRecord(
        key: hexToBytes(map['key'] as String? ?? ''),
        peerAuthId: map['peer'] as String? ?? '',
        boundAtMs: (map['at'] as num?)?.toInt() ?? 0,
        version: (map['v'] as num?)?.toInt() ?? currentVersion,
      );
    }
    return BandAuthRecord(key: hexToBytes(trimmed));
  }

  static Uint8List hexToBytes(String hex) {
    final clean = hex.replaceAll(RegExp(r'\s'), '');
    if (clean.isEmpty) return Uint8List(0);
    return Uint8List.fromList([
      for (var i = 0; i + 1 < clean.length; i += 2)
        int.parse(clean.substring(i, i + 2), radix: 16),
    ]);
  }
}

abstract class SessionStore {
  Future<BandAuthRecord?> loadAuthRecord(String deviceId);
  Future<void> saveAuthRecord(String deviceId, BandAuthRecord record);

  /// Drops the long-term HiChain material so the next handshake starts with a
  /// fresh bind (PIN first) instead of resume auth.
  Future<void> deleteAuthRecord(String deviceId);
  Future<String?> loadAndroidId(String deviceId);
  Future<void> saveAndroidId(String deviceId, String androidId);
}

class InMemorySessionStore implements SessionStore {
  final Map<String, BandAuthRecord> _auth = {};
  final Map<String, String> _androidIds = {};

  @override
  Future<BandAuthRecord?> loadAuthRecord(String deviceId) async => _auth[deviceId];

  @override
  Future<void> saveAuthRecord(String deviceId, BandAuthRecord record) async {
    _auth[deviceId] = BandAuthRecord(
      key: Uint8List.fromList(record.key),
      peerAuthId: record.peerAuthId,
      boundAtMs: record.boundAtMs,
    );
  }

  @override
  Future<void> deleteAuthRecord(String deviceId) async {
    _auth.remove(deviceId);
  }

  @override
  Future<String?> loadAndroidId(String deviceId) async => _androidIds[deviceId];

  @override
  Future<void> saveAndroidId(String deviceId, String androidId) async {
    _androidIds[deviceId] = androidId;
  }
}
