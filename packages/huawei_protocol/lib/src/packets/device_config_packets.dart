import 'dart:convert';
import 'dart:typed_data';

import '../constants.dart';
import '../crypto.dart';
import '../frame.dart';
import '../tlv.dart';

class DeviceConfigService {
  static const int id = 0x01;
}

class LinkParamsPacket {
  static const int cmdId = 0x01;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()
      ..putEmpty(0x01)
      ..putEmpty(0x02)
      ..putEmpty(0x03)
      ..putEmpty(0x04);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: false,
      sliced: false,
    );
  }
}

class LinkParamsResponse {
  final int protocolVersion;
  final int sliceSize;
  final int mtu;
  final int interval;
  final int authVersion;
  final Uint8List serverNonce;
  final int deviceSupportType;
  final int authAlgo;
  final int bondState;
  final int encryptMethod;

  LinkParamsResponse({
    required this.protocolVersion,
    required this.sliceSize,
    required this.mtu,
    required this.interval,
    required this.authVersion,
    required this.serverNonce,
    required this.deviceSupportType,
    required this.authAlgo,
    required this.bondState,
    required this.encryptMethod,
  });

  factory LinkParamsResponse.fromTlv(HuaweiTlv tlv) {
    final tag5 = tlv.getBytes(0x05);
    final nonce = Uint8List(16);
    nonce.setRange(0, 16, tag5, 2);
    return LinkParamsResponse(
      protocolVersion: tlv.contains(0x01) ? tlv.getByte(0x01) : 0,
      sliceSize: tlv.contains(0x02) ? tlv.getShort(0x02) : 0xF4,
      mtu: tlv.contains(0x03) ? tlv.getShort(0x03) : 0x14,
      interval: tlv.contains(0x04) ? tlv.getShort(0x04) : 0,
      authVersion: tag5[1] & 0xFF,
      serverNonce: nonce,
      deviceSupportType: tlv.contains(0x07) ? tlv.getByte(0x07) : 0,
      authAlgo: tlv.contains(0x08) ? tlv.getByte(0x08) : 0,
      bondState: tlv.contains(0x09) ? tlv.getByte(0x09) : 0,
      encryptMethod: tlv.contains(0x0C) ? tlv.getByte(0x0C) : 0,
    );
  }
}

class SecurityNegotiationPacket {
  static const int cmdId = 0x33;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int authMode,
    required Uint8List androidId,
    required String phoneModel,
  }) {
    final tlv = HuaweiTlv()..putByte(0x01, authMode);
    if (authMode == 0x02 || authMode == 0x04) {
      tlv.putByte(0x02, 0x01);
    }
    tlv
      ..putBytes(0x05, androidId)
      ..putByte(0x03, 0x01)
      ..putByte(0x04, 0x00);
    if (authMode == 0x04) {
      tlv
        ..putString(0x06, 'phoneIdentify')
        ..putString(0x07, phoneModel);
    }
    if (params.encryptMethod == 1) {
      tlv.putByte(0x0D, 0x01);
    }
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: false,
    );
  }
}

class SecurityNegotiationResponse {
  final int authType;
  final Uint8List? responseNonce;

  SecurityNegotiationResponse({
    required this.authType,
    this.responseNonce,
  });

  factory SecurityNegotiationResponse.fromTlv(HuaweiTlv tlv) {
    var authType = -1;
    var pw = -1;
    if (tlv.contains(0x01)) {
      final b1 = tlv.getByte(0x01);
      if (b1 == 0x01) authType = 0x0186A0;
      if (b1 == 0x04) pw = 4;
    }
    if (tlv.contains(0x02)) {
      authType = tlv.getByte(0x02);
      if (pw != -1) authType ^= pw;
    }
    if (tlv.contains(0x7F)) {
      authType = tlv.getByte(0x7F);
    }
    return SecurityNegotiationResponse(
      authType: authType,
      responseNonce: tlv.getBytesOrNull(0x03),
    );
  }

