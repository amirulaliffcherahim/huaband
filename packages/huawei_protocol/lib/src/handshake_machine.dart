import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'crypto.dart';
import 'frame.dart';
import 'packets/device_config_packets.dart';
import 'session_store.dart';
import 'transport.dart';

enum HandshakeStage {
  disconnected,
  connecting,
  linkParams,
  securityNegotiation,
  confirmOnBand,
  authenticating,
  initializing,
  connected,
  failed,
}

/// The band rejected a resume attempt (stale group secret).
class HiChainAuthRejected implements Exception {
  final String message;
  const HiChainAuthRejected(this.message);

  @override
  String toString() => message;
}

/// Raised after the rejected key has been dropped; the caller should reconnect
/// once so the handshake starts with a fresh PIN bind.
class StaleAuthKeyException implements Exception {
  final String message;
  const StaleAuthKeyException(this.message);

  @override
  String toString() => message;
}

class HandshakeResult {
  final ProductInfoResponse? productInfo;
  final int? batteryLevel;
  final Uint8List? supportedServices;

  HandshakeResult({
    this.productInfo,
    this.batteryLevel,
    this.supportedServices,
  });
}

class PacketDispatcher {
  final HuaweiTransport transport;
  final ParamsProvider params;
  final HuaweiFrameCodec _codec = HuaweiFrameCodec();
  final Map<int, Completer<DecodedPacket>> _pending = {};
  final StreamController<DecodedPacket> _unsolicitedController =
      StreamController<DecodedPacket>.broadcast();
  StreamSubscription<Uint8List>? _sub;

  PacketDispatcher({
    required this.transport,
    required this.params,
  }) {
    _sub = transport.incomingChunks.listen(_onChunk);
  }

  Stream<DecodedPacket> get unsolicitedPackets => _unsolicitedController.stream;

  int _key(int serviceId, int commandId) =>
      ((serviceId & 0xFF) << 8) | (commandId & 0xFF);

  void _onChunk(Uint8List chunk) {
    try {
      final packets = _codec.feedChunk(chunk, params);
      for (final p in packets) {
        final k = _key(p.serviceId, p.commandId);
        final completer = _pending.remove(k);
        if (completer != null && !completer.isCompleted) {
          completer.complete(p);
        } else {
          _unsolicitedController.add(p);
        }
      }
    } catch (e, st) {
      for (final c in _pending.values) {
        if (!c.isCompleted) c.completeError(e, st);
      }
      _pending.clear();
    }
  }

  Future<DecodedPacket> sendAndWait(
    int serviceId,
    int commandId,
    List<Uint8List> frames, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final k = _key(serviceId, commandId);
    final prev = _pending.remove(k);
    if (prev != null && !prev.isCompleted) {
      prev.completeError(StateError('Superseded request ($serviceId, $commandId)'));
    }
    final completer = Completer<DecodedPacket>();
    _pending[k] = completer;
    await transport.sendFrames(frames);
    return completer.future.timeout(timeout, onTimeout: () {
      _pending.remove(k);
      throw TimeoutException('Timeout waiting for ($serviceId, $commandId)');
    });
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    await _unsolicitedController.close();
  }
}

class HandshakeMachine {
  final PacketDispatcher dispatcher;
  final SessionStore sessionStore;
  final String deviceId;
  final String phoneModel;
  final String? deviceBtName;
  final void Function(HandshakeStage stage)? onStageChanged;

  /// Bind material collected during op=1, persisted only after op=2 succeeds.
  Uint8List? _boundAuthToken;
  String _boundPeerAuthId = '';

  HandshakeMachine({
    required this.dispatcher,
    required this.sessionStore,
    required this.deviceId,
    this.phoneModel = 'Android',
    this.deviceBtName,
    this.onStageChanged,
  });

  ParamsProvider get params => dispatcher.params;

  Future<Uint8List> _getOrCreateAndroidId() async {
    var existing = await sessionStore.loadAndroidId(deviceId);
    if (existing == null || existing.isEmpty) {
      final bytes = HuaweiCrypto.generateNonce(16);
      existing = HuaweiCrypto.hexUpper(bytes).substring(0, 16);
      await sessionStore.saveAndroidId(deviceId, existing);
    }
    return Uint8List.fromList(utf8.encode(existing));
  }

