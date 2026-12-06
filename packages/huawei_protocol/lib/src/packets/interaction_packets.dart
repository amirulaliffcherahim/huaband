import 'dart:typed_data';

import '../constants.dart';
import '../frame.dart';
import '../tlv.dart';

// ---------------------------------------------------------------------------
// 0x02 - notifications and calls
// ---------------------------------------------------------------------------

class NotificationsService {
  static const int id = 0x02;
}

/// Notification kinds the band understands.
class NotificationKind {
  static const int call = 0x01;
  static const int sms = 0x02;
  static const int weChat = 0x03;
  static const int qq = 0x0B;
  static const int stop = 0x0C;
  static const int startCall = 0x0D;
  static const int missedCall = 0x0E;
  static const int email = 0x0F;
  static const int outgoingCall = 0x32;
  static const int generic = 0x7F;
}

/// Text slots inside the notification body.
class NotificationText {
  static const int text = 0x01;
  static const int sender = 0x02;
  static const int title = 0x03;
  static const int weather = 0x0A;
}

class NotificationTextElement {
  final int type;
  final String value;
  const NotificationTextElement(this.type, this.value);
}

class NotificationActionPacket {
  static const int cmdId = 0x01;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int msgId,
    required int kind,
    required List<NotificationTextElement> content,
    String? sourceAppId,
    String? category,
    int? timestampSec,
    String? notificationKey,
    int? notificationId,
    String? channelId,
  }) {
    final tlv = HuaweiTlv()
      ..putInt(0x01, msgId)
      ..putByte(0x02, kind)
      ..putBool(0x03, true);

    if (content.isNotEmpty) {
      final sub = HuaweiTlv();
      for (final el in content) {
        final elTlv = HuaweiTlv()
          ..putByte(0x0E, el.type)
          ..putByte(0x0F, 0x00);
        if (el.value.isNotEmpty) elTlv.putString(0x10, el.value);
        sub.putTlv(0x8D, elTlv);
      }
      tlv.putTlv(0x84, HuaweiTlv()..putTlv(0x8C, sub));
    } else {
      tlv.putEmpty(0x04);
    }

    if (sourceAppId != null && sourceAppId.isNotEmpty) {
      final trimmed =
          sourceAppId.length > 127 ? sourceAppId.substring(0, 127) : sourceAppId;
      tlv.putString(0x11, trimmed);
    }
    if (category != null && category.isNotEmpty) tlv.putString(0x12, category);
    if (timestampSec != null) tlv.putInt(0x15, timestampSec);
    if (notificationKey != null) {
      tlv.putString(0x19, notificationKey);
      tlv.putInt(0x1A, notificationId ?? 0);
      tlv.putString(0x1B, channelId ?? '');
    }

    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: NotificationsService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class NotificationStatePacket {
  static const int cmdId = 0x04;

  /// [status] mirrors the official `81{02,03}` pair.
  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    int status = 1,
  }) {
    final tlv = HuaweiTlv()
      ..putTlv(0x81, HuaweiTlv()..putByte(0x02, status)..putByte(0x03, status));
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: NotificationsService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class NotificationCapabilitiesPacket {
  static const int cmdId = 0x05;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: NotificationsService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `02/02` — query band's notification filter/capability table (sent on connect).
class NotificationFilterQueryPacket {
  static const int cmdId = 0x02;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: NotificationsService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

// ---------------------------------------------------------------------------
// 0x25 - media / music control
// ---------------------------------------------------------------------------

class MusicService {
  static const int id = 0x25;
}

class MusicPlayState {
  static const int playing = 1;
  static const int paused = 0;
  static const int stopped = 2;
}

class MusicInfoPacket {
  static const int cmdId = 0x02;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required String artist,
    required String song,
    required int playState,
    int maxVolume = 15,
    int currentVolume = 7,
  }) {
    final tlv = HuaweiTlv()
      ..putString(0x01, artist)
      ..putString(0x02, song)
      ..putByte(0x03, playState)
      ..putByte(0x04, maxVolume)
      ..putByte(0x05, currentVolume);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: MusicService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class MusicControlEvent {
  final int? button;
  final int? volume;

  const MusicControlEvent({this.button, this.volume});

  static const int play = 1;
  static const int pause = 2;
  static const int previous = 3;
  static const int next = 4;
  static const int volumeUp = 5;
  static const int volumeDown = 6;

  /// `25/03` arrives unencrypted.
  factory MusicControlEvent.fromTlv(HuaweiTlv tlv) {
    int? button;
    int? volume;
    if (tlv.contains(0x01)) {
      final b = tlv.getBytes(0x01);
      final v = b[b.length - 1];
      // 64/100 mean "left the music screen" - not a button.
      if (v != 64 && v != 100) button = v;
    }
    if (tlv.contains(0x02)) {
      final b = tlv.getBytes(0x02);
      volume = b[b.length - 1];
    }
    return MusicControlEvent(button: button, volume: volume);
  }
}

class MusicInfoParamsPacket {
  static const int cmdId = 0x04;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()
      ..putEmpty(0x01)
      ..putEmpty(0x02)
      ..putEmpty(0x03);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: MusicService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

// ---------------------------------------------------------------------------
// 0x0B - find phone
// ---------------------------------------------------------------------------

class FindPhoneService {
  static const int id = 0x0B;
}

class FindPhoneStopPacket {
  static const int cmdId = 0x02;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putByte(0x01, 2);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: FindPhoneService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: false,
    );
  }
}

class FindPhoneEvent {
  final bool start;
  const FindPhoneEvent(this.start);

  factory FindPhoneEvent.fromTlv(HuaweiTlv tlv) =>
      FindPhoneEvent(tlv.contains(0x01) && tlv.getBool(0x01));
}

// ---------------------------------------------------------------------------
// 0x0F - weather
// ---------------------------------------------------------------------------

class WeatherService {
  static const int id = 0x0F;
}

/// Band-side icon codes (index == wire byte).
class WeatherIcon {
  static const int sunny = 0x00;
  static const int cloudy = 0x01;
  static const int overcast = 0x02;
  static const int showers = 0x03;
  static const int thunderstorms = 0x04;
  static const int thunderAndHail = 0x05;
  static const int sleet = 0x06;
  static const int lightRain = 0x07;
  static const int rain = 0x08;
  static const int heavyRain = 0x09;
  static const int rainStorm = 0x0A;
  static const int heavyRainStorms = 0x0B;
  static const int severeRainStorms = 0x0C;
  static const int snowFlurries = 0x0D;
  static const int lightSnow = 0x0E;
  static const int snow = 0x0F;
  static const int heavySnow = 0x10;
  static const int snowstorms = 0x11;
  static const int fog = 0x12;
  static const int haze = 0x13;
  static const int dust = 0x14;
  static const int sandstorm = 0x15;
  static const int unknown = 0xFF;

  /// Map a WMO weather code (Open-Meteo) to a Huawei icon.
  static int fromWmo(int code) {
    if (code == 0) return sunny;
    if (code <= 2) return cloudy;
    if (code == 3) return overcast;
    if (code == 45 || code == 48) return fog;
    if (code >= 51 && code <= 57) return lightRain;
    if (code >= 61 && code <= 65) return rain;
    if (code == 66 || code == 67) return sleet;
    if (code >= 71 && code <= 77) return snow;
    if (code >= 80 && code <= 82) return showers;
    if (code == 85 || code == 86) return heavySnow;
    if (code >= 95 && code <= 99) return thunderstorms;
    return unknown;
  }
}

class CurrentWeatherPacket {
  static const int cmdId = 0x01;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required int icon,
    required int currentTemperature,
    required int lowestTemperature,
    required int highestTemperature,
    required String locationName,
    int? windDirectionDeg,
    int? windSpeed,
    int? humidity,
    int? uvIndex,
    int? feelLike,
    int? observationTimeSec,
    String sourceName = 'Open-Meteo',
    bool fahrenheit = false,
  }) {
    final tlv = HuaweiTlv();

    final tlv81 = HuaweiTlv()..putByte(0x02, icon);
    if (windSpeed != null || windDirectionDeg != null) {
      final dir = windDirectionDeg == null ? 0 : ((windDirectionDeg + 22) ~/ 45) % 8;
      final spd = windSpeed ?? 0;
      tlv81.putShort(0x03, ((dir & 0xFF) << 8) | (spd & 0xFF));
    }
    tlv.putTlv(0x81, tlv81);

    tlv.putTlv(
      0x85,
      HuaweiTlv()
        ..putByte(0x06, lowestTemperature)
        ..putByte(0x07, highestTemperature),
    );
    tlv.putString(0x08, locationName);
    tlv.putByte(0x09, currentTemperature);
    tlv.putByte(0x0A, fahrenheit ? 1 : 0);
    if (observationTimeSec != null) tlv.putInt(0x0C, observationTimeSec);
    tlv.putString(0x0E, sourceName);
    if (uvIndex != null) tlv.putByte(0x0F, uvIndex);
    if (humidity != null) tlv.putByte(0x10, humidity);
    if (feelLike != null) tlv.putByte(0x12, feelLike);

    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WeatherService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class WeatherSupportPacket {
  static const int cmdId = 0x02;

  static List<Uint8List> encodeRequest(ParamsProvider params) {
    final tlv = HuaweiTlv()..putEmpty(0x01);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WeatherService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class WeatherResponsePacket {
  static const int cmdId = 0x04;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    int responseValue = 0,
  }) {
    final tlv = HuaweiTlv()..putByte(0x01, responseValue);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WeatherService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class WeatherTempFormatPacket {
  static const int cmdId = 0x05;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    bool fahrenheit = false,
  }) {
    final tlv = HuaweiTlv()..putByte(0x01, fahrenheit ? 1 : 0);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WeatherService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `0F/03` — band requests a weather refresh (`01=0001`); reply with result code.
class WeatherRefreshPacket {
  static const int cmdId = 0x03;

  static List<Uint8List> encodeAck(
    ParamsProvider params, {
    bool ok = true,
  }) {
    final tlv = HuaweiTlv()
      ..putInt(
        0x7F,
        ok ? HuaweiConstants.resultSuccessInt : HuaweiConstants.resultSuccessInt + 1,
      );
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WeatherService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `0F/09` — weather capability / forecast mode (`01=03`, sent on connect).
class WeatherCapabilityPacket {
  static const int cmdId = 0x09;

  static List<Uint8List> encodeRequest(ParamsProvider params, {int mode = 3}) {
    final tlv = HuaweiTlv()..putByte(0x01, mode);
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WeatherService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

/// `0F/0C` — enable weather push on the band (`81={02=01}`, paired with `0F/04` & `0F/05`).
class WeatherPushEnablePacket {
  static const int cmdId = 0x0C;

  static List<Uint8List> encodeRequest(ParamsProvider params, {bool enable = true}) {
    final tlv = HuaweiTlv()
      ..putTlv(0x81, HuaweiTlv()..putByte(0x02, enable ? 1 : 0));
    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WeatherService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class WeatherForecastPacket {
  static const int cmdId = 0x08;

  static List<Uint8List> encodeRequest(
    ParamsProvider params, {
    required List<WeatherTimeData> hourly,
    required List<WeatherDayData> daily,
  }) {
    final tlv = HuaweiTlv();

    if (hourly.isNotEmpty) {
      final container = HuaweiTlv();
      for (final h in hourly) {
        container.putTlv(
          0x82,
          HuaweiTlv()
            ..putInt(0x03, h.timestampSec)
            ..putByte(0x04, h.icon)
            ..putByte(0x05, h.temperature),
        );
      }
      tlv.putTlv(0x81, container);
    }

    if (daily.isNotEmpty) {
      final container = HuaweiTlv();
      for (final d in daily) {
        final item = HuaweiTlv()
          ..putInt(0x03, d.timestampSec)
          ..putByte(0x04, d.icon)
          ..putByte(0x05, d.highTemperature)
          ..putByte(0x06, d.lowTemperature);
        if (d.sunrise != null) item.putInt(0x07, d.sunrise!);
        if (d.sunset != null) item.putInt(0x08, d.sunset!);
        container.putTlv(0x82, item);
      }
      tlv.putTlv(0x83, container);
    }

    return HuaweiFrameCodec.encodePacket(
      params: params,
      serviceId: WeatherService.id,
      commandId: cmdId,
      tlv: tlv,
      encrypted: true,
    );
  }
}

class WeatherTimeData {
  final int timestampSec;
  final int icon;
  final int temperature;
  const WeatherTimeData(this.timestampSec, this.icon, this.temperature);
}

class WeatherDayData {
  final int timestampSec;
  final int icon;
  final int highTemperature;
  final int lowTemperature;
  final int? sunrise;
  final int? sunset;
  const WeatherDayData({
    required this.timestampSec,
    required this.icon,
    required this.highTemperature,
    required this.lowTemperature,
    this.sunrise,
    this.sunset,
  });
}