  bool get isHiChainOrHiChain3 =>
      authType == 0x0186A0 ||
      (authType ^ 0x01) == 0x04 ||
      (authType ^ 0x02) == 0x04;
}

class PinCodePacket {
  static const int cmdId = 0x2C;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: false,
    );
  }

  static Uint8List decodePinCode(ParamsProvider params, HuaweiTlv tlv) {
    final message = tlv.getBytes(0x01);
    final iv = tlv.getBytes(0x02);
    final crypto = HuaweiCrypto(
      authVersion: params.authVersion,
      authAlgo: params.authAlgo,
      deviceSupportType: params.deviceSupportType,
      authMode: params.authMode,
    );
    return crypto.decryptPinCode(params.encryptMethod, message, iv);
  }
}

class HiChainPacket {
  static const int cmdId = 0x28;

  static Map<String, dynamic> _baseEnvelope({
    required int operationCode,
    required int requestId,
    required Uint8List selfAuthId,
    required int messageId,
    required Map<String, dynamic> jsonPayload,
    bool isDeviceLevelFalse = false,
  }) {
    jsonPayload['version'] = {
      'minVersion': '1.0.0',
      'currentVersion': '2.0.16',
    };
    final value = <String, dynamic>{
      'authForm': 0x00,
      'payload': jsonPayload,
      'groupAndModuleVersion': '2.0.1',
      'message': messageId,
    };
    if (isDeviceLevelFalse) {
      value['isDeviceLevel'] = false;
    }
    if (operationCode == 0x01) {
      final selfIdStr = utf8.decode(selfAuthId);
      value.addAll({
        'requestId': requestId.toString(),
        'groupId': HuaweiConstants.groupId,
        'groupName': 'health_group_name',
        'groupOp': 2,
        'groupType': 256,
        'peerDeviceId': selfIdStr,
        'connDeviceId': selfIdStr,
        'appId': 'com.huawei.health',
        'ownerName': '',
      });
    }
    return value;
  }

  static List<Uint8List> _wrapTlv(
    ParamsProvider params,
    Map<String, dynamic> value,
    int operationCode,
    int requestId,
  ) {
    final reqBd = ByteData(8)..setInt64(0, requestId, Endian.big);
    final tlv = HuaweiTlv()
      ..putString(0x01, jsonEncode(value))
      ..putByte(0x02, operationCode)
      ..putBytes(0x03, reqBd.buffer.asUint8List());
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: false,
      sliced: true,
    );
  }

  static List<Uint8List> encodeStepOne(
    ParamsProvider params, {
    required int operationCode,
    required int requestId,
    required Uint8List selfAuthId,
    required Uint8List isoSalt,
    required Uint8List seed,
  }) {
    final payload = <String, dynamic>{
      'isoSalt': HuaweiCrypto.hexUpper(isoSalt),
      'peerAuthId': HuaweiCrypto.hexUpper(selfAuthId),
      'operationCode': operationCode,
      'seed': HuaweiCrypto.hexUpper(seed),
      'peerUserType': 0x00,
    };
    if (operationCode == 0x02) {
      payload['pkgName'] = 'com.huawei.devicegroupmanage';
      payload['serviceType'] = HuaweiConstants.groupId;
      payload['keyLength'] = 0x20;
    }
    final env = _baseEnvelope(
      operationCode: operationCode,
      requestId: requestId,
      selfAuthId: selfAuthId,
      messageId: 1,
      jsonPayload: payload,
      isDeviceLevelFalse: operationCode == 0x02,
    );
    return _wrapTlv(params, env, operationCode, requestId);
  }

  static List<Uint8List> encodeStepTwo(
    ParamsProvider params, {
    required int operationCode,
    required int requestId,
    required Uint8List selfAuthId,
    required Uint8List token,
  }) {
    final payload = <String, dynamic>{
      'peerAuthId': HuaweiCrypto.hexUpper(selfAuthId),
      'token': HuaweiCrypto.hexUpper(token),
    };
    final env = _baseEnvelope(
      operationCode: operationCode,
      requestId: requestId,
      selfAuthId: selfAuthId,
      messageId: 2,
      jsonPayload: payload,
      isDeviceLevelFalse: operationCode == 0x02,
    );
    return _wrapTlv(params, env, operationCode, requestId);
  }

  static List<Uint8List> encodeStepThree(
    ParamsProvider params, {
    required int operationCode,
    required int requestId,
    required Uint8List selfAuthId,
    required Uint8List nonce,
    required Uint8List encData,
  }) {
    final payload = <String, dynamic>{
      'nonce': HuaweiCrypto.hexUpper(nonce),
      'encData': HuaweiCrypto.hexUpper(encData),
    };
    final env = _baseEnvelope(
      operationCode: operationCode,
      requestId: requestId,
      selfAuthId: selfAuthId,
      messageId: 3,
      jsonPayload: payload,
    );
    return _wrapTlv(params, env, operationCode, requestId);
  }

  static List<Uint8List> encodeStepFour(
    ParamsProvider params, {
    required int operationCode,
    required int requestId,
    required Uint8List selfAuthId,
    required Uint8List nonce,
    required Uint8List encResult,
  }) {
    final payload = <String, dynamic>{
      'nonce': HuaweiCrypto.hexUpper(nonce),
      'encResult': HuaweiCrypto.hexUpper(encResult),
    };
    if (operationCode == 0x02) {
      payload['operationCode'] = operationCode;
    }
    final env = _baseEnvelope(
      operationCode: operationCode,
      requestId: requestId,
      selfAuthId: selfAuthId,
      messageId: operationCode == 0x02 ? 19 : 4,
      jsonPayload: payload,
    );
    return _wrapTlv(params, env, operationCode, requestId);
  }
}

