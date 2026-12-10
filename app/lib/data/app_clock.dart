/// The clock the UI reads.
///
/// Everything time-dependent (7-day buckets, "today" totals, "Yesterday 14:05")
/// goes through [appNow] so a golden test can pin one instant and produce the
/// same pixels on any day. Production never assigns it.
DateTime Function() appNow = DateTime.now;
