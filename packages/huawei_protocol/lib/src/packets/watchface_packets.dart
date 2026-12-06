import 'dart:typed_data';

import '../frame.dart';
import '../tlv.dart';

/// `0x27` — watchfaces (the roadmap said 0x28, which is the file-transfer bus).
class WatchfaceService {
  static const int id = 0x27;
}

class WatchfaceDeviceParams {
  final String maxVersion;
  final int supportFileType;
  final int sort;
  final String otherVersions;

  const WatchfaceDeviceParams({
    this.maxVersion = '',
    this.supportFileType = 1,
    this.sort = 1,
    this.otherVersions = '',
  });

  static WatchfaceDeviceParams parse(HuaweiTlv tlv) => WatchfaceDeviceParams(
        maxVersion: tlv.contains(0x01) ? tlv.getString(0x01) : '',
        supportFileType: tlv.contains(0x04) ? tlv.getByte(0x04) : 1,
        sort: tlv.contains(0x05) ? tlv.getByte(0x05) : 1,
        otherVersions: tlv.contains(0x06) ? tlv.getString(0x06) : '',
      );
}

class WatchfaceParamsPacket {
  static const int cmdId = 0x01;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv();
    for (final tag in [0x01, 0x02, 0x03, 0x04, 0x05, 0x0E, 0x0F]) {
      tlv.putEmpty(tag);
    }
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WatchfaceService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// One installed watchface.
class InstalledWatchface {
  final String fileName;
  final String version;

  /// bit0 current, bit1 factory, bit3 editable, bit4 video, bit5 photo,
  /// bit6 tryout, bit7 kaleidoscope.
  final int type;
  final int expandedType;

  const InstalledWatchface({
    required this.fileName,
    required this.version,
    required this.type,
    this.expandedType = 0,
  });

  bool get isCurrent => (type & 1) == 1;
  bool get isFactory => ((type >> 1) & 1) == 1;
  bool get isEditable => ((type >> 3) & 1) == 1;
  bool get isVideo => ((type >> 4) & 1) == 1;
  bool get isPhoto => ((type >> 5) & 1) == 1;
  bool get isTryout => ((type >> 6) & 1) == 1;
  bool get isKaleidoscope => ((type >> 7) & 1) == 1;

  String get label => fileName.replaceAll(RegExp(r'\.hwt$'), '');

  factory InstalledWatchface.fromTlv(HuaweiTlv tlv) => InstalledWatchface(
        fileName: tlv.getString(0x03),
        version: tlv.getString(0x04),
        type: tlv.getByte(0x05),
        expandedType: tlv.contains(0x07) ? tlv.getByte(0x07) : 0,
      );
}

class WatchfaceListPacket {
  static const int cmdId = 0x02;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()
      ..putEmpty(0x01)
      ..putByte(0x06, 0x03);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WatchfaceService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static List<InstalledWatchface> parse(HuaweiTlv tlv) => [
        for (final sub in tlv.getObject(0x81).getObjects(0x82))
          InstalledWatchface.fromTlv(sub),
      ];
}

class WatchfaceOperationPacket {
  static const int cmdId = 0x03;
  static const int opActivate = 1;
  static const int opDelete = 2;

  /// Top-level TLV verified against Band 11 Pro Turn 2 capture (`397.593`, `391.895`):
  /// `01=<id> | 02=<version> | 03=<op>` (+ optional `05=<width> | 06=<height>`).
  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required String fileName,
    String version = '',
    required int operation,
    int? width,
    int? height,
  }) {
    final base = fileName.replaceAll(RegExp(r'\.hwt$', caseSensitive: false), '');
    String id = base;
    String ver = version;
    if (ver.isEmpty && base.contains('_')) {
      final idx = base.indexOf('_');
      id = base.substring(0, idx);
      ver = base.substring(idx + 1);
    }
    final tlv = HuaweiTlv()
      ..putString(0x01, id)
      ..putString(0x02, ver)
      ..putByte(0x03, operation);
    if (width != null) tlv.putShort(0x05, width);
    if (height != null) tlv.putShort(0x06, height);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WatchfaceService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class WatchfaceConfirmPacket {
  static const int cmdId = 0x05;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required String fileName,
    required String version,
  }) {
    final tlv = HuaweiTlv()
      ..putString(0x01, fileName)
      ..putString(0x02, version)
      ..putInt(0x7F, 0x000186A0);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WatchfaceService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class WatchfaceNamesPacket {
  static const int cmdId = 0x06;

  static List<Uint8List> encodeRequest(
    ParamsProvider params,
    List<String> fileNames,
  ) {
    final list = HuaweiTlv();
    for (final f in fileNames) {
      list.putTlv(0x83, HuaweiTlv()..putString(0x04, f));
    }
    final tlv = HuaweiTlv()
      ..putByte(0x01, 0x01)
      ..putTlv(0x82, list);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WatchfaceService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static Map<String, String> parse(HuaweiTlv tlv) {
    final out = <String, String>{};
    for (final sub in tlv.getObject(0x82).getObjects(0x83)) {
      if (sub.contains(0x04) && sub.contains(0x05)) {
        out[sub.getString(0x04)] = sub.getString(0x05);
      }
    }
    return out;
  }
}
