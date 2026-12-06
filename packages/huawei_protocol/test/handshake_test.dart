import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:test/test.dart';

/// Stands in for the band's long-lived HiChain state: it survives transport
/// reconnects, exactly like the real band's group secret.
class FakeBandMemory {
  static final Uint8List initial =
      Uint8List.fromList(List.generate(32, (i) => i + 1));
  Uint8List secret = Uint8List.fromList(initial);
}

class FakeBandTransport implements HuaweiTransport {
  FakeBandTransport([FakeBandMemory? memory])
      : memory = memory ?? FakeBandMemory();

  final FakeBandMemory memory;
  final _incoming = StreamController<Uint8List>.broadcast();
  final _conn = StreamController<bool>.broadcast();
  final ParamsProvider bandParams = ParamsProvider();
  final HuaweiFrameCodec _bandCodec = HuaweiFrameCodec();

  late final Uint8List _bandAuthId = Uint8List.fromList(utf8.encode('BAND11PRO877'));
  late final Uint8List _bandPin = Uint8List.fromList([0x12, 0x34, 0x56]);
  static final Uint8List _bandAuthToken = FakeBandMemory.initial;

  Uint8List? _randSelf;
  Uint8List? _randPeer;
  Uint8List? _seed;
  Uint8List? _psk;
  Uint8List? _sessionKey;
  Uint8List? _authIdSelf;
  Uint8List? _challenge;
  int pinRequests = 0;

  @override
  Stream<Uint8List> get incomingChunks => _incoming.stream;

  @override
  Stream<bool> get connectionState => _conn.stream;

  @override
  Future<void> sendFrames(List<Uint8List> frames) async {
    for (final f in frames) {
      final packets = _bandCodec.feedChunk(f, bandParams);
      for (final p in packets) {
        _handlePacket(p);
      }
    }
  }

  void _reply(int sId, int cId, HuaweiTlv tlv, {bool encrypted = false}) {
    final frames = HuaweiFrameCodec.encodePacket(
      params: bandParams,
      serviceId: sId,
      commandId: cId,
      tlv: tlv,
      encrypted: encrypted,
      sliced: true,
    );
    for (final f in frames) {
      _incoming.add(f);
    }
  }

