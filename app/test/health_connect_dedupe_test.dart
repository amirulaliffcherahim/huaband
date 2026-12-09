// Health Connect read-back de-duplication.
//
// A run that reaches Health Connect through another app (e.g. Strava) must not
// be imported as a second workout once HuaBand already holds the same session.
import 'package:app/data/health_connect_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime t(int epochSec) => DateTime.fromMillisecondsSinceEpoch(epochSec * 1000);

  group('isDuplicateWorkout', () {
    test('same start within 180 s and duration within 15% is a duplicate', () {
      final band = (start: t(1796724602), end: t(1796724602 + 2594));
      expect(
        isDuplicateWorkout(
          start: t(1796724602 + 95),
          end: t(1796724602 + 95 + 2500),
          existing: [band],
        ),
        isTrue,
      );
    });

    test('start beyond 180 s is a different session', () {
      final band = (start: t(1796724602), end: t(1796724602 + 2594));
      expect(
        isDuplicateWorkout(
          start: t(1796724602 + 181),
          end: t(1796724602 + 181 + 2594),
          existing: [band],
        ),
        isFalse,
      );
    });

    test('duration outside 15% is a different session', () {
      final band = (start: t(1796724602), end: t(1796724602 + 2594));
      // 2594 * 1.16 vs 2594 -> 16% longer
      expect(
        isDuplicateWorkout(
          start: t(1796724602),
          end: t(1796724602 + 3009),
          existing: [band],
        ),
        isFalse,
      );
      // 2594 * 1.15 = 2983.1 s: just inside the rule
      expect(
        isDuplicateWorkout(
          start: t(1796724602),
          end: t(1796724602 + 2983),
          existing: [band],
        ),
        isTrue,
      );
    });

    test('zero-length candidate is never a duplicate', () {
      final band = (start: t(1796724602), end: t(1796724602 + 2594));
      expect(
        isDuplicateWorkout(
          start: t(1796724602),
          end: t(1796724602),
          existing: [band],
        ),
        isFalse,
      );
    });

    test('an empty existing list imports everything', () {
      expect(
        isDuplicateWorkout(
          start: t(1796724602),
          end: t(1796724602 + 600),
          existing: const [],
        ),
        isFalse,
      );
    });
  });

  group('client record ids', () {
    test('deterministic and device-safe', () {
      expect(
        workoutClientRecordId('D8:CC:98:E7:18:77', 2, 1796724602),
        'huaband-workout-d8cc98e71877-2-1796724602',
      );
      expect(
        workoutClientRecordId('D8:CC:98:E7:18:77', 2, 1796724602),
        workoutClientRecordId('D8:CC:98:E7:18:77', 2, 1796724602),
      );
      expect(
        heartRateClientRecordId('D8:CC:98:E7:18:77', 2, 1796724660),
        'huaband-hr-d8cc98e71877-2-1796724660',
      );
    });
  });
}
