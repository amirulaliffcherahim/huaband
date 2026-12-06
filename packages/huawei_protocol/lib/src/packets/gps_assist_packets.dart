import 'dart:typed_data';

import '../constants.dart';
import '../frame.dart';
import '../tlv.dart';

/// `0x18` — phone-assisted GPS (`GpsAndTime`).
class GpsAndTimeService {
  static const int id = 0x18;
}

class GpsParametersPacket {
  static const int cmdId = 0x01;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x81);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsAndTimeService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static ({int supportBitmap, int format, int locationsPerMsg, int threshold})
      parse(HuaweiTlv tlv) {
    final c = tlv.contains(0x81) ? tlv.getObject(0x81) : tlv;
    return (
      supportBitmap: c.getAsIntOr(0x02, 0),
      format: c.getByteOrNull(0x03) ?? 0,
      locationsPerMsg: c.getByteOrNull(0x04) ?? 1,
      threshold: c.getByteOrNull(0x05) ?? 0,
    );
  }
}

/// `18/04` — GPS assist config pushed on connect (`01=0f | 02=00`).
/// Official captures show the band initiates `1F/01` AGNSS ~0.5s after this.
class GpsConfigPacket {
  static const int cmdId = 0x04;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    int mode = 0x0F,
    int flag = 0x00,
  }) {
    final tlv = HuaweiTlv()
      ..putByte(0x01, mode)
      ..putByte(0x02, flag);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsAndTimeService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `18/06` — band queries phone GPS availability; reply with success/denied.
class GpsStatusQueryPacket {
  static const int cmdId = 0x06;

  static List<Uint8List> encodeAck(
    ParamsProvider params, {
    bool available = true,
  }) {
    final tlv = HuaweiTlv()
      ..putInt(
        0x7F,
        available
            ? HuaweiConstants.resultSuccessInt
            : HuaweiConstants.resultSuccessInt + 1,
      );
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsAndTimeService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `18/08` — band live GPS-assist heartbeat during workouts; ACK with success.
class GpsHeartbeatPacket {
  static const int cmdId = 0x08;

  static List<Uint8List> encodeAck(ParamsProvider params) {
    final tlv = HuaweiTlv()..putInt(0x7F, HuaweiConstants.resultSuccessInt);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsAndTimeService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class GpsStatusPacket {
  static const int cmdId = 0x02;

  static bool parseEnable(HuaweiTlv tlv) =>
      tlv.contains(0x01) && tlv.getByte(0x01) == 0x01;

  static List<Uint8List> encodeAck(ParamsProvider params) {
    final tlv = HuaweiTlv()..putInt(0x7F, HuaweiConstants.resultSuccessInt);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsAndTimeService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class GpsDataPacket {
  static const int cmdId = 0x03;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required double lat,
    required double lon,
    double altitude = 0,
    double speed = 0,
    double bearing = 0,
    double accuracy = 10,
    double distance = 0,
    double totalDistance = 0,
    required int startTimeSec,
    required int endTimeSec,
  }) {
    final gps = HuaweiTlv()
      ..putDouble(0x03, speed)
      ..putDouble(0x04, distance)
      ..putDouble(0x05, altitude)
      ..putDouble(0x06, totalDistance)
      ..putInt(0x07, startTimeSec)
      ..putInt(0x08, endTimeSec)
      ..putDouble(0x09, lat)
      ..putDouble(0x0A, lon)
      ..putDouble(0x0D, bearing)
      ..putDouble(0x0E, accuracy);
    final tlv = HuaweiTlv()
      ..putTlv(0x81, HuaweiTlv()..putTlv(0x82, gps));
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsAndTimeService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class CurrentGpsPacket {
  static const int cmdId = 0x07;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int timestampSec,
    required double lat,
    required double lon,
  }) {
    final tlv = HuaweiTlv()
      ..putInt(0x01, timestampSec)
      ..putDouble(0x02, lat)
      ..putDouble(0x03, lon);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: GpsAndTimeService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}