  void _handlePacket(DecodedPacket p) {
    if (p.serviceId == DeviceConfigService.id && p.commandId == LinkParamsPacket.cmdId) {
      bandParams.deviceSupportType = 0x04;
      bandParams.authVersion = 0x03;
      bandParams.encryptMethod = 0x01;
      final nonce = Uint8List(16);
      final tag5 = Uint8List(18)..[0] = 0..[1] = 0x03;
      tag5.setRange(2, 18, nonce);
      _reply(
        0x01,
        0x01,
        HuaweiTlv()
          ..putByte(0x01, 0x02)
          ..putShort(0x02, 0xF4)
          ..putShort(0x03, 0x0100)
          ..putShort(0x04, 0x05)
          ..putBytes(0x05, tag5)
          ..putByte(0x07, 0x04)
          ..putByte(0x08, 0x01)
          ..putByte(0x09, 0x00)
          ..putByte(0x0C, 0x01),
      );
    } else if (p.serviceId == 0x01 && p.commandId == DeviceStatusPacket.cmdId) {
      _reply(0x01, 0x16, HuaweiTlv()..putByte(0x01, 0x01));
    } else if (p.serviceId == 0x01 && p.commandId == SecurityNegotiationPacket.cmdId) {
      _reply(
        0x01,
        0x33,
        HuaweiTlv()..putByte(0x01, 0x01), // 0x0186A0 HiChain
      );
    } else if (p.serviceId == 0x01 && p.commandId == PinCodePacket.cmdId) {
      pinRequests++;
      final iv = HuaweiCrypto.generateNonce(16);
      final encPin = HuaweiCrypto.encrypt(
        true,
        _bandPin,
        HuaweiCrypto.digestSecretV3,
        iv,
      );
      _reply(
        0x01,
        0x2C,
        HuaweiTlv()
          ..putBytes(0x01, encPin)
          ..putBytes(0x02, iv),
      );
    } else if (p.serviceId == 0x01 && p.commandId == HiChainPacket.cmdId) {
      final opCode = p.tlv!.getByte(0x02);
      final root = jsonDecode(p.tlv!.getString(0x01)) as Map<String, dynamic>;
      final msgId = (root['message'] as num).toInt();
      final payload = root['payload'] as Map<String, dynamic>;
      if (msgId == 1) {
        _randSelf = HuaweiCrypto.hexToBytes(payload['isoSalt'] as String);
        _authIdSelf = HuaweiCrypto.hexToBytes(payload['peerAuthId'] as String);
        _seed = HuaweiCrypto.hexToBytes(payload['seed'] as String);
        _randPeer = HuaweiCrypto.generateNonce(16);

        final baseKey = opCode == 0x01
            ? HuaweiCrypto.sha256(
                Uint8List.fromList(utf8.encode(HuaweiCrypto.hexUpper(_bandPin))),
              )
            : memory.secret;
        _psk = HuaweiCrypto.hmacSha256(baseKey, _seed!);

        final msg = Uint8List(
          _randPeer!.length + _randSelf!.length + _authIdSelf!.length + _bandAuthId.length,
        );
        var pos = 0;
        msg.setRange(pos, pos + _randPeer!.length, _randPeer!);
        pos += _randPeer!.length;
        msg.setRange(pos, pos + _randSelf!.length, _randSelf!);
        pos += _randSelf!.length;
        msg.setRange(pos, pos + _authIdSelf!.length, _authIdSelf!);
        pos += _authIdSelf!.length;
        msg.setRange(pos, pos + _bandAuthId.length, _bandAuthId);
        final token = HuaweiCrypto.hmacSha256(_psk!, msg);

        _reply(
          0x01,
          0x28,
          HuaweiTlv()
            ..putByte(0x04, 0x00)
            ..putString(
              0x01,
              jsonEncode({
                'errorCode': 0,
                'payload': {
                  'isoSalt': HuaweiCrypto.hexUpper(_randPeer!),
                  'peerAuthId': HuaweiCrypto.hexUpper(_bandAuthId),
                  'peerUserType': 0,
                  'token': HuaweiCrypto.hexUpper(token),
                },
              }),
            ),
        );
      } else if (msgId == 2) {
        final mac = HuaweiCrypto.hmacSha256(
          _psk!,
          Uint8List.fromList([0, 0, 0, 0]),
        );
        _reply(
          0x01,
          0x28,
          HuaweiTlv()
            ..putByte(0x04, 0x00)
            ..putString(
              0x01,
              jsonEncode({
                'errorCode': 0,
                'payload': {
                  'returnCodeMac': HuaweiCrypto.hexUpper(mac),
                },
              }),
            ),
        );
      } else if (msgId == 3) {
        final salt = Uint8List(_randSelf!.length + _randPeer!.length)
          ..setRange(0, _randSelf!.length, _randSelf!)
          ..setRange(_randSelf!.length, _randSelf!.length + _randPeer!.length, _randPeer!);
        _sessionKey = HuaweiCrypto.hkdfSha256(
          _psk!,
          salt,
          Uint8List.fromList(utf8.encode('hichain_iso_session_key')),
          32,
        );
        final encData = HuaweiCrypto.hexToBytes(payload['encData'] as String);
        final clientNonce = HuaweiCrypto.hexToBytes(payload['nonce'] as String);
        _challenge = HuaweiCrypto.decrypt(
          true,
          encData,
          _sessionKey!,
          clientNonce,
          aad: Uint8List.fromList(utf8.encode('hichain_iso_exchange')),
        );
        final nonce = HuaweiCrypto.generateNonce(12);
        final encAuthToken = HuaweiCrypto.encrypt(
          true,
          _bandAuthToken,
          _sessionKey!,
          nonce,
          aad: _challenge!,
        );
        _reply(
          0x01,
          0x28,
          HuaweiTlv()
            ..putByte(0x04, 0x00)
            ..putString(
              0x01,
              jsonEncode({
                'errorCode': 0,
                'payload': {
                  'nonce': HuaweiCrypto.hexUpper(nonce),
                  'encAuthToken': HuaweiCrypto.hexUpper(encAuthToken),
                },
              }),
            ),
        );
      } else if (msgId == 4 || msgId == 19) {
        final salt = Uint8List(_randSelf!.length + _randPeer!.length)
          ..setRange(0, _randSelf!.length, _randSelf!)
          ..setRange(_randSelf!.length, _randSelf!.length + _randPeer!.length, _randPeer!);
        _sessionKey = HuaweiCrypto.hkdfSha256(
          _psk!,
          salt,
          Uint8List.fromList(utf8.encode('hichain_iso_session_key')),
          32,
        );
        final finalKey = HuaweiCrypto.hkdfSha256(
          _sessionKey!,
          salt,
          Uint8List.fromList(utf8.encode('hichain_return_key')),
          32,
        );
        // The band keeps the step-3 auth token as its resume secret; the
        // return key is a session artefact (official HiChain resume model).
        if (opCode == 0x02) {
          bandParams.secretKey = finalKey;
        }
        _reply(
          0x01,
          0x28,
          HuaweiTlv()
            ..putByte(0x04, 0x01)
            ..putString(0x01, 'ok'),
        );
      }
    } else if (p.serviceId == 0x01 && p.commandId == ProductInfoPacket.cmdId) {
      _reply(
        0x01,
        0x07,
        HuaweiTlv()
          ..putString(0x03, 'HW1.0')
          ..putString(0x07, '6.0.0.113')
          ..putString(0x0A, 'CDY-B49')
          ..putString(0x11, 'HUAWEI Band 11 Pro-877'),
        encrypted: true,
      );
    } else if (p.serviceId == 0x01 && p.commandId == SetTimePacket.cmdId) {
      _reply(0x01, 0x05, HuaweiTlv()..putInt(0x01, 1796000000), encrypted: true);
    } else if (p.serviceId == 0x01 && p.commandId == BatteryLevelPacket.cmdId) {
      _reply(0x01, 0x08, HuaweiTlv()..putByte(0x01, 87), encrypted: true);
    } else if (p.serviceId == 0x01 && p.commandId == SupportedServicesPacket.cmdId) {
      _reply(
        0x01,
        0x02,
        HuaweiTlv()..putBytes(0x02, Uint8List.fromList([0x01, 0x07])),
        encrypted: true,
      );
    } else if (p.serviceId == 0x01 && p.commandId == SupportedCommandsPacket.cmdId) {
      _reply(
        0x01,
        0x03,
        HuaweiTlv()..putByte(0x7F, 0x00),
        encrypted: true,
      );
    } else if (p.serviceId == 0x01 &&
        p.commandId == ExpandCapabilityPacket.cmdId) {
      _reply(
        0x01,
        0x37,
        HuaweiTlv()..putBytes(0x01, Uint8List.fromList([0xFF, 0x7F, 0x01])),
        encrypted: true,
      );
    } else if (p.serviceId == 0x01 &&
        p.commandId == SettingRelatedPacket.cmdId) {
      _reply(
        0x01,
        0x31,
        HuaweiTlv()
          ..putByte(0x01, 0x0F)
          ..putByte(0x02, 0x0E)
          ..putByte(0x03, 0x03),
        encrypted: true,
      );
    } else if (p.serviceId == 0x1A &&
        p.commandId == ExtendedAccountPacket.cmdId) {
      _reply(0x1A, 0x05, HuaweiTlv()..putByte(0x02, 0x00), encrypted: true);
    } else if (p.serviceId == 0x01 &&
        p.commandId == AcceptAgreementsPacket.cmdId) {
      _reply(
        0x01,
        0x30,
        HuaweiTlv()..putBytes(0x7F, HuaweiConstants.resultSuccess),
        encrypted: true,
      );
    } else if (p.serviceId == 0x01 &&
        p.commandId == SetUpDeviceStatusPacket.cmdId) {
      _reply(
        0x01,
        0x3E,
        HuaweiTlv()..putBytes(0x7F, HuaweiConstants.resultSuccess),
        encrypted: true,
      );
    } else if (p.serviceId == 0x01 &&
        p.commandId == ReverseCapabilitiesPacket.cmdId) {
      _reply(
        0x01,
        0x3F,
        HuaweiTlv()..putBytes(0x7F, HuaweiConstants.resultSuccess),
        encrypted: true,
      );
    } else if (p.serviceId == 0x01 &&
        p.commandId == ConnectStatusPacket.cmdId) {
      _reply(
        0x01,
        0x35,
        HuaweiTlv()..putBytes(0x7F, HuaweiConstants.resultSuccess),
        encrypted: true,
      );
    }
  }
}

