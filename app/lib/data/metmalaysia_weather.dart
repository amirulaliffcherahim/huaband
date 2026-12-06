import 'dart:convert';
import 'dart:io';

/// METMalaysia (`api.met.gov.my`) forecast provider.
///
/// The API is token-gated: register at the METMalaysia developer portal, then
/// the token goes in an `Authorization: METToken <token>` header. Without a
/// token every call answers `Authentication credentials were not provided`.
///
/// The response is a `{"data": [ ... ]}` list of forecast entries. The exact
/// attribute nesting differs between datasets, so parsing walks the tree
/// defensively and gives up cleanly rather than throwing.
class MetMalaysiaWeather {
  final String token;

  MetMalaysiaWeather({required this.token});

  static const _host = 'api.met.gov.my';

  bool get configured => token.trim().isNotEmpty;

  Future<MetForecast?> forecast({
    String locationId = '',
    String locationName = '',
    String datasetId = 'FORECAST',
    String categoryId = 'GENERAL',
  }) async {
    if (!configured) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.https(_host, '/v2/data', {
        'datasetid': datasetId,
        'datacategoryid': categoryId,
        if (locationId.isNotEmpty) 'contentid': locationId,
      });
      final req = await client.getUrl(uri);
      req.headers.set('Authorization', 'METToken ${token.trim()}');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) {
        return MetForecast.error('HTTP ${res.statusCode}: ${_trim(body)}');
      }
      final decoded = jsonDecode(body);
      final list = (decoded is Map && decoded['data'] is List)
          ? decoded['data'] as List
          : (decoded is List ? decoded : const []);
      if (list.isEmpty) return MetForecast.error('no data');
      return _parseEntries(list, locationName);
    } catch (e) {
      return MetForecast.error('$e');
    } finally {
      client.close(force: true);
    }
  }

  /// Raw first [limit] characters of MET's reply — used by the "Test token"
  /// button so the real response shape can be inspected before trusting the
  /// generic parser.
  Future<String> probe({
    String datasetId = 'FORECAST',
    String categoryId = 'GENERAL',
    int limit = 300,
  }) async {
    if (!configured) return 'no token set';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.https(_host, '/v2/data', {
        'datasetid': datasetId,
        'datacategoryid': categoryId,
      });
      final req = await client.getUrl(uri);
      req.headers.set('Authorization', 'METToken ${token.trim()}');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final head = body.length > limit ? body.substring(0, limit) : body;
      return 'HTTP ${res.statusCode} (${body.length} B) | $head';
    } catch (e) {
      return 'probe failed: $e';
    } finally {
      client.close(force: true);
    }
  }

  static String _trim(String s) => s.length > 160 ? '${s.substring(0, 160)}…' : s;

  /// MET entries look roughly like:
  /// `{"attributes": {"locationname": ["Kuala Lumpur"], ...},
  ///   "value": [{"datacategoryid": "...", "value": ["Berjerebu"], ...}]}`
  /// but the wrapper differs per dataset, so search generically.
  static MetForecast? _parseEntries(List list, String wantedLocation) {
    final entries = <MetEntry>[];
    String? resolvedLocation;

    void walk(dynamic node, int depth) {
      if (depth > 6) return;
      if (node is Map) {
        for (final e in node.entries) {
          final key = e.key.toString().toLowerCase();
          final v = e.value;

          if ((key == 'locationname' || key == 'locationnamebm') &&
              resolvedLocation == null) {
            final name = _firstString(v);
            if (name != null && name.isNotEmpty) resolvedLocation = name;
          }

          if (key == 'value') {
            // A leaf value list here means one forecast entry.
            final summary = _firstString(v);
            if (summary != null && summary.isNotEmpty) {
              entries.add(MetEntry(
                location: resolvedLocation ?? wantedLocation,
                summary: summary,
                start: _findTime(node, 'start'),
                end: _findTime(node, 'end'),
              ));
              continue;
            }
          }
          walk(v, depth + 1);
        }
        return;
      }
      if (node is List) {
        for (final item in node) {
          walk(item, depth + 1);
        }
      }
    }

    for (final item in list) {
      walk(item, 0);
      if (entries.length >= 8) break;
    }

    if (entries.isEmpty) {
      return MetForecast.error('could not find forecast text in response');
    }
    return MetForecast(
      location: resolvedLocation ?? wantedLocation,
      entries: entries,
    );
  }

  static String? _firstString(dynamic v) {
    if (v is String) return v;
    if (v is List) {
      for (final i in v) {
        final s = _firstString(i);
        if (s != null) return s;
      }
    }
    if (v is Map) {
      for (final i in v.values) {
        final s = _firstString(i);
        if (s != null) return s;
      }
    }
    return null;
  }

  static int? _findTime(Map node, String key) {
    for (final e in node.entries) {
      if (e.key.toString().toLowerCase() == key) {
        final s = _firstString(e.value);
        final t = DateTime.tryParse(s ?? '');
        if (t != null) return t.millisecondsSinceEpoch ~/ 1000;
      }
    }
    return null;
  }
}

class MetEntry {
  final String location;
  final String summary;
  final int? start;
  final int? end;
  const MetEntry({
    required this.location,
    required this.summary,
    this.start,
    this.end,
  });
}

class MetForecast {
  final String location;
  final List<MetEntry> entries;
  final String? error;

  const MetForecast({
    required this.location,
    required this.entries,
    this.error,
  });

  factory MetForecast.error(String message) =>
      MetForecast(location: '', entries: const [], error: message);

  bool get ok => error == null && entries.isNotEmpty;

  /// Maps a MET summary sentence onto the band's icon set.
  ///
  /// Judgment call, not an official mapping: MET uses Malay prose
  /// ("Hujan", "Berjerebu"), so this matches substrings rather than codes.
  int get icon {
    final s = entries.isEmpty ? '' : entries.first.summary.toLowerCase();
    if (s.contains('ribut petir') || s.contains('thunder')) return 4;
    if (s.contains('hujan lebat') || s.contains('heavy rain')) return 9;
    if (s.contains('hujan') || s.contains('rain')) return 8;
    if (s.contains('gerimis') || s.contains('drizzle')) return 7;
    if (s.contains('jerebu') || s.contains('haze')) return 0x13;
    if (s.contains('kabus') || s.contains('fog')) return 0x12;
    if (s.contains('mendung') || s.contains('overcast')) return 2;
    if (s.contains('berawan') || s.contains('cloud')) return 1;
    if (s.contains('cerah') || s.contains('sunny') || s.contains('clear')) {
      return 0;
    }
    return 0xFF;
  }
}
