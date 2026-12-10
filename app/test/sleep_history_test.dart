// Multi-night sleep history grouping.
//
// `decodedSleepStages` holds every night returned by hua-node so the Sleep
// detail screen can rewind through history. Summary cards must only count the
// latest night (never sum 509 + 425 = 15h 34m).
import 'package:app/ui/health_metrics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huawei_protocol/huawei_protocol.dart';

void main() {
  List<SleepStage> nightRun(int startSec, int lightMin, int deepMin, int remMin, int awakeMin) {
    final out = <SleepStage>[];
    var ts = startSec;
    void add(int n, int code) {
      for (var i = 0; i < n; i++) {
        out.add(SleepStage(ts, code));
        ts += 60;
      }
    }

    add(lightMin, 1);
    add(deepMin, 3);
    add(remMin, 2);
    add(awakeMin, 4);
    return out;
  }

  test('splits multi-night history into separate nights, oldest to newest', () {
    // Dec 8 night (~8.5h) + Dec 10 night (~7.1h), shuffled on arrival
    final dec8 = nightRun(1796741040, 236, 106, 147, 9);
    final dec10 = nightRun(1796913720, 244, 112, 69, 46);
    final all = [...dec10, ...dec8];

    final nights = groupSleepNights(all);
    expect(nights.length, 2);
    expect(nights[0].asleep, 489); // 8h 09m
    expect(nights[1].asleep, 425); // 7h 05m
    expect(nights[1].awake, 46);

    // Summary uses only the latest night, never 489 + 425 = 914 min.
    final latest = lastNightStages(all);
    expect(latest.length, 471);
  });

  test('deduplicates duplicate timestamps without double counting', () {
    final n = nightRun(1796913720, 60, 30, 20, 10);
    final nights = groupSleepNights([...n, ...n]);
    expect(nights.length, 1);
    expect(nights.single.asleep, 110);
    expect(nights.single.awake, 10);
  });
}
