import 'dart:convert';
import 'dart:io';

/// Malaysia's official open weather API (data.gov.my), sourced from MET
/// Malaysia, CC BY 4.0, **no API key**.
///
/// `GET https://api.data.gov.my/weather/forecast`
///   filters: `contains=<text>@location__location_name`,
///            `contains=St@location__location_id` (St/Rc/Ds/Tn/Dv), `limit=`
///
/// One record per location per day.
class DataGovMyWeather {
  static const _host = 'api.data.gov.my';
  static const defaultLocation = 'Kuala Lumpur';

  Future<DataGovForecast?> forecast({
    String location = defaultLocation,
    int limit = 7,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.https(_host, '/weather/forecast', {
        'limit': '$limit',
        if (location.trim().isNotEmpty)
          'contains': '${location.trim()}@location__location_name',
      });
      final req = await client.getUrl(uri);
      req.followRedirects = true;
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        return DataGovForecast.error('HTTP ${res.statusCode}');
      }
      final decoded = jsonDecode(body);
      if (decoded is! List || decoded.isEmpty) {
        return DataGovForecast.error('no records for "$location"');
      }
      final days = <DataGovDay>[];
      for (final raw in decoded) {
        if (raw is! Map) continue;
        final loc = raw['location'];
        final name = loc is Map ? (loc['location_name']?.toString() ?? '') : '';
        final minT = raw['min_temp'];
        final maxT = raw['max_temp'];
        days.add(DataGovDay(
          location: name,
          date: raw['date']?.toString() ?? '',
          summary: raw['summary_forecast']?.toString() ?? '',
          when: raw['summary_when']?.toString() ?? '',
          morning: raw['morning_forecast']?.toString() ?? '',
          afternoon: raw['afternoon_forecast']?.toString() ?? '',
          night: raw['night_forecast']?.toString() ?? '',
          minTemp: minT is num ? minT.round() : null,
          maxTemp: maxT is num ? maxT.round() : null,
        ));
      }
      if (days.isEmpty) return DataGovForecast.error('empty parse');
      return DataGovForecast(days: days);
    } catch (e) {
      return DataGovForecast.error('$e');
    } finally {
      client.close(force: true);
    }
  }
}

class DataGovDay {
  final String location;
  final String date;
  final String summary;
  final String when;
  final String morning;
  final String afternoon;
  final String night;
  final int? minTemp;
  final int? maxTemp;

  const DataGovDay({
    required this.location,
    required this.date,
    required this.summary,
    required this.when,
    required this.morning,
    required this.afternoon,
    required this.night,
    this.minTemp,
    this.maxTemp,
  });

  int? get epochSec {
    final d = DateTime.tryParse(date);
    return d == null ? null : d.millisecondsSinceEpoch ~/ 1000;
  }

  /// Band icon for this day's summary.
  int get icon => DataGovIcons.fromMalay(summary);
}

class DataGovForecast {
  final List<DataGovDay> days;
  final String? error;

  const DataGovForecast({required this.days, this.error});

  factory DataGovForecast.error(String message) =>
      DataGovForecast(days: const [], error: message);

  bool get ok => error == null && days.isNotEmpty;

  String get location => days.isEmpty ? '' : days.first.location;

  int? get todayMin => days.isEmpty ? null : days.first.minTemp;
  int? get todayMax => days.isEmpty ? null : days.first.maxTemp;
  int? get todayMid {
    final lo = todayMin;
    final hi = todayMax;
    if (lo == null || hi == null) return null;
    return ((lo + hi) / 2).round();
  }

  /// Hourly slots for the band forecast: morning / afternoon / night of today
  /// plus the next two days, which is what the watch can usefully show.
  List<({int ts, int icon, int temp})> hourlySlots() {
    final out = <({int ts, int icon, int temp})>[];
    for (final d in days.take(3)) {
      final base = d.epochSec;
      if (base == null) continue;
      final mid = (((d.minTemp ?? 26) + (d.maxTemp ?? 32)) / 2).round();
      out
        ..add((ts: base + 8 * 3600, icon: DataGovIcons.fromMalay(d.morning), temp: mid))
        ..add((ts: base + 14 * 3600, icon: DataGovIcons.fromMalay(d.afternoon), temp: (d.maxTemp ?? mid)))
        ..add((ts: base + 20 * 3600, icon: DataGovIcons.fromMalay(d.night), temp: mid - 1));
    }
    return out;
  }
}

/// Malay prose -> Huawei icon code.
///
/// Judgment, not spec: the API returns sentences, not codes. Order matters —
/// "Ribut petir di satu dua tempat" is still a thunderstorm.
class DataGovIcons {
  static int fromMalay(String s) {
    final v = s.toLowerCase().trim();
    if (v.isEmpty) return 0xFF;
    if (v.contains('ribut petir')) return 4; // thunderstorm
    if (v.contains('hujan lebat')) return 9; // heavy rain
    if (v.contains('hujan')) return 8; // rain
    if (v.contains('jerebu')) return 0x13; // haze
    if (v.contains('kabus')) return 0x12; // fog
    if (v.contains('mendung')) return 2; // overcast
    if (v.contains('berawan')) return 1; // cloudy
    if (v.contains('tiada hujan')) return 0; // no rain -> sunny
    if (v.contains('cerah')) return 0; // bright
    return 0xFF;
  }

  static String label(String s) {
    final v = s.toLowerCase().trim();
    if (v.contains('ribut petir')) return 'Thunderstorms';
    if (v.contains('hujan lebat')) return 'Heavy rain';
    if (v.contains('hujan')) return 'Rain';
    if (v.contains('jerebu')) return 'Haze';
    if (v.contains('kabus')) return 'Fog';
    if (v.contains('mendung')) return 'Overcast';
    if (v.contains('berawan')) return 'Cloudy';
    if (v.contains('tiada hujan')) return 'No rain';
    if (v.contains('cerah')) return 'Clear';
    return s;
  }
}
