import 'dart:typed_data';

import '../frame.dart';
import '../tlv.dart';

/// `0x08` — alarms.
class AlarmsService {
  static const int id = 0x08;
}

class EventAlarm {
  int index;
  bool enabled;
  int startHour;
  int startMinute;

  /// Bitfield, bit0 = Monday … bit6 = Sunday. 0 = once.
  int repeat;
  String name;

  EventAlarm({
    required this.index,
    this.enabled = false,
    this.startHour = 7,
    this.startMinute = 0,
    this.repeat = 0,
    this.name = 'Alarm',
  });

  factory EventAlarm.fromTlv(HuaweiTlv tlv) => EventAlarm(
        index: tlv.getByte(0x03),
        enabled: tlv.contains(0x04) && tlv.getBool(0x04),
        startHour: tlv.contains(0x05) ? (tlv.getShort(0x05) >> 8) & 0xFF : -1,
        startMinute: tlv.contains(0x05) ? tlv.getShort(0x05) & 0xFF : -1,
        repeat: tlv.contains(0x06) ? tlv.getByte(0x06) : 0,
        name: tlv.contains(0x07) ? tlv.getString(0x07) : 'Alarm',
      );

  HuaweiTlv toTlv() => HuaweiTlv()
    ..putByte(0x03, index)
    ..putBool(0x04, enabled)
    ..putShort(0x05, (startHour << 8) | (startMinute & 0xFF))
    ..putByte(0x06, repeat)
    ..putString(0x07, name);

  String get timeLabel =>
      '${startHour.toString().padLeft(2, '0')}:${startMinute.toString().padLeft(2, '0')}';

  List<String> get days {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final out = <String>[];
    for (var i = 0; i < 7; i++) {
      if (repeat & (1 << i) != 0) out.add(names[i]);
    }
    return out;
  }
}

class SmartAlarm {
  bool enabled;
  int startHour;
  int startMinute;
  int repeat;
  int aheadTime;

  SmartAlarm({
    this.enabled = false,
    this.startHour = 7,
    this.startMinute = 0,
    this.repeat = 0,
    this.aheadTime = 0,
  });

  factory SmartAlarm.fromTlv(HuaweiTlv tlv) => SmartAlarm(
        enabled: tlv.contains(0x04) && tlv.getBool(0x04),
        startHour: tlv.contains(0x05) ? (tlv.getShort(0x05) >> 8) & 0xFF : 0,
        startMinute: tlv.contains(0x05) ? tlv.getShort(0x05) & 0xFF : 0,
        repeat: tlv.contains(0x06) ? tlv.getByte(0x06) : 0,
        aheadTime: tlv.contains(0x07) ? tlv.getByte(0x07) : 0,
      );

  HuaweiTlv toTlv() => HuaweiTlv()
    ..putByte(0x03, 1)
    ..putBool(0x04, enabled)
    ..putShort(0x05, (startHour << 8) | (startMinute & 0xFF))
    ..putByte(0x06, repeat)
    ..putByte(0x07, aheadTime);
}

class EventAlarmsPacket {
  static const int cmdId = 0x01;

