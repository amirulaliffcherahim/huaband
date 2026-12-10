/// Freshness rules for the band -> server sync.
///
/// The sleep-stage sequence is expensive (a `2C` file download over RFCOMM), so
/// it must not run on every sync. It also must not be skipped just because the
/// app already holds *some* stages: before this rule, stages restored from
/// hua-node made the list non-empty forever and the band was never asked again
/// (the 2026-12-06 copy stayed the newest for four days).
library;

/// True when the newest stage is older than [maxAgeHours], or there are none.
///
/// [newestStageSec] is epoch seconds of the most recent stage minute; 0 means
/// no stages at all.
bool needsSleepStageFetch(
  int newestStageSec,
  int nowSec, {
  int maxAgeHours = 12,
}) {
  if (newestStageSec <= 0) return true;
  if (nowSec <= newestStageSec) return true; // clock skew: don't trust it
  return nowSec - newestStageSec > maxAgeHours * 3600;
}

/// Newest epoch second in a list of stage timestamps, 0 when empty.
int newestStageSecOf(Iterable<int> stageTimestamps) {
  var newest = 0;
  for (final t in stageTimestamps) {
    if (t > newest) newest = t;
  }
  return newest;
}
