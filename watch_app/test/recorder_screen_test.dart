import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:punch_tracker/main.dart';

void main() {
  testWidgets('recording controls work on a watch-sized viewport', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(396, 396);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const channel = MethodChannel('punch_tracker/recorder');
    final calls = <MethodCall>[];
    var recording = false;
    var saved = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          if (call.method == 'start') recording = true;
          if (call.method == 'stop') {
            recording = false;
            saved++;
          }
          if (call.method == 'close') return null;
          return {
            'listening': true,
            'recording': recording,
            'sampleHz': 198.0,
            'gyroHz': 196.0,
            'maxRangeG': 16.0,
            'gyroMaxRangeRadS': 34.9,
            'savedCount': saved,
            'elapsedSec': 0,
          };
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    await tester.pumpWidget(const PunchTracker());
    await tester.ensureVisible(find.text('Debug'));
    await tester.tap(find.text('Debug'));
    await tester.pumpAndSettle();
    expect(find.text('198 Hz'), findsOneWidget);
    await tester.ensureVisible(find.text('Untagged'));
    await tester.tap(find.text('Untagged'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('10 jabs'));
    await tester.tap(find.text('10 jabs'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Wrist: left'));
    await tester.tap(find.text('Wrist: left'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Record'));
    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();
    expect(calls.lastWhere((call) => call.method == 'start').arguments, {
      'label': '10 jabs',
      'wrist': 'right',
    });
    expect(find.text('● RECORDING'), findsOneWidget);

    await tester.ensureVisible(find.text('Stop & save'));
    await tester.tap(find.text('Stop & save'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('1 saved CSV'));
    expect(find.text('1 saved CSV'), findsOneWidget);
    await tester.ensureVisible(find.text('Back'));
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(calls.any((call) => call.method == 'close'), isTrue);
    expect(find.text('Waiting for session'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
