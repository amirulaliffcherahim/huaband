import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

class HexLogEntry {
  final DateTime timestamp;
  final String direction; // 'TX', 'RX', 'INFO'
  final String message;

  HexLogEntry({
    required this.timestamp,
    required this.direction,
    required this.message,
  });

  String formatLine() {
    final ts = timestamp.toIso8601String().substring(11, 23);
    return '[$ts] $direction: $message';
  }
}

class HexLogger {
  final int maxEntries;
  final Queue<HexLogEntry> _entries = Queue<HexLogEntry>();

  HexLogger({this.maxEntries = 300});

  List<HexLogEntry> get entries => _entries.toList(growable: false);

  void logBytes(String direction, Uint8List bytes) {
    final hex = bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    _add(HexLogEntry(
      timestamp: DateTime.now(),
      direction: direction,
      message: '(${bytes.length}B) $hex',
    ));
  }

  void logInfo(String message) {
    _add(HexLogEntry(
      timestamp: DateTime.now(),
      direction: 'INFO',
      message: message,
    ));
  }

  void _add(HexLogEntry entry) {
    debugPrint('[HuaBand] ${entry.formatLine()}');
    _entries.addLast(entry);
    while (_entries.length > maxEntries) {
      _entries.removeFirst();
    }
  }

  void clear() => _entries.clear();

  String dumpAll() => _entries.map((e) => e.formatLine()).join('\n');
}