class HiChainResponse {
  final int step;
  final int errorCode;
  final int? groupError;
  final Uint8List? isoSalt;
  final Uint8List? peerAuthId;
  final Uint8List? token;
  final Uint8List? returnCodeMac;
  final Uint8List? nonce;
  final Uint8List? encAuthToken;

  HiChainResponse({
    required this.step,
    this.errorCode = 0,
    this.groupError,
    this.isoSalt,
    this.peerAuthId,
    this.token,
    this.returnCodeMac,
    this.nonce,
    this.encAuthToken,
  });

  factory HiChainResponse.fromTlv(HuaweiTlv tlv) {
    if (tlv.contains(0x04)) {
      final type = tlv.getByte(0x04);
      if (type != 0x00) {
        return HiChainResponse(step: 4);
      }
      final rawJson = tlv.getString(0x01).replaceAll('\x00', '').trim();
      final root = jsonDecode(rawJson) as Map<String, dynamic>;
      final payload =
          (root['payload'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      // The band reports failures inside payload.errorCode; the group error
      // rides at the root. Reading only the root hid the real -1 as "step 4".
      final err = (root['errorCode'] as num?)?.toInt() ??
          (payload['errorCode'] as num?)?.toInt() ??
          0;
      if (err != 0) {
        return HiChainResponse(
          step: 0,
          errorCode: err,
          groupError: (root['groupErrorMsg'] as num?)?.toInt(),
        );
      }
      if (payload.containsKey('isoSalt')) {
        return HiChainResponse(
          step: 1,
          isoSalt: HuaweiCrypto.hexToBytes(payload['isoSalt'] as String),
          peerAuthId: HuaweiCrypto.hexToBytes(payload['peerAuthId'] as String),
          token: HuaweiCrypto.hexToBytes(payload['token'] as String),
        );
      }
      if (payload.containsKey('returnCodeMac')) {
        return HiChainResponse(
          step: 2,
          returnCodeMac:
              HuaweiCrypto.hexToBytes(payload['returnCodeMac'] as String),
        );
      }
      if (payload.containsKey('encAuthToken')) {
        return HiChainResponse(
          step: 3,
          nonce: HuaweiCrypto.hexToBytes(payload['nonce'] as String),
          encAuthToken:
              HuaweiCrypto.hexToBytes(payload['encAuthToken'] as String),
        );
      }
    }
    return HiChainResponse(step: 4);
  }
}

class AuthPacket {
  static const int cmdId = 0x13;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required Uint8List challenge,
    required Uint8List nonce,
  }) {
    final tlv = HuaweiTlv()
      ..putBytes(0x01, challenge)
      ..putBytes(0x02, nonce);
    if (params.authMode == 0x02) {
      tlv.putByte(0x03, params.authAlgo);
    }
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: false,
    );
  }

  static Uint8List parseResponse(HuaweiTlv tlv) => tlv.getBytes(0x01);
}

