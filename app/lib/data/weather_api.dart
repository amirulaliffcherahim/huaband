import 'dart:convert';
import 'dart:io';

/// Free weather from Open-Meteo (no API key).
class WeatherApi {
  static const _host = 'api.open-meteo.com';

  Future<WeatherNow?> current(double lat, double lon) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final uri = Uri.https(_host, '/v1/forecast', {
        'latitude': lat.toStringAsFixed(3),
        'longitude': lon.toStringAsFixed(3),
        'current': 'temperature_2m,relative_humidity_2m,apparent_temperature,'
            'weather_code,wind_speed_10m,wind_direction_10m,uv_index',
        'daily': 'weather_code,temperature_2m_max,temperature_2m_min,'
            'sunrise,sunset',
        'hourly': 'temperature_2m,weather_code',
        'timezone': 'auto',
        'forecast_days': '7',
      });
      final req = await client.getUrl(uri);
      final res = await req.close();
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final json = jsonDecode(body) as Map<String, dynamic>;
      return WeatherNow.fromJson(json);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

class WeatherNow {
  final int code;
  final int temperature;
  final int feelLike;
  final int humidity;
  final int windSpeed;
  final int windDirection;
  final int uvIndex;
  final int highTemp;
  final int lowTemp;
  final List<WeatherHour> hourly;
  final List<WeatherDay> daily;

  WeatherNow({
    required this.code,
    required this.temperature,
    required this.feelLike,
    required this.humidity,
    required this.windSpeed,
    required this.windDirection,
    required this.uvIndex,
    required this.highTemp,
    required this.lowTemp,
    required this.hourly,
    required this.daily,
  });

  factory WeatherNow.fromJson(Map<String, dynamic> j) {
    final cur = (j['current'] as Map?)?.cast<String, dynamic>() ?? {};
    final daily = (j['daily'] as Map?)?.cast<String, dynamic>() ?? {};
    final hourly = (j['hourly'] as Map?)?.cast<String, dynamic>() ?? {};

    int numOf(dynamic v) => v is num ? v.round() : 0;

    final highs = (daily['temperature_2m_max'] as List?) ?? const [];
    final lows = (daily['temperature_2m_min'] as List?) ?? const [];

    final hours = <WeatherHour>[];
    final times = (hourly['time'] as List?) ?? const [];
    final temps = (hourly['temperature_2m'] as List?) ?? const [];
    final codes = (hourly['weather_code'] as List?) ?? const [];
    final now = DateTime.now();
    for (var i = 0; i < times.length && hours.length < 12; i++) {
      final t = DateTime.tryParse(times[i] as String);
      if (t == null || t.isBefore(now)) continue;
      hours.add(WeatherHour(
        t.millisecondsSinceEpoch ~/ 1000,
        codes[i] is num ? (codes[i] as num).toInt() : 0,
        temps[i] is num ? (temps[i] as num).round() : 0,
      ));
    }

    final days = <WeatherDay>[];
    final dTimes = (daily['time'] as List?) ?? const [];
    final dCodes = (daily['weather_code'] as List?) ?? const [];
    final sunRise = (daily['sunrise'] as List?) ?? const [];
    final sunSet = (daily['sunset'] as List?) ?? const [];
    for (var i = 0; i < dTimes.length; i++) {
      final t = DateTime.tryParse('${dTimes[i]}T00:00:00');
      if (t == null) continue;
      days.add(WeatherDay(
        t.millisecondsSinceEpoch ~/ 1000,
        dCodes[i] is num ? (dCodes[i] as num).toInt() : 0,
        i < highs.length && highs[i] is num ? (highs[i] as num).round() : 0,
        i < lows.length && lows[i] is num ? (lows[i] as num).round() : 0,
        i < sunRise.length ? _epoch(sunRise[i] as String?) : null,
        i < sunSet.length ? _epoch(sunSet[i] as String?) : null,
      ));
    }

    return WeatherNow(
      code: numOf(cur['weather_code']),
      temperature: numOf(cur['temperature_2m']),
      feelLike: numOf(cur['apparent_temperature']),
      humidity: numOf(cur['relative_humidity_2m']),
      windSpeed: numOf(cur['wind_speed_10m']),
      windDirection: numOf(cur['wind_direction_10m']),
      uvIndex: numOf(cur['uv_index']),
      highTemp: highs.isNotEmpty && highs.first is num
          ? (highs.first as num).round()
          : numOf(cur['temperature_2m']),
      lowTemp: lows.isNotEmpty && lows.first is num
          ? (lows.first as num).round()
          : numOf(cur['temperature_2m']),
      hourly: hours,
      daily: days,
    );
  }
}

int? _epoch(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return null;
  return d.millisecondsSinceEpoch ~/ 1000;
}

class WeatherHour {
  final int ts;
  final int code;
  final int temp;
  WeatherHour(this.ts, this.code, this.temp);
}

class WeatherDay {
  final int ts;
  final int code;
  final int high;
  final int low;
  final int? sunrise;
  final int? sunset;
  WeatherDay(this.ts, this.code, this.high, this.low, this.sunrise,
      this.sunset);
}