void main() {
  test('Full HiChain3 first-pair + reconnect handshake over FakeBandTransport', () async {
    final store = InMemorySessionStore();
    final memory = FakeBandMemory();
    final transport = FakeBandTransport(memory);
    final dispatcher = PacketDispatcher(
      transport: transport,
      params: ParamsProvider(),
    );

    final stages = <HandshakeStage>[];
    final machine = HandshakeMachine(
      dispatcher: dispatcher,
      sessionStore: store,
      deviceId: 'AA:BB:CC:DD:EE:FF',
      onStageChanged: stages.add,
    );

    final res1 = await machine.run();
    expect(res1.productInfo?.productModel, 'CDY-B49');
    expect(res1.productInfo?.softwareVersion, '6.0.0.113');
    expect(res1.batteryLevel, 87);
    expect(stages, contains(HandshakeStage.confirmOnBand));
    expect(stages.last, HandshakeStage.connected);
    expect(await store.loadAuthRecord('AA:BB:CC:DD:EE:FF'), isNotNull);

    // Reconnect using persisted authKey (no confirmOnBand)
    final dispatcher2 = PacketDispatcher(
      transport: FakeBandTransport(memory),
      params: ParamsProvider(),
    );
    final stages2 = <HandshakeStage>[];
    final machine2 = HandshakeMachine(
      dispatcher: dispatcher2,
      sessionStore: store,
      deviceId: 'AA:BB:CC:DD:EE:FF',
      onStageChanged: stages2.add,
    );
    final res2 = await machine2.run();
    expect(res2.batteryLevel, 87);
    expect(stages2, isNot(contains(HandshakeStage.confirmOnBand)));
    expect(stages2.last, HandshakeStage.connected);

    await dispatcher.dispose();
    await dispatcher2.dispose();
  });

  test('stale saved key is dropped so a fresh bind can recover', () async {
    const mac = 'AA:BB:CC:DD:EE:FF';
    final store = InMemorySessionStore();
    // A key the band no longer recognises (e.g. after an earlier bind was
    // discarded). Resume auth must fail, the key must be deleted, and the
    // caller must be told to reconnect rather than asking for a PIN in the
    // same, now-wedged, session.
    await store.saveAuthRecord(mac, BandAuthRecord(
      key: Uint8List.fromList(List.filled(32, 0xAA)),
    ));

    final staleTransport = FakeBandTransport();
    final staleMachine = HandshakeMachine(
      dispatcher: PacketDispatcher(
        transport: staleTransport,
        params: ParamsProvider(),
      ),
      sessionStore: store,
      deviceId: mac,
    );
    await expectLater(
      staleMachine.run(),
      throwsA(isA<StaleAuthKeyException>()),
    );
    expect(await store.loadAuthRecord(mac), isNull);
    expect(staleTransport.pinRequests, 0,
        reason: 'resume rejection must not ask for a PIN in the same session');

    final freshTransport = FakeBandTransport();
    final registry = PacketDispatcher(
      transport: freshTransport,
      params: ParamsProvider(),
    );
    final freshMachine = HandshakeMachine(
      dispatcher: registry,
      sessionStore: store,
      deviceId: mac,
    );
    final result = await freshMachine.run();
    expect(result.batteryLevel, 87);
    expect(freshTransport.pinRequests, 1,
        reason: 'fresh bind starts by asking the band for its PIN token');
    expect(await store.loadAuthRecord(mac), isNotNull);
  });
}