  Future<HandshakeResult> run() async {
    try {
      onStageChanged?.call(HandshakeStage.linkParams);
      final linkPacket = await dispatcher.sendAndWait(
        DeviceConfigService.id,
        LinkParamsPacket.cmdId,
        LinkParamsPacket.encodeRequest(params),
      );
      final link = LinkParamsResponse.fromTlv(linkPacket.tlv!);
      params.deviceSupportType = link.deviceSupportType;
      // Honour the transport's write ceiling: BLE GATT needs <=480 on Android 16
      // (forced 517 MTU drops larger writes), RFCOMM can use the advertised 1022.
      params.sliceSize =
          link.sliceSize > params.sliceCap ? params.sliceCap : link.sliceSize;
      params.mtu = link.mtu;
      params.authVersion = link.authVersion;
      params.authAlgo = link.authAlgo;
      params.encryptMethod = link.encryptMethod;

      // DeviceStatus (01/16) matching reference rfcomm_5a.json
      await dispatcher.sendAndWait(
        DeviceConfigService.id,
        DeviceStatusPacket.cmdId,
        DeviceStatusPacket.encodeRequest(params),
      );

      final storedAuth = await sessionStore.loadAuthRecord(deviceId);
      final isFirstConnection = storedAuth == null;
      if (storedAuth != null) {
        params.secretKey = storedAuth.key;
      }

      final androidId = await _getOrCreateAndroidId();

      final isHiChain = link.deviceSupportType == 0x01 ||
          link.deviceSupportType == 0x02 ||
          link.deviceSupportType == 0x03 ||
          link.deviceSupportType == 0x04;

      if (isHiChain) {
        onStageChanged?.call(HandshakeStage.securityNegotiation);
        params.authMode = link.deviceSupportType == 0x04 ? 4 : 2;
        final secPkt = await dispatcher.sendAndWait(
          DeviceConfigService.id,
          SecurityNegotiationPacket.cmdId,
          SecurityNegotiationPacket.encodeRequest(
            params,
            authMode: params.authMode,
            androidId: androidId,
            phoneModel: phoneModel,
          ),
        );
        final sec = SecurityNegotiationResponse.fromTlv(secPkt.tlv!);
        if (sec.isHiChainOrHiChain3) {
          await _runHiChainAuth(androidId, isFirstConnection);
        } else {
          await _runLegacyAuth(link.serverNonce, isHiChainLite: true);
        }
      } else {
        await _runLegacyAuth(link.serverNonce, isHiChainLite: false);
      }

      onStageChanged?.call(HandshakeStage.initializing);
      final prodPkt = await dispatcher.sendAndWait(
        DeviceConfigService.id,
        ProductInfoPacket.cmdId,
        ProductInfoPacket.encodeRequest(params),
      );
      final productInfo = ProductInfoResponse.fromTlv(prodPkt.tlv!);

      await dispatcher.sendAndWait(
        DeviceConfigService.id,
        SetTimePacket.cmdId,
        SetTimePacket.encodeRequest(params),
      );

      final batPkt = await dispatcher.sendAndWait(
        DeviceConfigService.id,
        BatteryLevelPacket.cmdId,
        BatteryLevelPacket.encodeRequest(params),
      );
      final batteryLevel = BatteryLevelPacket.parseLevel(batPkt.tlv!);

      final svcPkt = await dispatcher.sendAndWait(
        DeviceConfigService.id,
        SupportedServicesPacket.cmdId,
        SupportedServicesPacket.encodeRequest(params),
      );
      final supportedServices = svcPkt.tlv?.getBytesOrNull(0x02);

      await dispatcher.sendAndWait(
        DeviceConfigService.id,
        SupportedCommandsPacket.cmdId,
        SupportedCommandsPacket.encodeRequest(params),
      );

      // Post-auth setup — exact official order (see docs/LIVE-TRIALS.md):
      // 01/37 -> 1A/05 -> 01/31 -> 01/30 -> 01/3E -> 01/3F -> 01/35
      final setupSteps = <Future<void> Function()>[
        () async => dispatcher.sendAndWait(
              DeviceConfigService.id,
              ExpandCapabilityPacket.cmdId,
              ExpandCapabilityPacket.encodeRequest(params),
              timeout: const Duration(seconds: 3),
            ),
        () async => dispatcher.sendAndWait(
              ExtendedAccountPacket.serviceId,
              ExtendedAccountPacket.cmdId,
              ExtendedAccountPacket.encodeRequest(params),
              timeout: const Duration(seconds: 3),
            ),
        () async => dispatcher.sendAndWait(
              DeviceConfigService.id,
              SettingRelatedPacket.cmdId,
              SettingRelatedPacket.encodeRequest(params),
              timeout: const Duration(seconds: 3),
            ),
        () async => dispatcher.sendAndWait(
              DeviceConfigService.id,
              AcceptAgreementsPacket.cmdId,
              AcceptAgreementsPacket.encodeRequest(params),
              timeout: const Duration(seconds: 5),
            ),
        // 01/3E tag 02 must be the band's BT name, NOT the product model.
        () async => dispatcher.sendAndWait(
              DeviceConfigService.id,
              SetUpDeviceStatusPacket.cmdId,
              SetUpDeviceStatusPacket.encodeRequest(
                params,
                deviceName: deviceBtName ??
                    productInfo.deviceName ??
                    'HUAWEI Band 11 Pro',
              ),
              timeout: const Duration(seconds: 3),
            ),
        () async => dispatcher.sendAndWait(
              DeviceConfigService.id,
              ReverseCapabilitiesPacket.cmdId,
              ReverseCapabilitiesPacket.encodeRequest(params),
              timeout: const Duration(seconds: 3),
            ),
        () async => dispatcher.sendAndWait(
              DeviceConfigService.id,
              ConnectStatusPacket.cmdId,
              ConnectStatusPacket.encodeRequest(params),
              timeout: const Duration(seconds: 3),
            ),
      ];
      for (final step in setupSteps) {
        try {
          await step();
        } catch (_) {
          // Non-fatal: band may already consider that step done.
        }
      }

      onStageChanged?.call(HandshakeStage.connected);
      return HandshakeResult(
        productInfo: productInfo,
        batteryLevel: batteryLevel,
        supportedServices: supportedServices,
      );
    } catch (e) {
      onStageChanged?.call(HandshakeStage.failed);
      rethrow;
    }
  }

