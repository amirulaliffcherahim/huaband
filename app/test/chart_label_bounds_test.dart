import 'package:app/ui/design/zen_charts.dart';
import 'package:app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('painted X-label dx always sits inside the canvas', () {
    // First and last slots of a 24-bar chart.
    const width = 420.0;
    const label = 22.0;
    final first = clampXLabel(0, label, width);
    final last = clampXLabel(width, label, width);
    expect(first, greaterThanOrEqualTo(0));
    expect(first + label, lessThanOrEqualTo(width));
    expect(last, greaterThanOrEqualTo(0));
    expect(last + label, lessThanOrEqualTo(width));
    // A wide label in a narrow canvas is pinned inside too.
    final wide = clampXLabel(10, width + 40, width);
    expect(wide, greaterThanOrEqualTo(0));
  });

  testWidgets('nocturnal RHR labels stay inside the chart', (tester) async {
    final series = [
      for (var i = 0; i < 5; i++)
        {
          'date': '2026-12-0${i + 2}',
          'recovery': {
            'nocturnal_rhr_bpm': 52.0 + i * 0.4,
            'rhr_60d_mean': 53.0,
            'rhr_60d_sd': 2.0,
          },
        },
    ];
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 600,
            child: ZenCorridorChart(series: series, simple: true),
          ),
        ),
      ),
    ));
    await tester.pump();
    // Font bookkeeping can schedule one more relayout; drain it inside the tree.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final chart = tester.getRect(find.byType(ZenCorridorChart));
    for (final label in tester.widgetList<Text>(find.byType(Text))) {
      final text = label.data ?? '';
      if (!text.startsWith('Dec ')) continue;
      final rect = tester.getRect(find.text(text).first);
      expect(rect.left, greaterThanOrEqualTo(chart.left - 0.5),
          reason: '$text clips the left edge');
      expect(rect.right, lessThanOrEqualTo(chart.right + 0.5),
          reason: '$text clips the right edge');
    }
  });
}