class BondParamsPacket {
  static const int cmdId = 0x0F;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required Uint8List clientSerial,
    required Uint8List macBytes,
  }) {
    final tlv = HuaweiTlv()
      ..putEmpty(0x01)
      ..putBytes(0x03, clientSerial)
      ..putByte(0x04, 0x02)
      ..putEmpty(0x05)
      ..putBytes(0x07, macBytes)
      ..putEmpty(0x09);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: false,
    );
  }
}

class BondPacket {
  static const int cmdId = 0x0E;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required Uint8List clientSerial,
    required Uint8List key,
    required Uint8List iv,
  }) {
    final tlv = HuaweiTlv()
      ..putEmpty(0x01)
      ..putByte(0x03, 0x00)
      ..putBytes(0x05, clientSerial)
      ..putBytes(0x06, key)
      ..putBytes(0x07, iv);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: false,
    );
  }
}

class ProductInfoPacket {
  static const int cmdId = 0x07;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    const tags = [
      0x01, 0x02, 0x07, 0x09, 0x0A, 0x11, 0x12, 0x16,
      0x1A, 0x1D, 0x1E, 0x1F, 0x20, 0x21, 0x22, 0x23,
    ];
    final tlv = HuaweiTlv();
    for (final t in tags) {
      tlv.putEmpty(t);
    }
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class ProductInfoResponse {
  final String? hardwareVersion;
  final String? softwareVersion;
  final String? serialNumber;
  final String? productModel;
  final String? deviceName;

  ProductInfoResponse({
    this.hardwareVersion,
    this.softwareVersion,
    this.serialNumber,
    this.productModel,
    this.deviceName,
  });

  factory ProductInfoResponse.fromTlv(HuaweiTlv tlv) {
    return ProductInfoResponse(
      hardwareVersion: tlv.getStringOrNull(0x03),
      softwareVersion: tlv.getStringOrNull(0x07),
      serialNumber: tlv.getStringOrNull(0x09),
      productModel: tlv.getStringOrNull(0x0A)?.trim(),
      deviceName: tlv.getStringOrNull(0x11),
    );
  }
}

class SetTimePacket {
  static const int cmdId = 0x05;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    DateTime? now,
  }) {
    final dt = now ?? DateTime.now();
    final epochSec = dt.millisecondsSinceEpoch ~/ 1000;
    final offsetSec = dt.timeZoneOffset.inSeconds;
    final hourByte =
        offsetSec < 0 ? ((-offsetSec ~/ 3600) + 128) : (offsetSec ~/ 3600);
    final minByte = (offsetSec ~/ 60) % 60;
    final zoneShort = ((hourByte & 0xFF) << 8) | (minByte & 0xFF);
    final tlv = HuaweiTlv()
      ..putInt(0x01, epochSec)
      ..putShort(0x02, zoneShort);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class BatteryLevelPacket {
  static const int cmdId = 0x08;
  static const int cmdIdChange = 0x27;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static int parseLevel(HuaweiTlv tlv) => tlv.getByte(0x01);
}

class DeviceStatusPacket {
  static const int cmdId = 0x16;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putByte(0x01, 0x00);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: false,
      sliced: false,
    );
  }

  static int parseStatus(HuaweiTlv tlv) => tlv.getByteOrNull(0x01) ?? -1;
}

class PhoneInfoPacket {
  static const int cmdId = 0x10;

