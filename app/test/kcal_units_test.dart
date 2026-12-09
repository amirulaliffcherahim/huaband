// Calorie unit guard: `07/0B` minute samples are milli-kcal, `07/03` totals are
// already kcal. Mixing them silently divides a real total by 1000 (or forgets
// to divide the first hours of a day).
//
// Live reference (2026-12-08, D8:CC:98:E7:18:77): deduped sample calories sum
// to 497,063 raw = 497 kcal; the band's own totals row says 506 kcal.
import 'package:app/ui/health_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('minute samples are milli-kcal', () {
    test('always divides by 1000', () {
      expect(normalizeKcal(8460), 8);
      expect(normalizeKcal(10491), 10);
      expect(normalizeKcal(1), 0);
      expect(normalizeKcal(497063), 497);
      expect(normalizeKcal(496500), 497);
      expect(normalizeKcal(0), 0);
      expect(normalizeKcal(-5), 0);
    });

    test('a partial day is still divided', () {
      // Three early samples summing below any "looks like kcal" threshold used
      // to be shown as 3,600 kcal.
      expect(normalizeKcal(1200 + 1300 + 1100), 4);
    });
  });

  group('totals are already kcal', () {
    test('never divides, however large', () {
      expect(totalsKcal(506), 506);
      expect(totalsKcal(1500), 1500);
      expect(totalsKcal(2500), 2500); // high-burn day
      expect(totalsKcal(15000), 15000); // absurd, still untouched
      expect(totalsKcal(600), 600); // low-step rest day + indoor ride
      expect(totalsKcal(0), 0);
      expect(totalsKcal(-1), 0);
    });

    test('samples and totals land on the same scale for the audit day', () {
      expect(normalizeKcal(497063), 497);
      expect(totalsKcal(506), 506);
      expect((normalizeKcal(497063) - totalsKcal(506)).abs(), lessThanOrEqualTo(15));
    });
  });
}