  /// Sends the whole set; the band replaces its list. Empty list disables all.
  static List<Uint8List> encodeRequest(
    ParamsProvider params,
    List<EventAlarm> alarms,
  ) {
    final container = HuaweiTlv();
    if (alarms.isEmpty) {
      container.putTlv(0x82, HuaweiTlv()..putByte(0x03, 0x01));
    } else {
      for (final a in alarms) {
        container.putTlv(0x82, a.toTlv());
      }
    }
    final tlv = HuaweiTlv()..putTlv(0x81, container);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: AlarmsService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class SmartAlarmPacket {
  static const int cmdId = 0x02;

  static List<Uint8List> encodeRequest(ParamsProvider params, SmartAlarm a) {
    final tlv = HuaweiTlv()
      ..putTlv(0x81, HuaweiTlv()..putTlv(0x82, a.toTlv()));
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: AlarmsService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class AlarmsListPacket {
  static const int eventCmdId = 0x03;
  static const int smartCmdId = 0x04;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int commandId,
  }) {
    final tlv = HuaweiTlv()..putEmpty(0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: AlarmsService.id,
      commandId: commandId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static List<EventAlarm> parseEventAlarms(HuaweiTlv tlv) {
    final out = <EventAlarm>[];
    if (!tlv.contains(0x81)) return out;
    for (final sub in tlv.getObject(0x81).getObjects(0x82)) {
      out.add(EventAlarm.fromTlv(sub));
    }
    return out;
  }

  static SmartAlarm? parseSmartAlarm(HuaweiTlv tlv) {
    if (!tlv.contains(0x81)) return null;
    final c = tlv.getObject(0x81);
    return c.contains(0x82) ? SmartAlarm.fromTlv(c.getObject(0x82)) : null;
  }
}

/// `0x07` health monitoring toggles. All of these take `01=<0|1>` and the two
/// alert variants add `02=<threshold>`.
class HealthTogglePacket {
  /// TruSleep
  static const int trueSleepCmdId = 0x16;

  /// Continuous heart rate
  static const int continuousHrCmdId = 0x17;

  /// Automatic SpO2
  static const int autoSpo2CmdId = 0x24;

  /// High heart-rate alert (`02` = bpm)
  static const int highHrAlertCmdId = 0x1D;

  /// Low heart-rate alert (`02` = bpm)
  static const int lowHrAlertCmdId = 0x22;

  /// Low SpO2 alert (`02` = percent)
  static const int lowSpo2AlertCmdId = 0x25;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int commandId,
    required bool enabled,
    int? threshold,
  }) {
    final tlv = HuaweiTlv()..putBool(0x01, enabled);
    if (threshold != null) tlv.putByte(0x02, threshold);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: 0x07,
      commandId: commandId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `07/28` — running pace zone boundaries in **seconds per km** (descending,
/// slowest to fastest: Jog / Marathon / Lactate / Anaerobic End / Anaerobic Pwr
/// / Max). Verified against Huawei Health captures (`01=02b3..06=0193` = 691..403 s/km).
///
/// NOTE: earlier code mislabelled this as HR zones and sent BPM here. Real HR
/// zones are `07/21` ([HeartRateZoneConfigPacket]).
class RunPaceConfigPacket {
  static const int cmdId = 0x28;

  static List<Uint8List> encodeRequest(
    ParamsProvider params,
    List<int> paceSecPerKm,
  ) {
    if (paceSecPerKm.length != 6) {
      throw ArgumentError.value(
          paceSecPerKm, 'paceSecPerKm', 'need exactly 6 pace bounds (s/km)');
    }
    final tlv = HuaweiTlv();
    for (var i = 0; i < 6; i++) {
      tlv.putShort(i + 1, paceSecPerKm[i].clamp(120, 1200));
    }
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: 0x07,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }

  static List<int> parse(HuaweiTlv tlv) =>
      [for (var i = 1; i <= 6; i++) tlv.getShort(i)];
}

/// `07/21` — extended Heart Rate Zones config (`HeartRateZoneConfigPacket`,
/// Gadgetbridge `FitnessData.HeartRateZoneConfigPacket.id_extended`).
///
/// Sends both MHR (tags `02..06`) and HRR/Karvonen (tags `0D..11`) 5-zone
/// boundaries, `maxHr` (`07`, `0B`), `restingHr` (`0C`), `method` (`0A`:
/// 0=MHR, 1=HRR, 2=LTHR), and high-HR warning (`08`, `09`).
class HeartRateZoneConfigPacket {
  static const int cmdId = 0x21;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required List<int> zones6, // [z1, z2, z3, z4, z5, maxHr]
    int restingHr = 57,
    int method = 1, // 0=MHR, 1=HRR (Karvonen), 2=LTHR
    bool warningEnabled = true,
    int? warningLimit,
  }) {
    if (zones6.length != 6) {
      throw ArgumentError.value(zones6, 'zones6', 'need 6 ascending bpm values');
    }
    final maxHr = zones6[5].clamp(120, 220);
    final rhr = restingHr.clamp(35, 110);
    final warn = (warningLimit ?? maxHr).clamp(120, 220);
    final mhrZones = [
      (maxHr * 0.50).round().clamp(60, 220),
      (maxHr * 0.60).round().clamp(60, 220),
      (maxHr * 0.70).round().clamp(60, 220),
      (maxHr * 0.80).round().clamp(60, 220),
      (maxHr * 0.90).round().clamp(60, 220),
    ];
    final sub = HuaweiTlv()
      ..putByte(0x08, warningEnabled ? 1 : 0)
      ..putByte(0x09, warn)
      ..putByte(0x02, mhrZones[0])
      ..putByte(0x03, mhrZones[1])
      ..putByte(0x04, mhrZones[2])
      ..putByte(0x05, mhrZones[3])
      ..putByte(0x06, mhrZones[4])
      ..putByte(0x07, maxHr)
      ..putByte(0x0B, maxHr)
      ..putByte(0x0A, method.clamp(0, 2))
      ..putByte(0x0C, rhr)
      ..putByte(0x0D, zones6[0].clamp(60, 220))
      ..putByte(0x0E, zones6[1].clamp(60, 220))
      ..putByte(0x0F, zones6[2].clamp(60, 220))
      ..putByte(0x10, zones6[3].clamp(60, 220))
      ..putByte(0x11, zones6[4].clamp(60, 220));
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: 0x07,
      commandId: cmdId,
      tlv: HuaweiTlv()..putTlv(0x81, sub),
      encrypted: true,
    );
  }
}

/// Legacy alias kept for source compatibility — delegates to [RunPaceConfigPacket].
typedef HrZonesPacket = RunPaceConfigPacket;

/// `01/04` — date/time format (`dateFormat`: 1=MM-DD, 2=DD-MM; `timeFormat`: 1=12h, 2=24h).
class DateFormatPacket {
  static const int cmdId = 0x04;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    int dateFormat = 1,
    required bool use24h,
  }) {
    final tlv = HuaweiTlv()
      ..putTlv(
        0x81,
        HuaweiTlv()
          ..putByte(0x02, dateFormat)
          ..putByte(0x03, use24h ? 2 : 1),
      );
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: 0x01,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `01/09` — raise-to-wake (activate screen on wrist lift).
class RaiseToWakePacket {
  static const int cmdId = 0x09;

  static List<Uint8List> encodeRequest(ParamsProvider params, bool enabled) {
    final tlv = HuaweiTlv()..putBool(0x01, enabled);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: 0x01,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `01/0B` (delete) / `01/0C` (set) — Do Not Disturb schedule.
class DndPacket {
  static const int deleteCmdId = 0x0B;
  static const int addCmdId = 0x0C;

  static List<Uint8List> encodeSet(
    ParamsProvider params, {
    required bool enabled,
    int startHour = 22,
    int startMinute = 0,
    int endHour = 7,
    int endMinute = 0,
    int cycle = 0x7F, // all days
  }) {
    if (!enabled) {
      final tlv = HuaweiTlv()
        ..putTlv(0x81, HuaweiTlv()..putByte(0x02, 0x01));
      return HuaweiFrameCodec.encodePacket(
        params: params,
        serviceId: 0x01,
        commandId: deleteCmdId,
        tlv: tlv,
        encrypted: true,
      );
    }
    final tlv = HuaweiTlv()
      ..putTlv(
        0x81,
        HuaweiTlv()
          ..putByte(0x02, 0x01)
          ..putBool(0x03, true)
          ..putByte(0x04, 0x00)
          ..putBytes(0x05, Uint8List.fromList([startHour, startMinute]))
          ..putBytes(0x06, Uint8List.fromList([endHour, endMinute]))
          ..putByte(0x07, cycle),
      );
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: 0x01,
      commandId: addCmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `07/07` — Stand / sedentary reminder.
class ActivityReminderPacket {
  static const int cmdId = 0x07;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required bool enabled,
    int intervalMinutes = 60,
    int startHour = 9,
    int startMinute = 0,
    int endHour = 21,
    int endMinute = 0,
    int cycle = 0x7F,
  }) {
    final tlv = HuaweiTlv()
      ..putTlv(
        0x81,
        HuaweiTlv()
          ..putBool(0x02, enabled)
          ..putByte(0x03, intervalMinutes)
          ..putBytes(0x04, Uint8List.fromList([startHour, startMinute]))
          ..putBytes(0x05, Uint8List.fromList([endHour, endMinute]))
          ..putByte(0x06, cycle),
      );
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: 0x07,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}