  /// Mirrors the official app's reply (decrypted, see docs/LIVE-TRIALS.md):
  /// `02=Xiaomi 04=25079RPDCG 08=16 10=00 11=6554193c 13=00 14=00 15= 16=00`
  static List<Uint8List> encodeReply(
    ParamsProvider params,
    HuaweiTlv requestTlv, {
    String manufacturer = 'Xiaomi',
    String model = 'Android',
    int androidSdk = 34,
    int appVersion = 1700010300,
  }) {
    final tlv = HuaweiTlv();
    for (final entry in requestTlv.entries) {
      switch (entry.tag) {
        case 0x02:
          tlv.putString(0x02, manufacturer);
          break;
        case 0x04:
          tlv.putString(0x04, model);
          break;
        case 0x08:
          tlv.putString(0x08, androidSdk.toString());
          break;
        case 0x11:
          tlv.putInt(0x11, appVersion);
          break;
        case 0x0F:
        case 0x15:
          tlv.putEmpty(entry.tag);
          break;
        default:
          tlv.putByte(entry.tag, 0x00);
          break;
      }
    }
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `01/37 ExpandCapability` — sent once per session right after `01/03`.
class ExpandCapabilityPacket {
  static const int cmdId = 0x37;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `01/31 SettingRelated` — six empty tags `01..06`.
class SettingRelatedPacket {
  static const int cmdId = 0x31;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv();
    for (var t = 0x01; t <= 0x06; t++) {
      tlv.putEmpty(t);
    }
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `01/3F ReverseCapabilities` — exact bytes observed from the official app.
class ReverseCapabilitiesPacket {
  static const int cmdId = 0x3F;
  static final Uint8List capabilities =
      HuaweiCrypto.hexToBytes('fdf773fa29bfffef04');

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putBytes(0x01, capabilities);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `01/35 ConnectStatus` — tag `01` = `0x01`.
class ConnectStatusPacket {
  static const int cmdId = 0x35;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putByte(0x01, 0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// Generic success reply (`7F = 000186A0`) for band-initiated requests.
class SuccessAckPacket {
  static List<Uint8List> encode(
    ParamsProvider params, {
    required int serviceId,
    required int commandId,
  }) {
    final tlv = HuaweiTlv()..putBytes(0x7F, HuaweiConstants.resultSuccess);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: serviceId,
      commandId: commandId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class AcceptAgreementsPacket {
  static const int cmdId = 0x30;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    HuaweiTlv item(String name) => HuaweiTlv()
      ..putString(0x03, name)
      ..putByte(0x04, 0x01)
      ..putString(0x05, '20230508-20230508-0-0')
      ..putString(0x06, ts);

    final list = HuaweiTlv()
      ..putTlv(0x82, item('software_update_service_statement'))
      ..putTlv(0x82, item('device_information_management'))
      ..putTlv(0x82, item('user_license_agreement'));

    final tlv = HuaweiTlv()..putTlv(0x81, list);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class SetUpDeviceStatusPacket {
  static const int cmdId = 0x3E;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    int relationship = 1,
    String deviceName = 'HuaBand',
  }) {
    final tlv = HuaweiTlv()
      ..putByte(0x01, relationship)
      ..putString(0x02, deviceName)
      ..putByte(0x03, 0x00);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class ExtendedAccountPacket {
  static const int serviceId = 0x1A;
  static const int cmdId = 0x05;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    String account = '',
  }) {
    final tlv = HuaweiTlv();
    if (account.isNotEmpty) {
      tlv.putString(0x01, account);
    } else {
      tlv.putByte(0x01, 0x00);
    }
    tlv.putByte(0x03, 0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: serviceId,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class SupportedCommandsPacket {
  static const int cmdId = 0x03;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class SupportedServicesPacket {
  static const int cmdId = 0x02;
  static final Uint8List knownSupportedServices = Uint8List.fromList([
    0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A,
    0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x14,
    0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x1D, 0x20,
    0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x2A, 0x2B, 0x2D, 0x2E,
    0x30, 0x32, 0x33, 0x34, 0x35,
  ]);

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putBytes(0x01, knownSupportedServices);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: DeviceConfigService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}
