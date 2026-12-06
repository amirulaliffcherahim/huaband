class QrTarget {
  final String? mac;
  final String? btName;
  final String? productId;
  final int? deviceType;
  final String? action;
  final String raw;

  QrTarget({
    this.mac,
    this.btName,
    this.productId,
    this.deviceType,
    this.action,
    required this.raw,
  });

  bool get hasTarget =>
      (mac != null && mac!.isNotEmpty) || (btName != null && btName!.isNotEmpty);

  /// Suffix like "877" from "HUAWEI Band 11 Pro-877"
  String? get nameSuffix {
    if (btName == null) return null;
    final idx = btName!.lastIndexOf('-');
    if (idx == -1 || idx == btName!.length - 1) return null;
    return btName!.substring(idx + 1).trim();
  }
}

class HuaweiQrParser {
  static final RegExp _macRegex =
      RegExp(r'([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}');
  static final RegExp _bandNameRegex =
      RegExp(r'HUAWEI Band 11(?: Pro)?-[0-9A-Za-z]+', caseSensitive: false);

  static QrTarget? parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri != null &&
        uri.hasScheme &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      final params = uri.queryParameters;
      final btName = params['n']?.trim();
      final macRaw = (params['m'] ?? params['mac'])?.trim();
      final mac = (macRaw != null && _macRegex.hasMatch(macRaw))
          ? macRaw.replaceAll('-', ':').toUpperCase()
          : null;
      final pid = params['pid']?.trim();
      final action = params['a']?.trim();
      final deviceType = int.tryParse(params['t'] ?? '');

      if ((btName != null && btName.isNotEmpty) || mac != null) {
        return QrTarget(
          mac: mac,
          btName: btName,
          productId: pid,
          deviceType: deviceType,
          action: action,
          raw: trimmed,
        );
      }
    }

    final macMatch = _macRegex.firstMatch(trimmed);
    if (macMatch != null) {
      return QrTarget(
        mac: macMatch.group(0)!.replaceAll('-', ':').toUpperCase(),
        raw: trimmed,
      );
    }

    final nameMatch = _bandNameRegex.firstMatch(trimmed);
    if (nameMatch != null) {
      return QrTarget(
        btName: nameMatch.group(0),
        raw: trimmed,
      );
    }

    return null;
  }
}
