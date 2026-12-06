import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/main.dart';

/// Let the engine finish its asynchronous font bookkeeping inside a real event
/// loop turn; otherwise a scheduled relayout outlives the test tree.
Future<void> _pumpApp(WidgetTester tester) async {
  await tester.pumpWidget(const HuaBandApp());
  await tester.pump();
  await GoogleFonts.pendingFonts();
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 60)),
  );
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(() {
    // No platform implementations exist in a widget test.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in const [
      'com.huaband.app/events',
      'com.huaband.app/rfcomm',
      'com.huaband.app/rfcomm_rx',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async => null);
    }
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('HuaBand renders the five-tab shell', (tester) async {
    await _pumpApp(tester);

    // Five tabs, Dashboard anchored in the center.
    expect(find.text('Activity'), findsWidgets);
    expect(find.text('Data'), findsWidgets);
    expect(find.text('Dashboard'), findsWidgets);
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Connection'), findsWidgets);

    // Flush the engine's font-change frame before teardown.
    await tester.pumpAndSettle();
  });

  testWidgets('Outdoor Run Maker opens as a blurred glazed sheet',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(tester);

    await tester.tap(find.text('Activity').last);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Plan run'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Outdoor Run Maker'), findsOneWidget);
    expect(find.text('Save & Schedule'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
