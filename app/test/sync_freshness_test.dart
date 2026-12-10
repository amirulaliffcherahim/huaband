// Sleep-stage fetch gate.
//
// The bug this locks down: stages restored from hua-node made the in-memory list
// non-empty, the sync skipped the band download, and no new stage ever arrived
// again (server data sat at 2026-12-06 while frames kept flowing to 2026-12-10).
import 'package:app/data/sync_freshness.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const now = 1796811602; // 2026-12-09T10:20:02Z

  group('needsSleepStageFetch', () {
    test('no stages at all: fetch', () {
      expect(needsSleepStageFetch(0, now), isTrue);
    });

    test('stages from last night: skip', () {
      expect(needsSleepStageFetch(now - 6 * 3600, now), isFalse);
    });

    test('stages older than 12 h: fetch (the stale-server case)', () {
      // 2026-12-06 21:28Z vs now: four days stale -> must fetch
      const stale = 1796600000;
      expect(needsSleepStageFetch(stale, now), isTrue);
    });

    test('exactly at the boundary is still fresh', () {
      expect(needsSleepStageFetch(now - 12 * 3600, now), isFalse);
      expect(needsSleepStageFetch(now - 12 * 3600 - 1, now), isTrue);
    });

    test('clock skew (stage in the future) forces a fetch instead of wedging', () {
      expect(needsSleepStageFetch(now + 3600, now), isTrue);
    });

    test('custom window', () {
      expect(needsSleepStageFetch(now - 3 * 3600, now, maxAgeHours: 2), isTrue);
    });
  });

  group('newestStageSecOf', () {
    test('picks the max, not the last', () {
      expect(newestStageSecOf([100, 300, 200]), 300);
      expect(newestStageSecOf([]), 0);
      expect(newestStageSecOf([0, 0]), 0);
    });

    test('ignores order of the real Dec 6 stage list', () {
      final base = 1796600000;
      final stamps = [for (var i = 0; i < 361; i++) base + 60 * i]..shuffle();
      expect(newestStageSecOf(stamps), base + 60 * 360);
    });
  });
}
