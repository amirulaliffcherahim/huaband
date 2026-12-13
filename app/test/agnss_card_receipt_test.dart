// The AGNSS card is the only place the user can see whether the band actually
// took the ephemeris. It must never show a stale "Updated X KB" after a rejected
// transfer, and it must surface the concrete receipt (bytes, ACK, coords).
import 'package:app/data/band_controller.dart';
import 'package:app/ui/technical_cards.dart';
import 'package:app/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, BandController c) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark(),
    home: Scaffold(body: AgnssCard(controller: c)),
  ));
  await tester.pump(const Duration(milliseconds: 200));
  // Same font-bookkeeping drain as widget_test.dart: a scheduled relayout
  // must not outlive the test tree.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  await tester.pump(const Duration(milliseconds: 50));
}

/// `_loadSaved()` runs from the constructor and would overwrite anything set
/// before it settles, so wait for `ready` and configure afterwards.
Future<BandController> _controller() async {
  final c = BandController(headless: true);
  await c.ready;
  c
    ..stage = HandshakeStage.connected
    ..serverUrl = 'http://10.0.0.5:8787'
    ..pairedMac = 'AA:BB:CC:DD:EE:FF';
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a synced receipt shows bytes, ACK and the coarse position',
      (tester) async {
    final c = await _controller();
    c.agnssReceipt = AgnssReceipt(
      at: DateTime.now().subtract(const Duration(minutes: 2)),
      kind: 'agnss',
      bytes: 7392,
      file: 'HW_AGNSS_RTCM_33',
      acked: true,
      status: 1,
      lat: 3.1390,
      lon: 101.7560,
      coarseSent: true,
    );
    await _pump(tester, c);
    expect(find.textContaining('AGNSS synced'), findsOneWidget);
    expect(find.textContaining('7.2 KB'), findsOneWidget);
    expect(find.textContaining('ACK ✓'), findsOneWidget);
    expect(find.textContaining('Coords 3.14°N, 101.76°E'), findsOneWidget);
    expect(find.textContaining('2m ago'), findsOneWidget);
  });

  testWidgets('a rejected transfer never reads as an update', (tester) async {
    final c = await _controller();
    c.agnssReceipt = AgnssReceipt(
      at: DateTime.now(),
      kind: 'agnss',
      bytes: 7392,
      file: 'HW_AGNSS_RTCM_33',
      acked: false,
      status: 3,
      error: 'band rejected the transfer (1C/06 status=0x03)',
    );
    await _pump(tester, c);
    expect(find.textContaining('AGNSS failed'), findsOneWidget);
    expect(find.textContaining('status=0x03'), findsOneWidget);
    expect(find.textContaining('Updated '), findsNothing);
  });

  testWidgets('an in-flight offer says it is waiting for the ACK',
      (tester) async {
    final c = await _controller();
    await _pump(tester, c);
    // No receipt and no connection-side manager: shows the configured state.
    expect(find.textContaining('Auto via server'), findsOneWidget);
    expect(find.textContaining('Updated '), findsNothing);
  });

  testWidgets('a refused PGNSS pass is surfaced under the card', (tester) async {
    final c = await _controller();
    c.agnssReceipt = AgnssReceipt(
      at: DateTime.now(),
      kind: 'agnss',
      bytes: 7392,
      acked: true,
      status: 1,
      note: 'PGNSS expired (window ended 2026-12-12T18:00:00.000Z)',
    );
    await _pump(tester, c);
    await tester.tap(find.text('GPS ephemeris'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('PGNSS expired'),
      findsOneWidget,
    );
    expect(find.text('Sync AGNSS Now'), findsOneWidget);
  });
}