  Future<void> _runHiChainAuth(
    Uint8List androidId,
    bool isFirstConnection,
  ) async {
    _boundAuthToken = null;
    _boundPeerAuthId = '';
    if (!isFirstConnection) {
      onStageChanged?.call(HandshakeStage.authenticating);
      try {
        await _executeHiChainExchange(androidId, operationCode: 0x02);
        return;
      } on HiChainAuthRejected catch (e) {
        // Drop the rejected record and let the caller reconnect once. Asking
        // for a PIN in this same session is silent once the band has refused
        // resume auth (verified on hardware).
        await sessionStore.deleteAuthRecord(deviceId);
        throw StaleAuthKeyException(
          'Saved band key rejected (${e.message}). Re-pairing automatically.',
        );
      }
    }
    await _pairHiChain(androidId);
    onStageChanged?.call(HandshakeStage.authenticating);
    await _executeHiChainExchange(androidId, operationCode: 0x02);
    await _persistBoundRecord();
  }

  /// Persist the bind's resume material only once both op=1 and op=2 finished,
  /// so a half-open bind can never overwrite a working record.
  Future<void> _persistBoundRecord() async {
    final token = _boundAuthToken;
    if (token == null) return;
    await sessionStore.saveAuthRecord(
      deviceId,
      BandAuthRecord(
        key: token,
        peerAuthId: _boundPeerAuthId,
        boundAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  /// Fresh HiChain bind: ask for the encrypted PIN token, then run the
  /// four-step exchange with operationCode 1.
  Future<void> _pairHiChain(Uint8List androidId) async {
    onStageChanged?.call(HandshakeStage.confirmOnBand);
    final pinPkt = await _requestPinToken();
    params.pinCode = PinCodePacket.decodePinCode(params, pinPkt.tlv!);
    await _executeHiChainExchange(androidId, operationCode: 0x01);
  }

  Future<DecodedPacket> _requestPinToken() async {
    try {
      return await dispatcher.sendAndWait(
        DeviceConfigService.id,
        PinCodePacket.cmdId,
        PinCodePacket.encodeRequest(params),
        timeout: const Duration(seconds: 30),
      );
    } on TimeoutException {
      throw StateError(
        'The band never sent its pairing token. Put the band into pairing '
        'mode (Settings > System > Reset / Pair) and try again.',
      );
    }
  }

  Future<void> _executeHiChainExchange(
    Uint8List authIdSelf, {
    required int operationCode,
  }) async {
    final requestId = DateTime.now().millisecondsSinceEpoch;
    final seed = HuaweiCrypto.generateNonce(32);
    final randSelf = HuaweiCrypto.generateNonce(16);

    final timeout = operationCode == 0x01
        ? const Duration(seconds: 45)
        : const Duration(seconds: 15);

    // Step 1
    final r1Pkt = await dispatcher.sendAndWait(
      DeviceConfigService.id,
      HiChainPacket.cmdId,
      HiChainPacket.encodeStepOne(
        params,
        operationCode: operationCode,
        requestId: requestId,
        selfAuthId: authIdSelf,
        isoSalt: randSelf,
        seed: seed,
      ),
      timeout: timeout,
    );
    final r1 = HiChainResponse.fromTlv(r1Pkt.tlv!);
      if (r1.errorCode != 0 || r1.step != 1 || r1.isoSalt == null) {
        final detail = 'step=${r1.step}, errorCode=${r1.errorCode}'
            '${r1.groupError != null ? ', groupError=${r1.groupError}' : ''}';
        if (operationCode == 0x02) {
          throw HiChainAuthRejected('resume rejected ($detail)');
        }
        throw StateError('HiChain step 1 failed ($detail)');
      }
    final randPeer = r1.isoSalt!;
    final authIdPeer = r1.peerAuthId!;
    final peerToken = r1.token!;
    if (operationCode == 0x01) {
      _boundPeerAuthId = HuaweiCrypto.hexUpper(authIdPeer);
    }

    final Uint8List baseKey;
    if (operationCode == 0x01) {
      final pinHex = HuaweiCrypto.hexUpper(params.pinCode!);
      baseKey = HuaweiCrypto.sha256(Uint8List.fromList(utf8.encode(pinHex)));
    } else {
      baseKey = params.secretKey!;
    }
    final psk = HuaweiCrypto.hmacSha256(baseKey, seed);
    final msgCheck = Uint8List(
      randPeer.length + randSelf.length + authIdSelf.length + authIdPeer.length,
    );
    var p = 0;
    msgCheck.setRange(p, p + randPeer.length, randPeer);
    p += randPeer.length;
    msgCheck.setRange(p, p + randSelf.length, randSelf);
    p += randSelf.length;
    msgCheck.setRange(p, p + authIdSelf.length, authIdSelf);
    p += authIdSelf.length;
    msgCheck.setRange(p, p + authIdPeer.length, authIdPeer);

    final expectedPeerToken = HuaweiCrypto.hmacSha256(psk, msgCheck);
    if (!_bytesEqual(peerToken, expectedPeerToken)) {
      if (operationCode == 0x02) {
        throw const HiChainAuthRejected('saved key does not match band token');
      }
      throw StateError('HiChain peerToken mismatch');
    }

    // Step 2
    final selfMsg = Uint8List(
      randSelf.length + randPeer.length + authIdPeer.length + authIdSelf.length,
    );
    p = 0;
    selfMsg.setRange(p, p + randSelf.length, randSelf);
    p += randSelf.length;
    selfMsg.setRange(p, p + randPeer.length, randPeer);
    p += randPeer.length;
    selfMsg.setRange(p, p + authIdPeer.length, authIdPeer);
    p += authIdPeer.length;
    selfMsg.setRange(p, p + authIdSelf.length, authIdSelf);
    final selfToken = HuaweiCrypto.hmacSha256(psk, selfMsg);

    final r2Pkt = await dispatcher.sendAndWait(
      DeviceConfigService.id,
      HiChainPacket.cmdId,
      HiChainPacket.encodeStepTwo(
        params,
        operationCode: operationCode,
        requestId: requestId,
        selfAuthId: authIdSelf,
        token: selfToken,
      ),
      timeout: timeout,
    );
    final r2 = HiChainResponse.fromTlv(r2Pkt.tlv!);
    if (r2.errorCode != 0) {
      throw StateError('HiChain step 2 errorCode=${r2.errorCode}');
    }
    final expectedMac = HuaweiCrypto.hmacSha256(
      psk,
      Uint8List.fromList([0, 0, 0, 0]),
    );
    if (!_bytesEqual(r2.returnCodeMac!, expectedMac)) {
      throw StateError('HiChain returnCodeMac mismatch');
    }

    // Step 3 (and Step 4 for opCode == 2)
    final salt = Uint8List(randSelf.length + randPeer.length)
      ..setRange(0, randSelf.length, randSelf)
      ..setRange(randSelf.length, randSelf.length + randPeer.length, randPeer);
    final sessionKey = HuaweiCrypto.hkdfSha256(
      psk,
      salt,
      Uint8List.fromList(utf8.encode('hichain_iso_session_key')),
      32,
    );

    Uint8List? pendingAuthToken;
    if (operationCode == 0x01) {
      final nonce = HuaweiCrypto.generateNonce(12);
      final challenge = HuaweiCrypto.generateNonce(16);
      final aad = Uint8List.fromList(utf8.encode('hichain_iso_exchange'));
      final encData = _aesGcmWithAad(true, challenge, sessionKey, nonce, aad);

      final r3Pkt = await dispatcher.sendAndWait(
        DeviceConfigService.id,
        HiChainPacket.cmdId,
        HiChainPacket.encodeStepThree(
          params,
          operationCode: operationCode,
          requestId: requestId,
          selfAuthId: authIdSelf,
          nonce: nonce,
          encData: encData,
        ),
        timeout: timeout,
      );
      final r3 = HiChainResponse.fromTlv(r3Pkt.tlv!);
      if (r3.errorCode != 0) {
        throw StateError('HiChain step 3 errorCode=${r3.errorCode}');
      }
      pendingAuthToken = _aesGcmWithAad(
        false,
        r3.encAuthToken!,
        sessionKey,
        r3.nonce!,
        challenge,
      );
      _boundAuthToken = pendingAuthToken;
    }

    // Step 4 runs for BOTH opCode == 0x01 (after Step 3) AND opCode == 0x02 (skipping Step 3)
    final nonce4 = HuaweiCrypto.generateNonce(12);
    final aad4 = Uint8List.fromList(utf8.encode('hichain_iso_result'));
    final encResult = _aesGcmWithAad(
      true,
      Uint8List.fromList([0, 0, 0, 0]),
      sessionKey,
      nonce4,
      aad4,
    );
    final r4Pkt = await dispatcher.sendAndWait(
      DeviceConfigService.id,
      HiChainPacket.cmdId,
      HiChainPacket.encodeStepFour(
        params,
        operationCode: operationCode,
        requestId: requestId,
        selfAuthId: authIdSelf,
        nonce: nonce4,
        encResult: encResult,
      ),
      timeout: timeout,
    );
    final r4 = HiChainResponse.fromTlv(r4Pkt.tlv!);
    if (r4.errorCode != 0) {
      throw StateError('HiChain step 4 errorCode=${r4.errorCode}');
    }

    if (operationCode == 0x01) {
      params.secretKey = pendingAuthToken!;
    } else {
      final finalKey = HuaweiCrypto.hkdfSha256(
        sessionKey,
        salt,
        Uint8List.fromList(utf8.encode('hichain_return_key')),
        32,
      );
      params.secretKey = finalKey;
      // finalKey is a session artefact, not the record the band keeps for
      // resume; the auth token captured in step 3 is persisted by the caller.
    }
  }

  Future<void> _runLegacyAuth(
    Uint8List serverNonce, {
    required bool isHiChainLite,
  }) async {
    onStageChanged?.call(HandshakeStage.authenticating);
    if (params.secretKey == null) {
      final key = HuaweiCrypto.generateNonce(16);
      params.secretKey = key;
      await sessionStore.saveAuthRecord(
        deviceId,
        BandAuthRecord(
          key: key,
          boundAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
    if (isHiChainLite && params.pinCode == null && params.authVersion != 0x02) {
      onStageChanged?.call(HandshakeStage.confirmOnBand);
      final pinPkt = await dispatcher.sendAndWait(
        DeviceConfigService.id,
        PinCodePacket.cmdId,
        PinCodePacket.encodeRequest(params),
        timeout: const Duration(seconds: 30),
      );
      params.pinCode = PinCodePacket.decodePinCode(params, pinPkt.tlv!);
    }

    final clientNonce = HuaweiCrypto.generateNonce(16);
    final doubleNonce = Uint8List(32)
      ..setRange(0, 16, serverNonce)
      ..setRange(16, 32, clientNonce);
    final crypto = HuaweiCrypto(
      authVersion: params.authVersion,
      authAlgo: params.authAlgo,
      deviceSupportType: params.deviceSupportType,
      authMode: params.authMode,
    );
    final key = (params.authMode == 0x02 && params.authVersion != 0x02)
        ? params.pinCode
        : params.secretKey;
    final digested = crypto.digestChallenge(key, doubleNonce)!;
    final challenge = Uint8List.sublistView(digested, 0, 32);
    params.firstKey = Uint8List.sublistView(digested, 32, 48);

    final noncePayload = Uint8List(18);
    ByteData.sublistView(noncePayload).setInt16(0, params.authVersion, Endian.big);
    noncePayload.setRange(2, 18, clientNonce);

    await dispatcher.sendAndWait(
      DeviceConfigService.id,
      AuthPacket.cmdId,
      AuthPacket.encodeRequest(params, challenge: challenge, nonce: noncePayload),
    );
  }

  static Uint8List _aesGcmWithAad(
    bool encrypt,
    Uint8List data,
    Uint8List key,
    Uint8List iv,
    Uint8List aad,
  ) {
    return encrypt
        ? HuaweiCrypto.encrypt(true, data, key, iv, aad: aad)
        : HuaweiCrypto.decrypt(true, data, key, iv, aad: aad);
  }

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
