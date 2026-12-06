import 'dart:typed_data';
import 'dart:io';

import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Bounded local cache so the dashboard paints instantly.
///
/// The server (hua-node) remains the source of truth; this only ever holds the
/// last [retentionDays] days. Anything older is fetched from the server.
class WeekCache {
  WeekCache._();
  static final WeekCache instance = WeekCache._();

  static const int retentionDays = 7;

  Database? _db;

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;
    final dir = await getDatabasesPath();
    final opened = await openDatabase(
      p.join(dir, 'huaband_cache.db'),
      version: 1,
      onCreate: (d, _) async {
        await d.execute('''
          CREATE TABLE samples (
            ts INTEGER PRIMARY KEY,
            steps INTEGER NOT NULL DEFAULT 0,
            calories INTEGER NOT NULL DEFAULT 0,
            distance INTEGER NOT NULL DEFAULT 0,
            hr INTEGER NOT NULL DEFAULT -1,
            spo2 INTEGER NOT NULL DEFAULT -1,
            rhr INTEGER NOT NULL DEFAULT -1
          )
        ''');
        await d.execute('''
          CREATE TABLE sleep (
            ts INTEGER NOT NULL,
            type INTEGER NOT NULL,
            raw BLOB,
            PRIMARY KEY (ts, type)
          )
        ''');
        await d.execute('''
          CREATE TABLE totals (
            day TEXT PRIMARY KEY,
            steps INTEGER NOT NULL DEFAULT 0,
            calories INTEGER NOT NULL DEFAULT 0,
            distance INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
    );
    _db = opened;
    return opened;
  }

  int get _cutoff =>
      DateTime.now().millisecondsSinceEpoch ~/ 1000 - retentionDays * 86400;

  Future<void> putSamples(List<StepSample> rows) async {
    if (rows.isEmpty) return;
    final d = await db;
    final b = d.batch();
    for (final s in rows) {
      b.insert(
        'samples',
        {
          'ts': s.timestampSec,
          'steps': s.steps < 0 ? 0 : s.steps,
          'calories': s.calories < 0 ? 0 : s.calories,
          'distance': s.distance < 0 ? 0 : s.distance,
          'hr': s.heartRate,
          'spo2': s.spo2,
          'rhr': s.restingHeartRate,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await b.commit(noResult: true);
    await prune();
  }

  Future<List<StepSample>> samples({int limit = 2000}) async {
    final d = await db;
    final rows = await d.query('samples',
        where: 'ts >= ?', whereArgs: [_cutoff], orderBy: 'ts DESC', limit: limit);
    return rows
        .map((r) => StepSample(
              timestampSec: r['ts'] as int,
              steps: r['steps'] as int,
              calories: r['calories'] as int,
              distance: r['distance'] as int,
              heartRate: r['hr'] as int,
              spo2: r['spo2'] as int,
              restingHeartRate: r['rhr'] as int,
            ))
        .toList();
  }

  Future<void> putTotals(String day, int steps, int calories, int distance) async {
    final d = await db;
    await d.insert(
      'totals',
      {'day': day, 'steps': steps, 'calories': calories, 'distance': distance},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await prune();
  }

  Future<FitnessTotalsResponse?> latestTotals() async {
    final d = await db;
    final rows = await d.query('totals', orderBy: 'day DESC', limit: 1);
    if (rows.isEmpty) return null;
    final r = rows.first;
    return FitnessTotalsResponse(
      totalSteps: r['steps'] as int,
      totalCalories: r['calories'] as int,
      totalDistance: r['distance'] as int,
    );
  }

  Future<void> putSleep(List<SleepFrame> frames) async {
    if (frames.isEmpty) return;
    final d = await db;
    final b = d.batch();
    for (final f in frames) {
      final ts = sleepTs(f);
      if (ts == 0) continue;
      b.insert('sleep', {'ts': ts, 'type': f.type, 'raw': f.timestampBytes},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await b.commit(noResult: true);
    await prune();
  }

  Future<List<SleepFrame>> sleep({int limit = 500}) async {
    final d = await db;
    final rows = await d.query('sleep',
        where: 'ts >= ?', whereArgs: [_cutoff], orderBy: 'ts DESC', limit: limit);
    return rows
        .map((r) => SleepFrame(
              type: r['type'] as int,
              timestampBytes: r['raw'] != null
                  ? Uint8List.fromList(r['raw'] as List<int>)
                  : tsBytes(r['ts'] as int),
            ))
        .toList();
  }

  /// Drop anything past the retention window.
  Future<void> prune() async {
    final d = await db;
    final c = _cutoff;
    await d.delete('samples', where: 'ts < ?', whereArgs: [c]);
    await d.delete('sleep', where: 'ts < ?', whereArgs: [c]);
    final oldestDay = DateTime.fromMillisecondsSinceEpoch(c * 1000)
        .toIso8601String()
        .substring(0, 10);
    await d.delete('totals', where: 'day < ?', whereArgs: [oldestDay]);
  }

  Future<int> rowCount() async {
    final d = await db;
    final r = await d.rawQuery('SELECT COUNT(*) AS n FROM samples');
    return (r.first['n'] as int?) ?? 0;
  }

  Future<void> clear() async {
    final d = await db;
    await d.delete('samples');
    await d.delete('sleep');
    await d.delete('totals');
  }

  static int sleepTs(SleepFrame f) {
    final b = f.timestampBytes;
    if (b.length >= 4) {
      final v = (b[0] << 24) | (b[1] << 16) | (b[2] << 8) | b[3];
      if (v > 1000000000 && v < 4102444800) return v;
    }
    return 0;
  }

  static Uint8List tsBytes(int ts) => Uint8List.fromList([
        (ts >> 24) & 0xFF,
        (ts >> 16) & 0xFF,
        (ts >> 8) & 0xFF,
        ts & 0xFF,
      ]);

  Future<int> sizeBytes() async {
    try {
      final dir = await getDatabasesPath();
      final f = File(p.join(dir, 'huaband_cache.db'));
      return await f.exists() ? await f.length() : 0;
    } catch (_) {
      return 0;
    }
  }
}
