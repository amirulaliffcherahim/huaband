import 'package:flutter_test/flutter_test.dart';
import 'package:app/ui/design/app_copy.dart';

void main() {
  test('AppCopy swaps vocabulary for Simple mode only', () {
    const simple = AppCopy(true);
    const complete = AppCopy(false);
    expect(simple.vdot, 'Running level');
    expect(complete.vdot, 'VDOT');
    expect(simple.ctl, 'Fitness');
    expect(complete.ctl, 'CTL');
    expect(simple.trimp, 'Effort score');
    expect(complete.trimp, 'TRIMP');
    expect(simple.gap, 'Flat-ground pace');
    expect(complete.gap, 'GAP');
    expect(simple.ef, 'Running economy');
    expect(complete.ef, 'EF');
    expect(simple.karvonen, 'Heart rate zones');
    expect(complete.karvonen, 'Karvonen HR zones');
    expect(simple.decouplingLabel(-12.7), 'Stronger 2nd half');
    expect(complete.decouplingLabel(-12.7),
        'Pa:Hr decoupling · neg split');
    expect(simple.planSource('deterministic'), 'Smart safety plan');
    expect(complete.planSource('deepseek-flash'), 'AI plan · DeepSeek');
    expect(simple.guardrail('deload: sleep_debt'),
        'Recovery week (low sleep)');
    expect(complete.guardrail('deload: sleep_debt'), 'Deload · sleep debt');
    expect(AppCopy.humanDate('2026-12-14'), 'Mon, Dec 14');
    expect(
      const AppCopy(true).nextEventLine({
        'name': 'Twincity',
        'distance_km': 21.1,
        'date': '2027-01-24',
        'aimed_pace_s_km': 398,
        'block_phase': 'peak',
      }),
      '''Twincity · 21.1 km · Jan 24 · Target pace 6'38"/km · Peak''',
    );
    expect(AppCopy.clock(8400), '2:20:00');
    expect(AppCopy.paceLabel(398), '''6'38"/km''');
  });

  test('Band zone bars share one denominator', () {
    // Dec 11: belowZ1 2051 s, zones 550/90/40/90/5.
    final f = AppCopy.zoneFractions(2051, [550, 90, 40, 90, 5]);
    expect(f.length, 6);
    expect(f[0], closeTo(1.0, 1e-9));
    expect(f[1], closeTo(550 / 2051, 1e-9)); // 9m10s is ~27%, not 100%
    expect(f[1], lessThan(f[0] * 0.3));
    expect(f[0], greaterThan(f[1] * 3));
    // Empty run: no division by zero.
    expect(AppCopy.zoneFractions(0, [0, 0, 0, 0, 0]), [0, 0, 0, 0, 0, 0]);
  });
}
